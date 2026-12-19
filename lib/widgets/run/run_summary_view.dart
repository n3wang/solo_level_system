import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/utils/park_store.dart';
import 'package:solo_level_system/utils/route_card_service.dart';
import 'package:solo_level_system/utils/run_insights_service.dart';
import 'package:solo_level_system/utils/run_session_store.dart';
import 'package:solo_level_system/widgets/common/button_components.dart';
import 'package:solo_level_system/widgets/run/route_thumbnail.dart';
import 'package:solo_level_system/widgets/run/run_route_map.dart';

/// Finished-run page: map on top, stats, park and route-card results.
///
/// The map is loaded once, right after the run, and saved as a PNG. Later
/// views (history, route cards) show that PNG and only load a live map when
/// the user asks to explore it.
class RunSummaryView extends StatefulWidget {
  final RunSession session;

  /// True right after the run: records parks and route runs. False for
  /// history, which only reads what was recorded.
  final bool fresh;
  final VoidCallback onDone;

  const RunSummaryView({
    super.key,
    required this.session,
    required this.fresh,
    required this.onDone,
  });

  @override
  State<RunSummaryView> createState() => _RunSummaryViewState();
}

class _RunSummaryViewState extends State<RunSummaryView> {
  final _store = RunSessionStore.instance;
  late Future<RunInsights> _insights;
  String? _snapshotPath;
  CardModel? _savedCard;
  bool _suggestionDismissed = false;
  bool _saving = false;
  final _nameController = TextEditingController();

  RunSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _snapshotPath = _existingSnapshot();
    _insights = _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<RunInsights> _load() async {
    CardModel? target;
    final targetId = _session.targetRouteCardId;
    if (targetId != null) {
      for (final card in RouteCardService.routeCardsSync()) {
        if (card.id == targetId) target = card;
      }
    }
    final insights = widget.fresh
        ? await RunInsightsService.process(_session, targetCard: target)
        : await RunInsightsService.view(_session);
    final dominant = insights.dominant;
    if (dominant != null && _nameController.text.isEmpty) {
      _nameController.text = RouteCardService.suggestedName(
        dominant.park.name,
        insights.segments,
      );
    }
    return insights;
  }

  String? _existingSnapshot() {
    final id = _session.workoutSessionId;
    if (id == null) return null;
    final path = _store.historyRow(id)?.additionalData['mapSnapshot'];
    if (path is String && File(path).existsSync()) return path;
    return null;
  }

  Future<void> _saveSnapshot(List<int> bytes, RunInsights insights) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/run_maps');
      if (!folder.existsSync()) folder.createSync(recursive: true);
      final file = File('${folder.path}/${_session.id}.png');
      await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);
      final id = _session.workoutSessionId;
      if (id != null) {
        await _store.updateHistoryData(id, {'mapSnapshot': file.path});
      }
      final card = insights.matchedCard ?? _savedCard;
      if (card != null && card.metadata['localImagePath'] == null) {
        await RouteCardService.setSnapshot(card, file.path);
      }
      if (mounted) setState(() => _snapshotPath = file.path);
    } catch (_) {}
  }

  List<ParkOverlay> _overlays(RunInsights insights) {
    return [
      for (final visit in insights.visits)
        ParkOverlay(
          park: visit.park,
          captured: visit.captured,
          cells:
              ParkStore.instance.capture(visit.park.osmId)?.cells ??
              visit.cells,
        ),
    ];
  }

  Future<void> _saveRouteCard(RunInsights insights) async {
    final dominant = insights.dominant;
    if (dominant == null || _saving) return;
    setState(() => _saving = true);
    final name = _nameController.text.trim().isEmpty
        ? RouteCardService.suggestedName(dominant.park.name, insights.segments)
        : _nameController.text.trim();
    final card = await RouteCardService.saveFromRun(
      name: name,
      parkOsmId: dominant.park.osmId,
      parkName: dominant.park.name,
      session: _session,
      segments: insights.segments,
      workoutId: _session.workoutSessionId,
      snapshotPath: _snapshotPath,
    );
    final id = _session.workoutSessionId;
    if (id != null) {
      await _store.updateHistoryData(id, {'routeCardId': card.id});
    }
    if (!mounted) return;
    setState(() {
      _savedCard = card;
      _saving = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved "$name". It is on the Run page.')),
    );
  }

  void _openFullMap(RunInsights insights) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Route')),
          body: RunRouteMap(
            segments: insights.segments,
            parks: _overlays(insights),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RunInsights>(
      future: _insights,
      builder: (context, snap) {
        final insights = snap.data;
        return ListView(
          padding: EdgeInsets.zero,
          children: [
            _hero(context, insights),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: _body(context, insights),
            ),
          ],
        );
      },
    );
  }

  Widget _hero(BuildContext context, RunInsights? insights) {
    final height = MediaQuery.sizeOf(context).height * 0.42;
    final segments =
        insights?.segments ?? RunSessionStore.simplifiedSegments(_session);
    Widget child;
    if (segments.isEmpty) {
      child = ColoredBox(
        color: AppColorPalette.grey300,
        child: const Center(child: Icon(Icons.directions_run, size: 64)),
      );
    } else if (_snapshotPath != null) {
      child = Image.file(File(_snapshotPath!), fit: BoxFit.cover);
    } else if (insights == null) {
      child = Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: const Color(0xFFE8F0E3),
            child: RouteThumbnail(segments: segments, color: kRunRouteColor),
          ),
          const Center(child: CircularProgressIndicator()),
        ],
      );
    } else {
      child = RunRouteMap(
        segments: insights.segments,
        parks: _overlays(insights),
        interactive: false,
        onSnapshot: (bytes) => _saveSnapshot(bytes, insights),
      );
    }
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (insights != null && segments.isNotEmpty)
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: () => _openFullMap(insights)),
              ),
            ),
          Positioned(
            left: 12,
            top: 12,
            child: _RoundButton(icon: Icons.arrow_back, onTap: widget.onDone),
          ),
          if (insights != null && segments.isNotEmpty)
            Positioned(
              right: 12,
              bottom: 12,
              child: _RoundButton(
                icon: Icons.open_in_full,
                onTap: () => _openFullMap(insights),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, RunInsights? insights) {
    final ended = _session.endedAt ?? _session.lastAliveAt;
    final elapsed = _session.elapsedAt(ended);
    final moving = _session.movingTimeAt(ended);
    final pace = _session.avgPaceLabelAt(ended);
    final interrupted = _session.status == 'interrupted';
    final when = DateFormat('EEE d MMM · HH:mm').format(_session.startedAt);
    final place = insights?.placeName;
    final title = insights?.dominant != null
        ? 'Run in ${insights!.dominant!.park.name}'
        : 'Run';
    final card = _savedCard ?? insights?.matchedCard;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          place == null ? when : '$when · $place',
          style: TextStyle(color: AppColorPalette.textSecondary),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        if (interrupted) ...[
          const SizedBox(height: 4),
          Text(
            'Saved through the last check-in, before the phone restarted.',
            style: TextStyle(color: AppColorPalette.textSecondary),
          ),
        ],
        if (insights != null) ..._badges(insights, card),
        const SizedBox(height: 16),
        _StatGrid(
          items: [
            _Stat('Distance', _session.distanceLabel ?? '—'),
            _Stat('Avg Pace', pace ?? '—'),
            _Stat('Moving Time', RunSession.formatClock(moving)),
            _Stat('Elapsed Time', RunSession.formatClock(elapsed)),
            if (_session.steps != null && _session.steps! > 0)
              _Stat('Steps', '${_session.steps}'),
          ],
        ),
        if (widget.fresh &&
            insights != null &&
            insights.canSuggestRoute &&
            _savedCard == null &&
            !_suggestionDismissed) ...[
          const SizedBox(height: 16),
          _suggestion(insights),
        ],
        const SizedBox(height: 24),
        PrimaryActionButton(text: 'Done', onPressed: widget.onDone),
      ],
    );
  }

  List<Widget> _badges(RunInsights insights, CardModel? card) {
    final out = <Widget>[];
    for (final visit in insights.visits.where((v) => v.captured)) {
      final isNew = insights.newParkIds.contains(visit.park.osmId);
      out.add(
        _Badge(
          icon: isNew ? Icons.flag : Icons.park,
          text: isNew
              ? 'New park captured: ${visit.park.name}'
              : 'Ran through ${visit.park.name}',
        ),
      );
    }
    if (card != null) {
      final best = RouteCardService.bestSecondsOf(card);
      out.add(
        _Badge(
          icon: insights.newBest ? Icons.emoji_events : Icons.route,
          text:
              '${card.title} · run #${RouteCardService.runCountOf(card)}'
              '${best != null ? ' · best ${RunSession.formatClock(Duration(seconds: best))}' : ''}'
              '${insights.newBest && RouteCardService.runCountOf(card) > 1 ? ' · new best!' : ''}',
        ),
      );
    }
    if (insights.parksPending) {
      out.add(
        const _Badge(
          icon: Icons.cloud_off,
          text: 'Parks will be checked next time the phone is online.',
        ),
      );
    }
    if (out.isEmpty) return out;
    return [const SizedBox(height: 12), ...out];
  }

  Widget _suggestion(RunInsights insights) {
    final dominant = insights.dominant!;
    final loop = RouteCardService.isLoop(insights.segments);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColorPalette.grey300.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Looks like a ${dominant.park.name} run',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            '${_session.distanceLabel ?? ''} ${loop ? 'loop' : 'route'}. '
            'Save it as a route card to run it again from the Run page.',
            style: TextStyle(color: AppColorPalette.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Route name',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _suggestionDismissed = true),
                child: const Text('Dismiss'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _saving ? null : () => _saveRouteCard(insights),
                icon: const Icon(Icons.bookmark_add),
                label: const Text('Save route card'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _RoundButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.black87),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Badge({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColorPalette.grey300.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: kRunRouteColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat {
  final String label;
  final String value;

  const _Stat(this.label, this.value);
}

class _StatGrid extends StatelessWidget {
  final List<_Stat> items;

  const _StatGrid({required this.items});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      runSpacing: 16,
      children: [
        for (final item in items)
          FractionallySizedBox(
            widthFactor: 0.5,
            child: Column(
              children: [
                Text(
                  item.label,
                  style: TextStyle(color: AppColorPalette.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  item.value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
