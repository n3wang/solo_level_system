import 'package:hive/hive.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/utils/dev_data.dart';

List<PomodoroModel> todayCompletedPomodoros() {
  final box = Hive.box<PomodoroModel>('pomodoros');
  final today = DateTime.now();
  final completed = box.values.where((session) {
    if (!DevData.keepVisible(projectId: session.project_id)) return false;
    final start = session.startTime.toLocal();
    return start.year == today.year &&
        start.month == today.month &&
        start.day == today.day;
  }).toList()
    ..sort((a, b) => a.startTime.compareTo(b.startTime));
  return completed;
}

/// Sources for today's session squares (`local` / `focusmate`), oldest first.
Future<List<String>> getTodaySessionSources() async {
  return todayCompletedPomodoros()
      .map((s) => s.source ?? PomodoroModel.sourceLocal)
      .toList();
}

Future<int> getTodayCompletedSessions() async {
  final sources = await getTodaySessionSources();
  return sources.length;
}
