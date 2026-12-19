// lib/screens/workout_history_screen.dart
import 'package:flutter/material.dart';
import 'package:solo_level_system/screens/run_detail_screen.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/utils/dev_data.dart';
import 'package:solo_level_system/widgets/common/index.dart';

class WorkoutHistoryScreen extends StatefulWidget {
  const WorkoutHistoryScreen({super.key});

  @override
  _WorkoutHistoryScreenState createState() => _WorkoutHistoryScreenState();
}

class _WorkoutHistoryScreenState extends State<WorkoutHistoryScreen> {
  bool _isLoading = true;
  String _selectedPeriod = 'all';
  String _selectedType = 'all';

  final List<String> _periods = ['all', 'week', 'month', '3months', 'year'];
  final List<String> _types = ['all', 'routine', 'custom', 'template'];

  @override
  void initState() {
    super.initState();
    _initializeData();
  }

  Future<void> _initializeData() async {
    await _ensureBoxIsOpen<WorkoutSessionModel>('workoutSessions');
    setState(() {
      _isLoading = false;
    });
  }

  Future<void> _ensureBoxIsOpen<T>(String boxName) async {
    if (!Hive.isBoxOpen(boxName)) {
      await Hive.openBox<T>(boxName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _isLoading
          ? LoadingIndicator(message: 'Loading workout history...')
          : Column(
              children: [
                _buildFiltersSection(),
                Expanded(child: _buildHistoryList()),
              ],
            ),
    );
  }

  Widget _buildFiltersSection() {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: CustomDropdownField<String>(
              value: _selectedPeriod,
              labelText: 'Time Period',
              items: _periods.map((period) {
                return DropdownMenuItem(
                  value: period,
                  child: Text(_formatPeriodName(period)),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedPeriod = value ?? 'all';
                });
              },
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: CustomDropdownField<String>(
              value: _selectedType,
              labelText: 'Workout Type',
              items: _types.map((type) {
                return DropdownMenuItem(
                  value: type,
                  child: Text(_formatTypeName(type)),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedType = value ?? 'all';
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryList() {
    return ValueListenableBuilder(
      valueListenable: Hive.box<WorkoutSessionModel>(
        'workoutSessions',
      ).listenable(),
      builder: (context, Box<WorkoutSessionModel> box, _) {
        final allSessions = box.values.toList();
        final filteredSessions = _filterSessions(allSessions);

        if (allSessions.isEmpty) {
          return EmptyState(
            icon: Icons.history,
            title: 'No Workout History',
            subtitle: 'Complete your first workout to see it here',
          );
        }

        if (filteredSessions.isEmpty) {
          return EmptyState(
            icon: Icons.search_off,
            title: 'No Results Found',
            subtitle: 'Try adjusting your filter criteria',
          );
        }

        // Sort sessions by date (newest first)
        filteredSessions.sort((a, b) => b.startTime.compareTo(a.startTime));

        return ListView.builder(
          padding: EdgeInsets.all(16),
          itemCount: filteredSessions.length,
          itemBuilder: (context, index) {
            final session = filteredSessions[index];
            return _buildSessionCard(session);
          },
        );
      },
    );
  }

  Widget _buildSessionCard(WorkoutSessionModel session) {
    final duration = _durationOf(session);
    final isCompleted = session.endTime != null;
    final isRun = session.additionalData['kind'] == 'run';

    return BaseCard(
      onTap: () => _viewSessionDetails(session),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: _getSessionTypeColor(session).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  _getSessionTypeIcon(session),
                  color: _getSessionTypeColor(session),
                  size: 24,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _getSessionTitle(session),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      _formatSessionDate(session.startTime),
                      style: TextStyle(
                        color: AppColorPalette.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? Colors.green.withValues(alpha: 0.1)
                          : Colors.orange.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      isCompleted ? 'Completed' : 'In Progress',
                      style: TextStyle(
                        color: isCompleted ? Colors.green : Colors.orange,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (isCompleted) ...[
                    SizedBox(height: 4),
                    Text(
                      _formatSessionDuration(session, duration),
                      style: TextStyle(
                        color: AppColorPalette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          SizedBox(height: 12),
          Row(
            children: [
              StatChip(
                label: isRun ? _runStatLabel(session) : 'Exercises',
                value: isRun
                    ? _runStatValue(session)
                    : '${session.completedExerciseIds.length}',
                icon: isRun ? Icons.directions_run : Icons.fitness_center,
              ),
              SizedBox(width: 8),
              StatChip(
                label: 'Type',
                value: _getSessionTypeLabel(session),
                icon: Icons.category,
                color: _getSessionTypeColor(session),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<WorkoutSessionModel> _filterSessions(
    List<WorkoutSessionModel> sessions,
  ) {
    final now = DateTime.now();

    return sessions.where((session) {
      if (!DevData.keepVisible(id: session.id, tags: session.tags)) {
        return false;
      }

      // Time period filter
      if (_selectedPeriod != 'all') {
        late DateTime cutoffDate;
        switch (_selectedPeriod) {
          case 'week':
            cutoffDate = now.subtract(Duration(days: 7));
            break;
          case 'month':
            cutoffDate = DateTime(now.year, now.month - 1, now.day);
            break;
          case '3months':
            cutoffDate = DateTime(now.year, now.month - 3, now.day);
            break;
          case 'year':
            cutoffDate = DateTime(now.year - 1, now.month, now.day);
            break;
        }
        if (session.startTime.isBefore(cutoffDate)) {
          return false;
        }
      }

      // Workout type filter
      if (_selectedType != 'all') {
        final sessionType = _getSessionType(session);
        if (sessionType != _selectedType) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  String _formatPeriodName(String period) {
    switch (period) {
      case 'all':
        return 'All Time';
      case 'week':
        return 'Last Week';
      case 'month':
        return 'Last Month';
      case '3months':
        return 'Last 3 Months';
      case 'year':
        return 'Last Year';
      default:
        return period;
    }
  }

  String _formatTypeName(String type) {
    switch (type) {
      case 'all':
        return 'All Types';
      case 'routine':
        return 'Routine';
      case 'custom':
        return 'Custom';
      case 'template':
        return 'Template';
      default:
        return type;
    }
  }

  String _getSessionTitle(WorkoutSessionModel session) {
    if (session.routineName.isNotEmpty == true) {
      return session.routineName;
    }
    return 'Custom Workout';
  }

  String _getSessionType(WorkoutSessionModel session) {
    if (session.routineName.isNotEmpty == true) {
      return 'routine';
    }
    return 'custom';
  }

  String _getSessionTypeLabel(WorkoutSessionModel session) {
    return _getSessionType(session) == 'routine' ? 'Routine' : 'Custom';
  }

  Color _getSessionTypeColor(WorkoutSessionModel session) {
    return _getSessionType(session) == 'routine' ? Colors.blue : Colors.purple;
  }

  IconData _getSessionTypeIcon(WorkoutSessionModel session) {
    if (session.additionalData['kind'] == 'run') return Icons.directions_run;
    return _getSessionType(session) == 'routine' ? Icons.list : Icons.build;
  }

  String _formatSessionDate(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inDays == 0) {
      return 'Today at ${_formatTime(dateTime)}';
    } else if (difference.inDays == 1) {
      return 'Yesterday at ${_formatTime(dateTime)}';
    } else if (difference.inDays < 7) {
      return '${difference.inDays} days ago';
    } else {
      return '${dateTime.day}/${dateTime.month}/${dateTime.year}';
    }
  }

  String _formatTime(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Duration _durationOf(WorkoutSessionModel session) {
    final raw = session.additionalData['elapsedSeconds'];
    if (session.additionalData['kind'] == 'run' && raw is num) {
      return Duration(seconds: raw.round());
    }
    return session.endTime?.difference(session.startTime) ?? Duration.zero;
  }

  String _formatSessionDuration(
    WorkoutSessionModel session,
    Duration duration,
  ) {
    if (session.additionalData['kind'] == 'run') {
      return RunSession.formatClock(duration);
    }
    return _formatDuration(duration);
  }

  String _runStatLabel(WorkoutSessionModel session) {
    final distance = session.additionalData['distanceMeters'];
    if (distance is num && distance > 0) return 'Distance';
    final steps = session.additionalData['steps'];
    if (steps is num && steps > 0) return 'Steps';
    return 'Record';
  }

  String _runStatValue(WorkoutSessionModel session) {
    final distance = session.additionalData['distanceMeters'];
    final source = session.additionalData['distanceSource'];
    if (distance is num && distance > 0) {
      final text = RunSession.formatMeters(distance.toDouble());
      if (source == 'steps') return '$text est.';
      final pace = session.additionalData['avgPaceSecPerKm'];
      if (pace is num && pace > 0) {
        return '$text · ${RunSession.formatPace(pace.toDouble())}';
      }
      return text;
    }
    final steps = session.additionalData['steps'];
    if (steps is num && steps > 0) return '$steps';
    return 'Time';
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m';
    } else {
      return '${minutes}m';
    }
  }

  void _viewSessionDetails(WorkoutSessionModel session) {
    if (session.additionalData['kind'] == 'run') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => RunDetailScreen(workout: session)),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => CustomBottomSheet(
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _getSessionTitle(session),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text(
              'Started: ${_formatSessionDate(session.startTime)}',
              style: TextStyle(
                color: AppColorPalette.textSecondary,
                fontSize: 14,
              ),
            ),
            if (session.endTime != null) ...[
              Text(
                'Duration: ${_formatSessionDuration(session, _durationOf(session))}',
                style: TextStyle(
                  color: AppColorPalette.textSecondary,
                  fontSize: 14,
                ),
              ),
            ],
            if (session.additionalData['kind'] == 'run') ...[
              if (session.additionalData['distanceMeters'] is num &&
                  (session.additionalData['distanceMeters'] as num) > 0)
                Text(
                  'Distance: ${RunSession.formatMeters((session.additionalData['distanceMeters'] as num).toDouble())}',
                  style: TextStyle(
                    color: AppColorPalette.textSecondary,
                    fontSize: 14,
                  ),
                ),
              if (session.additionalData['steps'] is num &&
                  (session.additionalData['steps'] as num) > 0)
                Text(
                  'Steps: ${session.additionalData['steps']}',
                  style: TextStyle(
                    color: AppColorPalette.textSecondary,
                    fontSize: 14,
                  ),
                ),
            ],
            SizedBox(height: 16),
            _buildDetailRow(
              'Exercises Completed',
              '${session.completedExerciseIds.length}',
            ),
            _buildDetailRow('Workout Type', _getSessionTypeLabel(session)),
            if (session.notes?.isNotEmpty == true) ...[
              SizedBox(height: 16),
              Text('Notes', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text(session.notes!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: AppColorPalette.textSecondary,
            ),
          ),
          Text(value, style: TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
