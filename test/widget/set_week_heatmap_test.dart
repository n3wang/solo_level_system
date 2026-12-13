import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/utils/set_week_activity.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_mini.dart';
import 'package:solo_level_system/widgets/workout/set_week_heatmap.dart';

void main() {
  testWidgets('renders week squares and a journal photo mini card', (
    tester,
  ) async {
    final weeks = [
      for (var i = 0; i < 12; i++)
        SetWeekActivity(
          weekStart: DateTime(2026, 9, 14).add(Duration(days: 7 * i)),
          minutes: i == 2 || i == 11 ? 40 : 0,
          sessionCount: i == 2 || i == 11 ? 1 : 0,
          photo: i == 2 || i == 11
              ? JournalEntryModel(
                  id: 'photo-$i',
                  type: 'image',
                  createdAt: DateTime(2026, 9, 14).add(Duration(days: 7 * i)),
                  source: 'workout',
                  mediaPath: '/tmp/photo-$i.jpg',
                )
              : null,
          photoAbove: i == 2,
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: SetWeekHeatmap(weeks: weeks, color: Colors.red),
          ),
        ),
      ),
    );

    expect(find.text('Weekly activity'), findsOneWidget);
    expect(find.byType(CollectibleCardMini), findsNWidgets(2));
  });
}
