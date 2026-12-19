import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// One-time gesture hints. Each control hint is split into parts (one per
/// gesture); a part is marked "seen" the first time the user performs that
/// gesture, and a hint disappears for good once all its parts are seen.
/// Persisted per install in the `app_init_flags` box.
class UiHints {
  UiHints._();

  static const _boxName = 'app_init_flags';

  // Pomodoro timer (home).
  static const timerTapToStart = 'hint_seen_timer_tap_to_start';
  static const timerSwipeFinish = 'hint_seen_timer_swipe_finish';
  static const timerSwipeReset = 'hint_seen_timer_swipe_reset';
  static const timerTapToStop = 'hint_seen_timer_tap_to_stop';

  // Music tile under the timer.
  static const musicTapMute = 'hint_seen_music_tap_mute';
  static const musicLongPressPick = 'hint_seen_music_long_press_pick';
  static const musicSwipeRandom = 'hint_seen_music_swipe_random';

  // Desktop menu-bar timer.
  static const desktopTimerTap = 'hint_seen_desktop_timer_tap';

  // Run / program sessions.
  static const runTapStart = 'hint_seen_run_tap_start';
  static const runTapPause = 'hint_seen_run_tap_pause';
  static const programTapPause = 'hint_seen_program_tap_pause';

  // Set session summary list.
  static const setPlanSwipeRemove = 'hint_seen_set_plan_swipe_remove';
  static const setPlanDragReorder = 'hint_seen_set_plan_drag_reorder';

  static bool isSeen(String key) {
    if (!Hive.isBoxOpen(_boxName)) return false;
    return Hive.box(_boxName).get(key) == true;
  }

  static bool allSeen(Iterable<String> keys) => keys.every(isSeen);

  static void markSeen(String key) {
    if (!Hive.isBoxOpen(_boxName)) return;
    final box = Hive.box(_boxName);
    if (box.get(key) == true) return;
    box.put(key, true);
  }

  /// Notifies when any of [keys] changes, so hint widgets rebuild (turn a
  /// part green / disappear) right after the gesture.
  static ValueListenable<Object?> listenable(List<String> keys) {
    if (!Hive.isBoxOpen(_boxName)) return ValueNotifier<Object?>(null);
    return Hive.box(_boxName).listenable(keys: keys);
  }
}
