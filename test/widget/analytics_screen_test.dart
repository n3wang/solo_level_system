import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_test/hive_test.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/enhanced_audio_model.dart';
import 'package:solo_level_system/models/motivation_points_transaction_model.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/project_model.dart';
import 'package:solo_level_system/models/reward_model.dart';
import 'package:solo_level_system/models/user_progress_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/models/workout_set_category_model.dart';
import 'package:solo_level_system/screens/analytics_screen.dart';
import 'package:solo_level_system/widgets/character/character_stat_panel.dart';

void main() {
  setUpAll(() async {
    await setUpTestHive();
    await Hive.openBox<PomodoroModel>('pomodoros');
    await Hive.openBox<WorkoutSessionModel>('workoutSessions');
    await Hive.openBox<CardModel>('motivationItems');
    await Hive.openBox<RewardModel>('rewards');
    await Hive.openBox<UserProgressModel>('userProgress');
    await Hive.openBox<MotivationPointsTransactionModel>(
      'motivationPointsTransactions',
    );
    await Hive.openBox<EnhancedAudioModel>('audioFiles');
    await Hive.openBox<ProjectModel>('projects');
    await Hive.openBox<WorkoutSetCategoryModel>('workoutSetCategories');
  });

  tearDownAll(() async {
    await tearDownTestHive();
  });

  testWidgets('Analytics tabs, library action, and stats views', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: AnalyticsScreen()));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(Tab, 'Progress'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Focus'), findsNothing);
    expect(find.widgetWithText(Tab, 'Workouts'), findsNothing);
    expect(find.widgetWithText(Tab, 'Collection'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Overview'), findsNothing);
    expect(find.widgetWithText(Tab, 'Cards'), findsNothing);
    expect(find.byType(CharacterStatPanel), findsNothing);
    // Library button lives beside "New Cards" in Collection only.
    expect(find.byTooltip('Card library'), findsOneWidget);

    await tester.tap(find.text('Social'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Card library'), findsNothing);

    // Stats start as a pile; tapping deals them out and back.
    expect(find.byType(CharacterStatPanel), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Show character stats')),
      findsOneWidget,
    );
    await tester.tap(find.text('STR'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp('^Hide character stats')),
      findsOneWidget,
    );

    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();

    expect(find.text('Focus Sessions Over Time'), findsOneWidget);
    expect(find.text('Workouts Over Time'), findsNothing);
    expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    expect(find.byIcon(Icons.fitness_center_outlined), findsOneWidget);

    await tester.tap(find.byIcon(Icons.fitness_center_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Workouts Over Time'), findsOneWidget);
    expect(find.text('Focus Sessions Over Time'), findsNothing);

    await tester.tap(find.byIcon(Icons.timer_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Focus Sessions Over Time'), findsOneWidget);
    expect(find.text('Workouts Over Time'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
