# d005 — Multi-device sync (same account, low bandwidth, eventual consistency)

Status: **Phase 0 implemented** (§9), Phases 1–4 planned · Date: 2026-12-11 · Backend: apinet (`https://apinet.l.l0l.in`)

## Goal

One account (e.g. the same Google account) signed in on two or more devices.
Each device works fully offline. When devices get a connection, possibly a
slow or flaky one, progress made on any device shows up on all the others,
and every device ends up with the **same** state (eventual consistency). Sync
should cost a few hundred bytes when nothing changed and roughly the size of
the change when something did, never the size of the whole history.

Non-goals: real-time collaboration, syncing raw media on cellular by default,
multi-user shared data (friends/guilds stay read-only views).

---

## 1. How sync worked before Phase 0

| Piece | Where | What it does |
|---|---|---|
| `SoloSyncService` | app `lib/services/solo_sync_service.dart` | Watches Hive boxes; 2 s after any change, builds the **entire** snapshot and `POST /api/solo/merge`; applies the **entire** merged result back. Outbox = the last full snapshot. |
| `SoloSnapshotCodec` | app `lib/sync/solo_snapshot.dart` | Encodes settings, progress, projects, pomodoros, workouts, journal entries, earned card ids. |
| `SoloSyncController` + `SoloSnapshotMerger` | apinet | One `jsonb` row per user. Merges lists by `clientId` with last-writer-wins on `updatedAt`, takes max on point counters, unions card ids, recomputes stats from pomodoros. |
| Readers | apinet `FriendController`, `GuildQueries`, `PublicProfileController` | Read the snapshot row to show progress to friends, guilds, public profile. |

### Problems this plan must fix

Numbered so the cases in §4 can refer to them.

| # | Problem | Effect with 2 devices |
|---|---|---|
| P1 | Full snapshot up **and** down on every change | Bandwidth grows with history (thousands of sessions + journal text = 100s of KB–MBs per sync, ×2). Unusable on poor connections. |
| P2 | `settings.updatedAt` / `progress.updatedAt` are set to **now** at encode time | Whichever device syncs last wins *all* settings, even ones it never touched. Changing the theme on A gets reverted when B finishes a session. |
| P3 | No deletes (tombstones). Apply only upserts, merge only unions | Anything deleted on one device comes back from the other. |
| P4 | `totalPointsSpent` merged with `max` | A spends 20 and B spends 30 offline → merged spend 30, not 50. Points get minted. |
| P5 | Server merge is read → merge → write, with no concurrency check | Two devices syncing at the same moment: the second write erases the first one's additions. |
| P6 | Project `updatedAt = lastWorkedOn ?? createdAt`; journal `updatedAt = createdAt` | Renaming a project or editing a journal entry never "wins". Edits are lost. |
| P7 | Project `totalCompletedPomodoros` / `dailyStats` synced as values | Counters from two devices overwrite each other instead of adding. |
| P8 | `syncNow()` returns early if a sync is already in flight | A change made during a sync isn't pushed until some later trigger. It can sit unsynced for a long time. |
| P9 | Pull only happens when *this* device changes something or starts a session | Device B doesn't see A's progress after simply opening the app. |
| P10 | Streaks and day buckets computed in **UTC** on the server | Users outside UTC get wrong "today" and broken streaks around midnight. |
| P11 | Journal `mediaPath` is a local file path | Meaningless on the other device. Image/audio entries show broken media. |
| P12 | Logout wipes sessions but **not** journal entries, project metadata or settings | Logging into account B on the same device merges A's journal into B. |
| P13 | Old app versions re-upload items without fields they don't know, with `>=` LWW | An outdated device silently deletes new fields written by an updated device. |
| P14 | Wall-clock LWW | A device whose clock is hours off wins (or always loses) every conflict. |
| P15 | Not synced at all: workout routines/exercises/set categories, rewards, custom cards, habits, rooms | "My routines are on the phone only." Decide per collection (§3.6). |
| P16 | (to verify) `_applying` is a time-window flag around async Hive writes | Watch events delivered after the flag resets can trigger an extra full push after every apply (ping-pong). |

---

## 2. Target design in one picture

```
 Device A (offline-first)                   apinet                       Device B
 ───────────────────────                    ──────                       ────────
 Hive boxes (source of truth for UI)        sync_records (per record)    Hive boxes
 + sync metadata per record:                  user, collection, id,      + same metadata
   hlc, dirty, deleted                        data(jsonb), field_hlc,
 + cursor (last server seq seen)              deleted, hlc, seq
                                            sync_state (per user):
                                              next_seq (bigint), lock
     ── POST /api/sync {cursor, changes[]} ──►  apply LWW per field,
     ◄─ {cursor', changes since cursor} ──────  assign seq, return delta
     ── GET /api/sync/head  (ETag) ─────────►  304 when nothing new
```

The core ideas:

1. **Record-level delta sync with a server cursor.** Every synced object is a
   record `(collection, id)`. The server gives every accepted write a
   per-user, monotonically increasing `seq`. A device remembers the highest
   `seq` it has applied (its **cursor**) and asks only for records with
   `seq > cursor`. Upload only the records this device changed (**dirty**).
2. **Merge rules chosen per data type** (§3), so concurrent work *adds up*
   instead of overwriting: sessions are append-only, points are a ledger,
   card ownership is a grow-only set, settings and project metadata merge per
   field.
3. **Hybrid logical clocks (HLC)** for ordering edits instead of raw wall
   clocks, so a wrong device clock can't win every conflict (P14).
4. **Derived values are never synced.** Totals, streaks, daily stats and
   available points are recomputed locally from the synced facts (P4, P7, P10).
5. **Tombstones** for deletes (P3), kept long enough for any device to see them.
6. **Cheap "anything new?" check** (`HEAD`/ETag → `304`) so polling on app
   resume costs almost nothing (P9).

---

## 3. Data model and merge rules

### 3.1 Record envelope (wire format)

```jsonc
{
  "c": "pomodoro",                // collection
  "id": "0f6c…uuid",              // stable client-generated id (UUID v4)
  "h": "0001765467000123:0004:a1b2c3",  // HLC of the latest change: wallMs:counter:deviceId
  "d": { … },                     // data: changed fields (field-level collections) or full object
  "fh": { "name": "…", "color": "…" },  // per-field HLC (only for field-level collections)
  "x": false,                     // deleted (tombstone)
  "s": 1842                       // server seq (responses only)
}
```

Short keys plus gzip keep each record around 150–300 bytes on the wire.

### 3.2 Hybrid logical clock

- Each device keeps `(lastWallMs, counter)` and its `deviceId` (the existing
  `InstallIdService` id).
- New local change: `wall = max(now, lastWallMs)`; if equal, `counter++`, else
  `counter = 0`.
- On receiving any remote HLC or the server's `serverTime`, advance local
  `lastWallMs` to `max(local, remote)`. One device with a slow clock catches
  up as soon as it syncs.
- Compare `(wallMs, counter, deviceId)` lexicographically. Ties break on
  deviceId, so every device picks the same winner.
- Server guard: if a change's `wallMs` is more than 24 h ahead of server time,
  clamp it to server time. A broken clock can't "win the future".

### 3.3 Merge rule per data type

| Collection | Kind | Merge rule | Notes |
|---|---|---|---|
| `pomodoro` | append-mostly log | Record-level LWW by HLC; tombstone deletes | Ids are already UUID (`pomodoro_session_service.dart`). Legacy composite ids stay as-is. |
| `workout` (sessions) | append-mostly log | Record-level LWW; tombstones | An in-progress session syncs only when completed or abandoned (keeps chatter down). |
| `journal` | user content | Record-level LWW; **real `updatedAt`** bumped on edit (fixes P6); tombstones | Media handled separately (§3.5). |
| `project` | editable metadata | **Field-level LWW** (`fh`) | Rename on A + color change on B → both kept. Stats fields are *not* synced (derived). |
| `settings` | single record | **Field-level LWW**, account-wide fields only (§3.6) | Fixes P2: only fields actually changed get a new HLC. |
| `ledger` | point spends/grants | **Append-only**, id = UUID; never edited | `availablePoints = earned(sessions) − Σ spends + Σ grants`. Concurrent spends add up (fixes P4). |
| `card` | ownership | Grow-only set of `(cardId)` + acquisition events in `ledger` | Re-acquisitions are separate ledger events. |
| `routine`, `exercise`, `setCategory`, `reward`, `customCard`, `habit` | editable config | Field-level LWW + tombstones | Phase 3, see P15. |

**Derived locally, never synced:** `totalPomodoroSessions`, `dailySessionCount`,
`weeklyStats`, `currentStreak`, `longestStreak`, `lastSessionDate`,
`totalPointsEarned`, `availablePoints`, project `totalCompletedPomodoros`,
`dailyStats`, `lastWorkedOn`. Day boundaries use the **device's local time
zone** (fixes P10). The server's guild/friend views compute their own
aggregates for display only.

### 3.4 Points ledger details

- Every `spendPoints(cost)` writes a ledger record
  `{type:"spend", amount, reason:"card|reward", refId, at}` instead of
  mutating counters.
- **One-time purchases** (a card that can be owned once) use a deterministic
  id `spend:card:<cardId>`. If both devices buy the same card offline, the
  two records collide on id, LWW keeps one, and the points are charged once.
- Repeatable purchases (rewards) use a UUID, so each purchase counts.
- **Overdraft:** two devices can each spend the same last 50 points offline.
  After merge the balance may be negative. Policy (decision needed, §7): show
  the negative balance and block new purchases until it's back above 0. Never
  delete a purchase the user already enjoyed.
- Migration: seed one `grant` record per account equal to
  `(old availablePoints − earned(sessions) + old totalPointsSpent)` so
  balances don't jump on upgrade.

### 3.5 Media (journal images/audio)

- Text and metadata sync like any record. Media are content-addressed blobs:
  `mediaHash` (SHA-256) goes in the record, bytes go to
  `PUT /api/sync/blobs/{hash}` (idempotent; skip if `HEAD` says it exists).
- The other device downloads a blob **lazily** when the entry is opened, or
  in background **only on Wi-Fi/unmetered** (setting: "Download journal media
  on mobile data", default off).
- Compress before upload (images → ~1600 px WebP/JPEG q80, audio → existing
  recorder format). Cap the size per blob.
- Reuse the journal-share media storage if possible, so a shared post and a
  synced entry don't store the bytes twice.

### 3.6 Which settings sync

| Sync across devices | Keep per device |
|---|---|
| theme, primaryColor, colorPalette, default work/break minutes, auto-start flags, language, date/time format, card acquisition settings, rogue challenge list, public profile/share flags, handle | hotkeys (desktop only), audio quality/format/noise reduction, notification sound & enable flags, `developmentDataEnabled`, `colorBackgroundBySessionMode`(?) |

Per-device fields never enter the settings record. Final split to confirm (§7).

---

## 4. Cases

Each case: what happens, and which rule makes it converge.

### 4.1 Normal operation

| # | Case | Behavior |
|---|---|---|
| C1 | Both devices online, A finishes a focus session | A marks the pomodoro dirty → debounced push (≤ 30 s, or immediately on session end) → server assigns seq → B picks it up on its next resume, poll or push (its response includes everything since its cursor). |
| C2 | B opens the app after A worked all day | B calls `GET /api/sync/head`; ETag differs → `POST /api/sync` with its cursor and no changes → receives only A's new records. |
| C3 | Nothing changed anywhere | `head` → `304 Not Modified`. ~300 bytes total including TLS-resumed headers. |
| C4 | Both devices work offline for days, then reconnect | Each pushes its dirty records. Sessions have distinct UUIDs and simply union. Ledger entries add up. Settings and projects merge per field. Derived stats are recomputed on both devices → identical totals and streaks. |
| C5 | Both devices run a focus timer at the same time | Both sessions are kept (they really happened). Optional later: flag overlapping sessions in history. Points count both. |

### 4.2 Conflicts

| # | Case | Resolution |
|---|---|---|
| C6 | Same setting changed on both (theme dark on A, light on B) | Field-level LWW by HLC. The later change wins on both devices. Other settings are untouched (P2). |
| C7 | Different fields of the same project changed concurrently | Both kept (field-level). |
| C8 | Same journal entry edited on both | Record-level LWW. The later edit wins; the losing text is kept as an "edit conflict" copy entry, since journal text is precious and cheap to store. |
| C9 | Deleted on A, edited on B | Compare HLCs: delete newer → stays deleted; edit newer → record comes back (the edit is the user's latest intent). Same on all devices. |
| C10 | Deleted on both | Idempotent; one tombstone. |
| C11 | Same one-time card bought on both offline | Deterministic ledger id → charged once, owned once (§3.4). |
| C12 | Different rewards bought with the same points offline | Both purchases kept; balance can go negative; overdraft policy applies. |
| C13 | Device clock wrong (hours/days) | HLC catches up after the first sync; the server clamps future stamps (§3.2). Session `startTime` is user data and is shown as recorded. |

### 4.3 Network conditions

| # | Case | Behavior |
|---|---|---|
| C14 | Very slow link (2G / captive Wi-Fi) | Requests are small (delta + gzip). Timeouts scale with payload. Pages of ≤ 200 records. Each page commits locally and advances the cursor, so progress is never lost on a drop. |
| C15 | Request succeeds on server but the response is lost | Client retries the same changes. The server's LWW makes re-applying the same HLC a no-op, and seq doesn't advance for no-op writes. The client clears a dirty flag only when the server ack's HLC equals the local record's HLC. |
| C16 | User edits a record while its push is in flight | The local HLC moves past the acknowledged one → record stays dirty → goes out in the next batch (fixes P8). |
| C17 | Offline for a long time (> tombstone retention, 180 days) | Server answers `410 Resync`. Client sends `(collection, id, hlc)` for all local records and the server returns the diff (both directions). No data loss; costs one larger sync. |
| C18 | Flapping connectivity | Exponential backoff with jitter (2 s → 5 min cap). Reset on success or on connectivity regained. No retry storm. |
| C19 | Metered connection | Records always sync (tiny); media only on unmetered unless allowed (§3.5). |

### 4.4 Account and device lifecycle

| # | Case | Behavior |
|---|---|---|
| C20 | Second device signs in for the first time (fresh install) | Cursor = 0 → paginated bootstrap of all records. The UI is usable after the first page (newest first for sessions). |
| C21 | Device used as guest, then signs in to an account that already has data | Ask once: "Add this device's 12 sessions and 3 journal entries to your account?" **Add** → all local records become dirty with their original HLCs (from `createdAt`) and merge in. **Don't add** → archive guest data locally and bootstrap the account. |
| C22 | Logout | If dirty records exist: "2 sessions haven't synced yet: Sync now / Log out anyway". Then wipe **all** account-scoped collections (sessions, journal, projects, ledger, synced settings, cursor, outbox). Keep per-device settings. Fixes P12. |
| C23 | Switch to a different account on the same device | Same as logout, then C20. Local data is tagged with `ownerUserId`; on login, a mismatch forces a wipe, so nothing leaks between accounts. |
| C24 | Logout on device A | Revokes only A's refresh token. B is unaffected. |
| C25 | Refresh token expired while offline (30 days) | The user must sign in again. Dirty records survive and are pushed after sign-in **if** the same account signs in (owner check). Different account → C21 prompt for the orphaned records. |
| C26 | Reinstall / clear app data | New deviceId → behaves like C20. Nothing pending is lost unless it was never synced (warn on logout per C22; can't warn on uninstall). |
| C27 | Account signed in on 3+ devices | Nothing special: the protocol is per device with a server cursor, any number of devices. |
| C28 | Two browser tabs (web) on the same IndexedDB | A Web Locks / BroadcastChannel sync lock lets only one tab sync; the others reload from Hive on change. Low priority. |

### 4.5 Versions and server

| # | Case | Behavior |
|---|---|---|
| C29 | Old app version on one device | Field-level records: old clients only send fields they changed and never drop fields they don't know (fixes P13). Record-level collections: the server merges `d` key by key, keeping unknown existing keys. The server can reject a client below `minSyncVersion` with `426` → "Update the app to keep syncing". |
| C30 | Two devices sync at the exact same moment | Server takes a per-user lock (`SELECT … FOR UPDATE` on `sync_state`) inside one transaction. Seq allocation and record writes are serialized per user, so there's no lost update (fixes P5). |
| C31 | Server down / deploy in progress | Everything stays local and dirty. Retried with backoff. The UI never blocks on the server. |
| C32 | Migration day (snapshot → records) | §6. Old clients keep working against `/api/solo/*` during the transition. |

---

## 5. API (apinet)

```
GET  /api/sync/head                     → 200 {seq, serverTime} + ETag "seq", or 304 with If-None-Match
POST /api/sync                          gzip JSON
     req:  {cursor, deviceId, appVersion, changes:[record…], limit:200}
     resp: {cursor, serverTime, acks:[{c,id,h}], changes:[record…], more:bool}
          410 {resync:true}   cursor older than tombstone horizon
          426 {minVersion}    client too old
POST /api/sync/resync                   req: {have:[{c,id,h}…]} (paged) → missing/newer records + ids the server lacks
PUT  /api/sync/blobs/{sha256}           media bytes (idempotent); HEAD to check existence
GET  /api/sync/blobs/{sha256}
```

**Server tables**

- `sync_state(user_id PK, next_seq bigint, updated_at)` — locked per request.
- `sync_records(user_id, collection, record_id, data jsonb, field_hlc jsonb, hlc text, deleted bool, seq bigint, updated_at)`
  — PK `(user_id, collection, record_id)`, index `(user_id, seq)`.
- Tombstone GC job: delete rows with `deleted = true AND updated_at < now() − 180 days`
  and record the horizon seq in `sync_state.gc_seq`.

**Request handling** (one transaction per request): lock `sync_state` → for
each incoming change, load the existing record → merge (record or field LWW)
→ if anything changed, `seq = next_seq++`, write → collect acks → select
`records where seq > cursor order by seq limit N`, excluding records whose
stored HLC equals what this device just sent (no echo) → commit → respond.

**Efficiency settings:** response compression (Brotli/gzip) and request
decompression middleware. Per-request caps (≤ 500 changes, ≤ 256 KB per
record excluding blobs). Rate limit per user.

**Readers** (friends, guilds, public profile) move from `SoloSnapshots` to
queries over `sync_records` (`collection = 'pomodoro' | 'workout' | 'journal'`),
or to a small materialized `progress_summary` table updated in the same
transaction.

---

## 6. Client changes (Solo app)

1. **Sync metadata store** (Hive box `sync_meta`): per `(collection,id)` →
   `{hlc, dirty, deleted, ackedHlc}`; plus `cursor`, `hlcState`, `ownerUserId`.
2. **Change tracking at the write site, not via `box.watch()`.** Wrap writes
   in a small repository layer (`SyncedBox.put/delete`) that stamps the HLC
   and marks dirty. Remote applies go through `applyRemote()`, which never
   marks dirty. This removes the timing-based `_applying` flag (P16) and
   ping-pong pushes.
3. **Deletes become tombstones:** `SyncedBox.delete` keeps the meta entry with
   `deleted: true` until acked; the Hive object itself is removed.
4. **Sync engine** (replaces `SoloSyncService` internals):
   - Triggers: login, app start, app resume, session completed, journal
     saved, connectivity regained, every 5 min while in foreground (`head`
     only), manual pull-to-refresh.
   - Debounce dirty pushes to 10–30 s while the user is active; flush
     immediately on session end and on app pause.
   - Single-flight with a "run again" flag: a trigger during a sync schedules
     one more run (fixes P8).
   - Pages until `more == false`; persists the cursor after each page.
5. **Derived stats** recomputed after each apply (sessions → totals,
   streaks, daily/weekly, project stats, points). Incremental where cheap.
6. **Logout/account guard** per C22/C23. "Unsynced changes" indicator in
   Settings › Account ("All changes synced · 2 min ago" / "3 changes waiting").
7. **Media pipeline** per §3.5.

---

## 7. Decisions needed

1. **Overdraft policy** (C12): allow a negative balance (recommended) or
   block offline purchases beyond the last-synced balance?
2. **Guest data on first sign-in** (C21): ask (recommended), always merge,
   or never merge?
3. **Per-device settings list** (§3.6): confirm the split.
4. **Journal edit conflicts** (C8): keep a conflict copy (recommended) or
   plain last-writer-wins?
5. **Media on mobile data** default: off (recommended)?
6. **Which extra collections sync in Phase 3** (P15): routines/exercises/set
   categories (recommended), rewards, custom cards, habits, rooms?

---

## 8. Rollout

| Phase | Scope | Fixes | Size |
|---|---|---|---|
| **0 — Snapshot protocol, made incremental** ✅ | Change tracker (content hashes, per-record and per-field stamps), delta uploads, version-aware responses (`delta` corrections vs `full`), collection registry, rules-based server merge that keeps unknown fields, `xmin` concurrency + retry, no-op write skip, ETag on GET, gzip both ways, run-again flag, sync on resume / flush on pause. See §9. | P2, P5, P6, P8, P9, P13 (for new data), P16, most of P1 | done |
| **1 — Server records protocol** | `sync_state`, `sync_records`, `/api/sync*`, explode existing snapshots into records (one-time migration), dual-write: `/api/solo/merge` also writes records and `/api/sync` keeps the snapshot row materialized for readers and old clients. | P5 for good | medium |
| **2 — Client delta sync** | `SyncedBox`, HLC, cursor, tombstones, derived stats, logout/account guard, sync status UI. Switch the app to `/api/sync`. | P1, P3, P7, P10, P12, P13, P14, P16 | large |
| **3 — Ledger, media, more collections** | Points ledger + grant migration, card events, blobs, routines/exercises/etc. | P4, P11, P15 | medium |
| **4 — Cleanup** | Readers on `sync_records`, retire snapshot merge once `minSyncVersion` passes, tombstone GC job. | — | small |

### Testing

- **Convergence simulation** (most important): a pure-Dart/C# harness with N
  simulated devices plus the real merge code. Random ops (add/edit/delete
  session, rename project, spend points, change setting), random partitions,
  dropped responses, clock skew. Assert that after everyone syncs, all
  devices and the server hold identical records and identical derived stats.
  Run thousands of seeds in CI.
- Server unit tests for the LWW/field merge, the seq lock and the 410/426 paths.
- Integration test against Postgres: two concurrent `POST /api/sync` for the
  same user → no lost update.
- Manual matrix on real devices: airplane mode on both → work → reconnect in
  both orders; logout with pending changes; account switch; old APK + new APK
  side by side.

### Bandwidth budget (target)

| Situation | Today | Target |
|---|---|---|
| Nothing changed, app resumed | full snapshot ×2 (grows to MBs) | ~0.3 KB (`304`) |
| One session finished | full snapshot ×2 | ~0.6–1 KB |
| Day of work on the other device pulled | full snapshot ×2 | ~0.2 KB × records changed (gzip) |
| New device bootstrap (2 yrs of data) | one huge request | paged, resumable; ~40–60 % of raw JSON size after gzip |

---

## 9. Phase 0 — what was built

Phase 0 keeps the `/api/solo/*` endpoints and the one-row-per-user snapshot,
but changes *what* is sent and *how* it merges. Old app versions keep working
against the new server, and the new app works against an old server: it
simply always gets full payloads back.

### 9.1 Wire format

Request to `POST /api/solo/merge` (also `PUT /api/solo/snapshot`):

```jsonc
{
  "payload": {                      // only records this device changed since the last ack
    "schemaVersion": 2,
    "installId": "…",
    "pomodoros": [ { "clientId": "…", …, "updatedAt": "2026-12-11T10:00:00.000Z" } ],
    "settings": { "theme": "dark", …,
                  "updatedAt": "…",
                  "fieldUpdatedAt": { "theme": "2026-12-11T10:00:00.000Z", "language": "1970-01-01T00:00:00.000Z" } }
  },
  "baseVersion": "48213"            // stored version this device last applied (omitted on first sync)
}
```

Response:

```jsonc
{ "exists": true, "schemaVersion": 2, "version": "48219",
  "payloadKind": "delta",           // base was current: payload = only what the server resolved differently
  "payload": { } }                  // "full" when another device wrote since baseVersion
```

- `version` is the Postgres row version (`xmin`) of the snapshot row, also sent as `ETag`.
  `GET /api/solo/snapshot` honours `If-None-Match` → `304`.
- Writes that don't change data (ignoring `installId`/`updatedAt`) are skipped,
  so the version only moves on real change and idle devices keep getting `delta`.
- Concurrent merges for the same user: the second `SaveChanges` hits a
  concurrency conflict, reloads and re-merges (up to 4 attempts). The first
  insert race (unique key) is retried the same way.
- Every response carries `X-Accept-Request-Encoding: gzip, br`. The app then
  gzips request bodies over 1 KB (`Content-Encoding: gzip`, native platforms
  only). Responses are gzip/Brotli compressed by the server.
- Request timeouts scale with upload size (8 s + 1 s per 8 KB, max 2 min).

### 9.2 Client pieces

| File | Role |
|---|---|
| `lib/sync/sync_collections.dart` | **Registry** of synced collections. Each one says its payload key, shape (`document` / `list` / `idSet`), granularity (`record` / `field`), Hive boxes, how to read local records, how to apply remote ones, and the first-seen stamp for never-tracked data. |
| `lib/sync/sync_change_tracker.dart` | **Change detection** by content: per record `{hash, stamp, ackedHash, per-field [hash, stamp]}` in Hive box `soloSync_meta`. Unchanged data keeps its old stamp; changed records/fields get "now"; server data is recorded with the server's stamps and marked acknowledged. Storage is behind `SyncMetaStore` (Hive in the app, memory in tests). |
| `lib/sync/sync_hash.dart` | Canonical-JSON content hash, exact on the web. |
| `lib/services/solo_sync_service.dart` | **Scheduling only**: debounce (10 s), single flight with run-again, pull on resume (≥ 30 s apart), flush on pause, apply + self-heal. |
| `lib/services/api_client.dart` | Optional gzip uploads after the server advertises support; size-scaled timeouts. |

Rules the service follows:

- First sync after sign-in uploads everything (`full`) and forgets the stored version.
- Logout clears all sync bookkeeping, so the next account gets a full upload.
- A record the user edits while a sync is in flight is never overwritten by
  that sync's response; it stays dirty and goes out next time.
- After a `full` response, local records the server doesn't have are queued
  again (self-heal after a server reset or lost write).
- Applying remote data fires Hive watch events; the resulting push finds
  nothing dirty and sends nothing (fixes the echo loop, P16).
- Never-tracked settings/progress are stamped at the epoch, so upgrading a
  device can't overwrite newer settings from another device. Never-tracked
  sessions/entries/projects use their natural time (start, creation, last worked on).

### 9.3 Server pieces (apinet)

| File | Role |
|---|---|
| `Solo/SoloSnapshotMerger.cs` | `Rules` table per top-level key (`Document`, `ObjectList`, `StringSet`, `Progress`); unknown keys inferred from shape. `MergeObject` does per-field LWW when `fieldUpdatedAt` is present, else whole-object LWW, and always keeps keys only one side has. `SameContent` (no-op detection) and `Corrections` (delta responses). |
| `Controllers/SoloSyncController.cs` | Envelope parsing, retry loop, version/ETag, `full` vs `delta`. |
| `Models/SoloSnapshot.cs` + migration `SoloSnapshotRowVersion` | `Version` mapped to Postgres `xmin` (system column, so the migration changes no table). |
| `Program.cs` | Response compression, request decompression, capability header, CORS-exposed `ETag`. |

### 9.4 Extending sync

**Add a new synced collection** (e.g. workout routines, P15):

1. App: subclass `SyncCollection` in `sync_collections.dart`. Choose
   `SyncShape.list` with stable string ids, `SyncGranularity.field` if
   different fields may be edited on different devices, else `record`.
   Implement `readLocal`, `applyRemote`, `firstSeenAt`; list its Hive box in
   `boxNames`. Add it to `SyncCollections.all`. Nothing else changes: the
   tracker, batching, watch triggers and self-heal pick it up.
2. Server: nothing required. Lists of objects with `clientId`/`id` merge by
   id, objects merge per field. Add an entry to `SoloSnapshotMerger.Rules`
   only if the collection needs a special rule (like `Progress` or `StringSet`).
3. Readers (friends/guilds/public profile) only see it if you add it there.

**Add a field to an existing collection:** add it to the codec's
`…ToMap`/`…FromMap`. Older app versions keep the field intact on the server
(unknown keys are preserved), and field-level collections stamp it
independently. Give `…FromMap` a sensible default for payloads that lack it.

**Make a setting device-local:** add its name to `SettingsSync.localOnlyFields`
(decision 3, §7). It's then never uploaded or overwritten.

**Change a merge rule:** change the rule on the server first (old clients just
send data), bump `soloSnapshotSchemaVersion` when the client starts sending
something the old rule would mishandle, and add a case to
`TodoApi.Tests/SoloSyncMergeRulesTests.cs`.

**Move to Phase 1/2:** the registry and tracker are the client half of the
records protocol. `SyncCollection` stays as is; the transport in
`SoloSyncService._syncOnce` switches from `/api/solo/merge` to `/api/sync`
with a cursor, and the tracker gains tombstones (`deleted`) and HLC stamps in
place of wall-clock "now".

### 9.5 Still open after Phase 0

- Downloads are full when another device wrote since this device's last sync
  (Phase 1/2 brings cursor-based deltas down).
- No deletes/tombstones (P3), points still max-merged (P4), project counters
  still overwrite (P7), UTC streaks on the server (P10), media paths (P11),
  logout doesn't wipe journal/projects (P12), wall-clock stamps (P14).
- Change detection scans every record on each sync: fine for thousands of
  records, replaced by write-site tracking in Phase 2.
- Response compression is on for all JSON, including auth responses. Those
  don't reflect attacker-controlled input, so BREACH-style attacks don't apply
  today; keep it that way or exclude `/api/auth` if that changes.

