import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/screens/friends_screen.dart';
import 'package:solo_level_system/utils/dev_data.dart';
import 'package:solo_level_system/widgets/character/character_stat_panel.dart';
import 'package:solo_level_system/widgets/character/weekly_activity_overview.dart';

/// Analytics "Social" tab: character stats and the friends hub.
class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key});

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen> {
  bool _showCharacterStats = false;
  late final Future<void> _statsBoxesFuture;

  @override
  void initState() {
    super.initState();
    _statsBoxesFuture = Future.wait([
      _ensureBoxIsOpen<CardModel>('motivationItems'),
      _ensureBoxIsOpen<PomodoroModel>('pomodoros'),
      _ensureBoxIsOpen<WorkoutSessionModel>('workoutSessions'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: AppUiSizes.sm),
            child: TextButton.icon(
              onPressed: () {
                setState(() => _showCharacterStats = !_showCharacterStats);
              },
              icon: Icon(
                _showCharacterStats ? Icons.expand_less : Icons.expand_more,
              ),
              label: Text(_showCharacterStats ? 'Hide stats' : 'Show stats'),
            ),
          ),
        ),
        if (_showCharacterStats) Flexible(child: _buildCharacterStats()),
        const Expanded(child: FriendsScreen()),
      ],
    );
  }

  Widget _buildCharacterStats() {
    return FutureBuilder(
      future: _statsBoxesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Error loading stats: ${snapshot.error}'));
        }

        return ValueListenableBuilder(
          valueListenable: Hive.box<CardModel>('motivationItems').listenable(),
          builder: (context, motivationBox, _) {
            return ValueListenableBuilder(
              valueListenable: Hive.box<PomodoroModel>(
                'pomodoros',
              ).listenable(),
              builder: (context, pomodoroBox, _) {
                return ValueListenableBuilder(
                  valueListenable: Hive.box<WorkoutSessionModel>(
                    'workoutSessions',
                  ).listenable(),
                  builder: (context, workoutBox, _) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        AppUiSizes.lg,
                        0,
                        AppUiSizes.lg,
                        AppUiSizes.lg,
                      ),
                      child: Column(
                        children: [
                          CharacterStatPanel(
                            cards: motivationBox.values.toList(),
                          ),
                          const SizedBox(height: AppUiSizes.xxl),
                          WeeklyActivityOverview(
                            pomodoros: DevData.visibleOnly(
                              pomodoroBox.values,
                              idOf: (_) => null,
                              projectIdOf: (p) => p.project_id,
                            ),
                            workouts: DevData.visibleOnly(
                              workoutBox.values,
                              idOf: (s) => s.id,
                              tagsOf: (s) => s.tags,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _ensureBoxIsOpen<T>(String boxName) async {
    if (!Hive.isBoxOpen(boxName)) {
      await Hive.openBox<T>(boxName);
    }
  }
}
