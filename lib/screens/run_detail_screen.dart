import 'package:flutter/material.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/utils/run_session_store.dart';
import 'package:solo_level_system/widgets/run/run_summary_view.dart';

/// A past run from workout history. Shows the saved map picture, so opening
/// it costs no map load unless the user expands the map.
class RunDetailScreen extends StatefulWidget {
  final WorkoutSessionModel workout;

  const RunDetailScreen({super.key, required this.workout});

  @override
  State<RunDetailScreen> createState() => _RunDetailScreenState();
}

class _RunDetailScreenState extends State<RunDetailScreen> {
  late final Future<RunSession?> _session = RunSessionStore.instance
      .loadForWorkout(widget.workout);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<RunSession?>(
        future: _session,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final session = snap.data;
          if (session == null) {
            return _Missing(workout: widget.workout);
          }
          return RunSummaryView(
            session: session,
            fresh: false,
            onDone: () => Navigator.pop(context),
          );
        },
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  final WorkoutSessionModel workout;

  const _Missing({required this.workout});

  @override
  Widget build(BuildContext context) {
    final distance = workout.additionalData['distanceMeters'];
    final seconds = workout.additionalData['elapsedSeconds'];
    return Scaffold(
      appBar: AppBar(title: const Text('Run')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (seconds is num)
              Text(
                'Time: ${RunSession.formatClock(Duration(seconds: seconds.toInt()))}',
              ),
            if (distance is num && distance > 0)
              Text('Distance: ${RunSession.formatMeters(distance.toDouble())}'),
            const SizedBox(height: 12),
            const Text('The route for this run is not stored on this phone.'),
          ],
        ),
      ),
    );
  }
}
