import 'dart:async';

import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/park_store.dart';
import 'package:solo_level_system/utils/route_card_service.dart';
import 'package:solo_level_system/utils/route_geometry.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:solo_level_system/utils/run_session_keeper.dart';
import 'package:solo_level_system/utils/run_session_store.dart';
import 'package:solo_level_system/widgets/run/route_thumbnail.dart';
import 'package:solo_level_system/widgets/run/run_route_map.dart';
import 'package:solo_level_system/widgets/run/run_summary_view.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:solo_level_system/utils/ui_hints.dart';
import 'package:solo_level_system/widgets/common/gesture_hint.dart';

class RunSessionScreen extends StatefulWidget {
  /// Route card to follow. Saved on the run so it survives leaving the screen.
  final CardModel? targetRoute;

  const RunSessionScreen({super.key, this.targetRoute});

  @override
  State<RunSessionScreen> createState() => _RunSessionScreenState();
}

class _RunSessionScreenState extends State<RunSessionScreen> {
  final _store = RunSessionStore.instance;
  final _keeper = RunSessionKeeper.instance;
  RunSession? _session;
  bool _loading = true;
  bool _busy = false;

  /// True when the summary belongs to a run that just ended here (records
  /// parks and route runs once).
  bool _freshSummary = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _keeper.revision.addListener(_onSensor);
    _load();
  }

  void _onSensor() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final session = await _store.loadActive();
    if (!mounted) return;
    if (session == null) {
      setState(() => _loading = false);
      return;
    }
    final nowMono = await RunPlatform.monotonicMillis();
    if (!mounted) return;
    if (RunSession.deviceRebooted(
      startedElapsedRealtimeMs: session.startedElapsedRealtimeMs,
      nowElapsedRealtimeMs: nowMono,
    )) {
      final finished = await _store.finish(
        session,
        endedAt: session.lastAliveAt,
        status: 'interrupted',
      );
      await _keeper.stopTracking();
      if (!mounted) return;
      setState(() {
        _session = finished;
        _freshSummary = true;
        _loading = false;
      });
      return;
    }
    if (!RunSessionKeeper.acknowledgedThisProcess) {
      final choice = await _askRecovery(session);
      if (!mounted) return;
      if (choice == _Recovery.stopped) {
        final finished = await _store.finish(
          session,
          endedAt: session.lastAliveAt,
          status: 'completed',
        );
        if (!mounted) return;
        setState(() {
          _session = finished;
          _freshSummary = true;
          _loading = false;
        });
        return;
      }
      if (choice == _Recovery.discard) {
        await _store.discard(session);
        if (!mounted) return;
        setState(() {
          _session = null;
          _loading = false;
        });
        return;
      }
    }
    // The keeper may already hold this run (screen reopened mid-run): keep
    // its in-memory copy, which has the latest points.
    final live = _keeper.session?.id == session.id ? _keeper.session! : session;
    _keeper.track(live);
    _session = live;
    await _keeper.startSensors();
    await _enableWakelock(live.status == 'active');
    _ensureTick();
    if (!mounted) return;
    setState(() {
      _session = live;
      _loading = false;
    });
  }

  void _ensureTick() {
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _enableWakelock(bool on) async {
    try {
      if (on) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {}
  }

  Future<_Recovery> _askRecovery(RunSession session) async {
    final elapsed = RunSession.formatClock(
      session.elapsedAt(session.lastAliveAt),
    );
    final choice = await showDialog<_Recovery>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('Run still open'),
          content: Text(
            'Last check-in was $elapsed after the start. '
            'The clock can keep that gap, or the run can end at the check-in.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _Recovery.discard),
              child: const Text('Discard'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, _Recovery.stopped),
              child: const Text('I stopped'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, _Recovery.stillRunning),
              child: const Text('Still running'),
            ),
          ],
        );
      },
    );
    return choice ?? _Recovery.stillRunning;
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    final mono = await RunPlatform.monotonicMillis();
    final session = await _store.start(
      startedElapsedRealtimeMs: mono,
      targetRouteCardId: widget.targetRoute?.id,
    );
    _keeper.track(session);
    _session = session;
    await _keeper.startSensors();
    await _enableWakelock(true);
    _ensureTick();
    if (!mounted) return;
    setState(() {
      _session = session;
      _busy = false;
    });
  }

  Future<void> _togglePause() async {
    final session = _session;
    if (session == null || _busy) return;
    final now = DateTime.now();
    if (session.status == 'active') {
      session.beginPause(now, latestStepReading: _keeper.latestSteps);
      await _enableWakelock(false);
    } else {
      session.endPause(now, latestStepReading: _keeper.latestSteps);
      await _enableWakelock(true);
    }
    await _store.save(session);
    await _keeper.flush();
    if (mounted) setState(() {});
  }

  Future<void> _stop() async {
    final session = _session;
    if (session == null || _busy) return;
    final end = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End this run?'),
        content: const Text(
          'The timer stops and the summary stays on this phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep going'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End run'),
          ),
        ],
      ),
    );
    if (end != true || !mounted) return;
    setState(() => _busy = true);
    final finished = await _store.finish(
      session,
      endedAt: DateTime.now(),
      status: 'completed',
    );
    await _keeper.stopTracking();
    await _enableWakelock(false);
    _tick?.cancel();
    if (!mounted) return;
    setState(() {
      _session = finished;
      _freshSummary = true;
      _busy = false;
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _keeper.revision.removeListener(_onSensor);
    // Sensors stay with the keeper so an open run keeps recording.
    _keeper.flush();
    _enableWakelock(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final finished = session != null && !session.isOpen;
    if (finished) {
      return Scaffold(
        body: RunSummaryView(
          session: session,
          fresh: _freshSummary,
          onDone: () => Navigator.pop(context),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : session == null
            ? _ReadyPane(
                busy: _busy,
                onStart: _start,
                targetRoute: widget.targetRoute,
              )
            : _LivePane(
                session: session,
                busy: _busy,
                onPause: _togglePause,
                onStop: _stop,
              ),
      ),
    );
  }
}

enum _Recovery { stillRunning, stopped, discard }

class _ReadyPane extends StatelessWidget {
  final bool busy;
  final VoidCallback onStart;
  final CardModel? targetRoute;

  const _ReadyPane({
    required this.busy,
    required this.onStart,
    this.targetRoute,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.exit_to_app),
                label: const Text('Exit'),
              ),
              const Text(
                '0:00',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: busy
                ? null
                : () {
                    UiHints.markSeen(UiHints.runTapStart);
                    onStart();
                  },
            behavior: HitTestBehavior.opaque,
            child: _RunStage(
              elapsed: '00:00',
              hint: 'Tap to start',
              hintKey: UiHints.runTapStart,
              filledBars: 0,
              title: targetRoute?.title ?? 'Run',
              preview: targetRoute == null
                  ? null
                  : RouteThumbnail(
                      segments: RouteCardService.segmentsOf(targetRoute!),
                      color: kRunRouteColor,
                      strokeWidth: 4,
                      padding: const EdgeInsets.all(24),
                    ),
            ),
          ),
        ),
        const _RunExtras(
          caption:
              'Time is kept on this phone if the app closes. Steps, distance, and the map appear when the phone can provide them.',
          slots: [
            _RunSlot(icon: Icons.timer, label: 'Time'),
            _RunSlot(icon: Icons.directions_walk, label: 'Steps'),
            _RunSlot(icon: Icons.straighten, label: 'Distance'),
          ],
        ),
      ],
    );
  }
}

class _LivePane extends StatelessWidget {
  final RunSession session;
  final bool busy;
  final VoidCallback onPause;
  final VoidCallback onStop;

  const _LivePane({
    required this.session,
    required this.busy,
    required this.onPause,
    required this.onStop,
  });

  List<List<GeoPoint>> _segments() {
    final segments = RunSession.segmentsOf(
      session.points,
    ).map((s) => s.map((p) => GeoPoint(p.lat, p.lng)).toList()).toList();
    if (segments.isEmpty && session.points.isNotEmpty) {
      final p = session.points.last;
      return [
        [GeoPoint(p.lat, p.lng)],
      ];
    }
    return segments;
  }

  List<List<GeoPoint>> _ghost() {
    final id = session.targetRouteCardId;
    if (id == null) return const [];
    for (final card in RouteCardService.routeCardsSync()) {
      if (card.id == id) return RouteCardService.segmentsOf(card);
    }
    return const [];
  }

  /// Parks already cached near the runner. Never fetches during a run.
  List<ParkOverlay> _parks(List<List<GeoPoint>> segments) {
    final all = segments.expand((s) => s);
    final b = GeoBounds.of(all);
    if (b == null) return const [];
    const pad = 0.01;
    final area = GeoBounds(
      b.south - pad,
      b.west - pad,
      b.north + pad,
      b.east + pad,
    );
    return [
      for (final park in ParkStore.instance.cachedParksFor(area))
        ParkOverlay(
          park: park,
          captured: ParkStore.instance.capture(park.osmId) != null,
          cells: ParkStore.instance.capture(park.osmId)?.cells ?? const {},
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final elapsedDuration = session.elapsedAt(now);
    final elapsed = RunSession.formatClock(elapsedDuration);
    final paused = session.status == 'paused';
    final distance = session.distanceLabel;
    final pace = session.avgPaceLabelAt(now);
    final steps = session.steps;
    final segments = _segments();
    final ghost = _ghost();
    final fix = RunSessionKeeper.instance.lastFix;
    final here = fix == null ? null : GeoPoint(fix.lat, fix.lng);
    final accent = Theme.of(context).primaryColor;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (paused)
                TextButton.icon(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.exit_to_app),
                  label: const Text('Exit'),
                )
              else
                const SizedBox(width: 80),
              Text(
                paused ? 'Paused' : 'Recording',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: paused ? AppColorPalette.textSecondary : accent,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: segments.isEmpty && ghost.isEmpty && here == null
                  ? Container(
                      color: AppColorPalette.white,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.directions_run,
                            size: 96,
                            color: AppColorPalette.color2,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            RunPlatform.hasGps
                                ? 'Acquiring GPS…'
                                : 'GPS is only recorded on a phone.',
                            style: TextStyle(
                              color: AppColorPalette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    )
                  : RunRouteMap(
                      live: true,
                      segments: segments,
                      ghost: ghost,
                      here: here,
                      parks: _parks(segments),
                    ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            elapsed,
            style: TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.bold,
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _LiveStat(label: 'Distance', value: distance ?? '—'),
              _LiveStat(label: 'Avg Pace', value: pace ?? '—'),
              _LiveStat(
                label: 'Steps',
                value: steps != null && steps > 0 ? '$steps' : '—',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: busy
                      ? null
                      : () {
                          UiHints.markSeen(UiHints.runTapPause);
                          onPause();
                        },
                  icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                  label: Text(paused ? 'Resume' : 'Pause'),
                ),
              ),
              if (paused) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: busy ? null : onStop,
                    icon: const Icon(Icons.stop),
                    label: const Text('End run'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (paused)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Exit leaves this run paused. End run saves it.',
              style: TextStyle(
                fontSize: 12,
                color: AppColorPalette.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _LiveStat extends StatelessWidget {
  final String label;
  final String value;

  const _LiveStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: AppColorPalette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RunStage extends StatelessWidget {
  final String elapsed;
  final String hint;
  final String hintKey;
  final int filledBars;
  final String title;
  final Widget? preview;

  const _RunStage({
    required this.elapsed,
    required this.hint,
    required this.hintKey,
    required this.filledBars,
    this.title = 'Run',
    this.preview,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).primaryColor;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.maxWidth < constraints.maxHeight
                    ? constraints.maxWidth
                    : constraints.maxHeight;
                return Center(
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: AppColorPalette.white,
                    ),
                    child:
                        preview ??
                        Icon(
                          Icons.directions_run,
                          size: size * 0.45,
                          color: AppColorPalette.color2,
                        ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          Text(
            title,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Text(
            elapsed,
            style: TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.bold,
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(6, (index) {
              final filled = index < filledBars;
              return Container(
                width: 40,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: filled ? accent : AppColorPalette.grey300,
                  borderRadius: BorderRadius.circular(4),
                ),
              );
            }),
          ),
          const SizedBox(height: 24),
          GestureHint(
            parts: [HintPart(hintKey, hint)],
            style: TextStyle(
              fontSize: 16,
              color: AppColorPalette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RunSlot {
  final IconData icon;
  final String label;

  const _RunSlot({required this.icon, required this.label});
}

class _RunExtras extends StatelessWidget {
  final String caption;
  final List<_RunSlot> slots;

  const _RunExtras({required this.caption, required this.slots});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This run',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final slot in slots)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              color: AppColorPalette.white,
                              border: Border.all(
                                color: AppColorPalette.grey300,
                              ),
                            ),
                            child: Icon(
                              slot.icon,
                              color: AppColorPalette.color2,
                              size: 28,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          slot.label,
                          style: const TextStyle(fontSize: 10),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            caption,
            style: TextStyle(
              fontSize: 12,
              color: AppColorPalette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
