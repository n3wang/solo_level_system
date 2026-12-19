import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/chrono_atlas_map_config.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:solo_level_system/utils/run_sensors.dart';
import 'package:solo_level_system/utils/run_session_keeper.dart';
import 'package:solo_level_system/utils/run_session_store.dart';
import 'package:solo_level_system/widgets/common/button_components.dart';
import 'package:syncfusion_flutter_maps/maps.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:solo_level_system/utils/ui_hints.dart';
import 'package:solo_level_system/widgets/common/gesture_hint.dart';

class RunSessionScreen extends StatefulWidget {
  const RunSessionScreen({super.key});

  @override
  State<RunSessionScreen> createState() => _RunSessionScreenState();
}

class _RunSessionScreenState extends State<RunSessionScreen> {
  final _store = RunSessionStore.instance;
  final _sensors = RunSensors();
  RunSession? _session;
  bool _loading = true;
  bool _busy = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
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
      await RunSessionKeeper.instance.stopTracking();
      if (!mounted) return;
      setState(() {
        _session = finished;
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
    RunSessionKeeper.instance.track(session);
    _session = session;
    await _sensors.start(onPoint: _onPoint, onSteps: _onSteps);
    await _enableWakelock(session.status == 'active');
    _ensureTick();
    if (!mounted) return;
    setState(() {
      _session = session;
      _loading = false;
    });
  }

  void _onPoint(TrackPoint point) {
    final session = _session;
    if (session == null || session.status != 'active') return;
    session.addTrackPoint(point);
    if (mounted) setState(() {});
  }

  void _onSteps(int cumulative) {
    final session = _session;
    if (session == null || session.status != 'active') return;
    session.applyStepCounter(cumulative);
    if (mounted) setState(() {});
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
    final session = await _store.start(startedElapsedRealtimeMs: mono);
    RunSessionKeeper.instance.track(session);
    _session = session;
    await _sensors.start(onPoint: _onPoint, onSteps: _onSteps);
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
      session.beginPause(now, latestStepReading: _sensors.latestSteps);
      await _enableWakelock(false);
    } else {
      session.endPause(now, latestStepReading: _sensors.latestSteps);
      await _enableWakelock(true);
    }
    await _store.save(session);
    await RunSessionKeeper.instance.flush();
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
    await _sensors.stop();
    await RunSessionKeeper.instance.stopTracking();
    await _enableWakelock(false);
    _tick?.cancel();
    if (!mounted) return;
    setState(() {
      _session = finished;
      _busy = false;
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _sensors.stop();
    RunSessionKeeper.instance.flush();
    _enableWakelock(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final finished = session != null && !session.isOpen;
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : finished
            ? _Summary(session: session)
            : session == null
            ? _ReadyPane(busy: _busy, onStart: _start)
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

  const _ReadyPane({required this.busy, required this.onStart});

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
            child: const _RunStage(
              elapsed: '00:00',
              hint: 'Tap to start',
              hintKey: UiHints.runTapStart,
              filledBars: 0,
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

  @override
  Widget build(BuildContext context) {
    final elapsedDuration = session.elapsedAt(DateTime.now());
    final elapsed = RunSession.formatClock(elapsedDuration);
    final paused = session.status == 'paused';
    final seconds = elapsedDuration.inSeconds;
    final filledBars = ((seconds % 60) ~/ 10).clamp(0, 5);
    final distance = session.distanceLabel;
    final steps = session.steps;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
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
                _topClock(seconds),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: busy
                ? null
                : () {
                    UiHints.markSeen(UiHints.runTapPause);
                    onPause();
                  },
            behavior: HitTestBehavior.opaque,
            child: _RunStage(
              elapsed: elapsed,
              hint: paused ? 'Tap to Resume' : 'Tap to Pause',
              hintKey: UiHints.runTapPause,
              filledBars: filledBars,
            ),
          ),
        ),
        if (paused)
          _RunExtras(
            caption: 'Exit leaves this run paused. End run saves it.',
            slots: [
              _RunSlot(icon: Icons.timer, label: 'Time', value: elapsed),
              _RunSlot(
                icon: Icons.directions_walk,
                label: 'Steps',
                value: steps != null && steps > 0 ? '$steps' : '—',
              ),
              _RunSlot(
                icon: Icons.straighten,
                label: 'Distance',
                value: distance ?? '—',
              ),
            ],
            action: TextButton.icon(
              onPressed: busy ? null : onStop,
              icon: const Icon(Icons.stop),
              label: const Text('End run'),
            ),
          ),
      ],
    );
  }

  String _topClock(int seconds) {
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    if (minutes > 0) {
      return '$minutes:${secs.toString().padLeft(2, '0')}';
    }
    return '0:${secs.toString().padLeft(2, '0')}';
  }
}

class _RunStage extends StatelessWidget {
  final String elapsed;
  final String hint;
  final String hintKey;
  final int filledBars;

  const _RunStage({
    required this.elapsed,
    required this.hint,
    required this.hintKey,
    required this.filledBars,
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
                    child: Icon(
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
          const Text(
            'Run',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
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
  final String? value;

  const _RunSlot({required this.icon, required this.label, this.value});
}

class _RunExtras extends StatelessWidget {
  final String caption;
  final List<_RunSlot> slots;
  final Widget? action;

  const _RunExtras({
    required this.caption,
    required this.slots,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (action != null)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [action!]),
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
                              border: Border.all(color: AppColorPalette.grey300),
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
                        Text(
                          slot.value ?? '',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColorPalette.textSecondary,
                          ),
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

class _Summary extends StatelessWidget {
  final RunSession session;

  const _Summary({required this.session});

  @override
  Widget build(BuildContext context) {
    final ended = session.endedAt ?? session.lastAliveAt;
    final elapsed = RunSession.formatClock(session.elapsedAt(ended));
    final segments = RunSession.segmentsOf(session.points);
    final interrupted = session.status == 'interrupted';

    final accent = Theme.of(context).primaryColor;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Run',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 24),
        Text(
          elapsed,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 48,
            fontWeight: FontWeight.bold,
            color: accent,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          interrupted
              ? 'Saved through the last check-in, before the phone restarted.'
              : 'Saved on this phone.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColorPalette.textSecondary),
        ),
        const SizedBox(height: 24),
        _StatRow(label: 'Time', value: elapsed),
        if (session.distanceLabel != null)
          _StatRow(label: 'Distance', value: session.distanceLabel!),
        if (session.steps != null && session.steps! > 0)
          _StatRow(label: 'Steps', value: '${session.steps}'),
        if (segments.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Route', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SizedBox(
            height: 160,
            child: CustomPaint(
              painter: _RoutePainter(
                segments: segments,
                color: AppColorPalette.color2,
              ),
              child: const SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 16),
          Text('Map', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Street tiles load when this phone is online.',
            style: TextStyle(
              color: AppColorPalette.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(height: 220, child: _StreetMap(segments: segments)),
        ],
        const SizedBox(height: 24),
        PrimaryActionButton(
          text: 'Done',
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;

  const _StatRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: AppColorPalette.textSecondary)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  final List<List<TrackPoint>> segments;
  final Color color;

  _RoutePainter({required this.segments, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    var minLat = segments.first.first.lat;
    var maxLat = minLat;
    var minLng = segments.first.first.lng;
    var maxLng = minLng;
    for (final segment in segments) {
      for (final point in segment) {
        minLat = math.min(minLat, point.lat);
        maxLat = math.max(maxLat, point.lat);
        minLng = math.min(minLng, point.lng);
        maxLng = math.max(maxLng, point.lng);
      }
    }
    final latSpan = math.max(maxLat - minLat, 0.0001);
    final lngSpan = math.max(maxLng - minLng, 0.0001);
    const pad = 12.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final segment in segments) {
      final path = Path();
      for (var i = 0; i < segment.length; i++) {
        final point = segment[i];
        final x =
            pad + ((point.lng - minLng) / lngSpan) * (size.width - pad * 2);
        final y =
            pad + ((maxLat - point.lat) / latSpan) * (size.height - pad * 2);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RoutePainter oldDelegate) =>
      oldDelegate.segments != segments || oldDelegate.color != color;
}

class _StreetMap extends StatelessWidget {
  final List<List<TrackPoint>> segments;

  const _StreetMap({required this.segments});

  @override
  Widget build(BuildContext context) {
    final points = segments.expand((segment) => segment).toList();
    var minLat = points.first.lat;
    var maxLat = minLat;
    var minLng = points.first.lng;
    var maxLng = minLng;
    for (final point in points) {
      minLat = math.min(minLat, point.lat);
      maxLat = math.max(maxLat, point.lat);
      minLng = math.min(minLng, point.lng);
      maxLng = math.max(maxLng, point.lng);
    }
    final span = math.max(maxLat - minLat, maxLng - minLng);
    final zoom = span < 0.005
        ? 15
        : span < 0.02
        ? 14
        : span < 0.05
        ? 13
        : span < 0.2
        ? 11
        : span < 1
        ? 9
        : 6;
    final center = MapLatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2);
    final polylines = segments
        .map(
          (segment) => MapPolyline(
            points: segment
                .map((point) => MapLatLng(point.lat, point.lng))
                .toList(),
            color: AppColorPalette.color2,
            width: 4,
          ),
        )
        .toSet();

    return SfMaps(
      layers: [
        MapTileLayer(
          urlTemplate: ChronoAtlasMapConfig.tileUrlTemplate,
          initialFocalLatLng: center,
          initialZoomLevel: zoom,
          zoomPanBehavior: MapZoomPanBehavior(
            zoomLevel: zoom.toDouble(),
            focalLatLng: center,
            showToolbar: false,
          ),
          sublayers: [MapPolylineLayer(polylines: polylines)],
        ),
      ],
    );
  }
}
