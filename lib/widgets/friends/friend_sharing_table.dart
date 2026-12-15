import 'package:flutter/material.dart';

import '../../services/friend_service.dart';
import '../common/app_snack.dart';
import 'friend_connect_panel.dart';

/// One column of the sharing table: a server sharing flag and how to show it.
class FriendShareColumn {
  const FriendShareColumn({
    required this.field,
    required this.label,
    required this.icon,
    required this.description,
  });

  /// Server field name (see [FriendService.sharingFields]).
  final String field;
  final String label;
  final IconData icon;
  final String description;

  /// Columns shown, in order. Add an entry here to show a new sharing flag.
  static const all = [
    FriendShareColumn(
      field: 'shareFocusSessions',
      label: 'Focus',
      icon: Icons.timer_outlined,
      description: 'Focus sessions: time and project name',
    ),
    FriendShareColumn(
      field: 'shareWorkoutSessions',
      label: 'Workouts',
      icon: Icons.fitness_center,
      description: 'Workout sessions: time and routine name',
    ),
    FriendShareColumn(
      field: 'shareProjectNames',
      label: 'Projects',
      icon: Icons.folder_outlined,
      description: 'Project names on focus sessions (off: sessions show without the name)',
    ),
    FriendShareColumn(
      field: 'shareJournal',
      label: 'Journal',
      icon: Icons.menu_book_outlined,
      description: 'Journal entries you post to friends',
    ),
  ];
}

/// Settings › Integrations: what I share with each friend, in one table.
/// Rows are friends, columns are [FriendShareColumn.all]; each header has an
/// "everyone" checkbox. Changes save immediately and roll back on failure.
class FriendSharingTable extends StatefulWidget {
  const FriendSharingTable({
    super.key,
    this.columns = FriendShareColumn.all,
    this.service,
  });

  final List<FriendShareColumn> columns;

  /// Defaults to [FriendService.instance]; injectable for tests.
  final FriendService? service;

  @override
  State<FriendSharingTable> createState() => _FriendSharingTableState();
}

class _FriendSharingTableState extends State<FriendSharingTable> {
  bool _loading = true;
  List<_FriendRow> _rows = [];

  /// Cells or columns with a save in flight ("friendId|field" or "*|field").
  final Set<String> _saving = {};

  FriendService get _service => widget.service ?? FriendService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final friends = await _service.fetchMine();
    if (!mounted) return;
    setState(() {
      _rows = friends.map(_FriendRow.fromJson).where((r) => r.userId.isNotEmpty).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _loading = false;
    });
  }

  Future<void> _toggleCell(_FriendRow row, FriendShareColumn column) async {
    final key = '${row.userId}|${column.field}';
    if (_saving.contains(key)) return;
    final next = !row.isShared(column.field);
    setState(() {
      _saving.add(key);
      row.sharing[column.field] = next;
    });
    final ok = await _service.updateSharingFields(
      row.userId,
      {column.field: next},
    );
    if (!mounted) return;
    setState(() {
      _saving.remove(key);
      if (!ok) row.sharing[column.field] = !next;
    });
    if (!ok) showAppSnack(context, text: 'Could not save. Check your connection.');
  }

  Future<void> _toggleColumn(FriendShareColumn column) async {
    final key = '*|${column.field}';
    if (_saving.contains(key) || _rows.isEmpty) return;
    final next = !_rows.every((r) => r.isShared(column.field));
    final previous = {for (final r in _rows) r.userId: r.isShared(column.field)};
    setState(() {
      _saving.add(key);
      for (final r in _rows) {
        r.sharing[column.field] = next;
      }
    });
    final ok = await _service.updateSharingForAll({column.field: next});
    if (!mounted) return;
    setState(() {
      _saving.remove(key);
      if (!ok) {
        for (final r in _rows) {
          r.sharing[column.field] = previous[r.userId] ?? false;
        }
      }
    });
    showAppSnack(
      context,
      text: ok
          ? '${column.label} ${next ? 'shared with' : 'hidden from'} all friends'
          : 'Could not save. Check your connection.',
    );
  }

  bool? _columnValue(FriendShareColumn column) {
    if (_rows.isEmpty) return false;
    final shared = _rows.where((r) => r.isShared(column.field)).length;
    if (shared == 0) return false;
    if (shared == _rows.length) return true;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: FriendConnectPanel(
          service: _service,
          compact: true,
          onFriendAdded: _load,
        ),
      );
    }

    const checkWidth = 64.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Choose what each friend can see. Changes save right away.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Table(
          columnWidths: {
            0: const FlexColumnWidth(),
            for (var i = 0; i < widget.columns.length; i++)
              i + 1: const FixedColumnWidth(checkWidth),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('All friends', style: theme.textTheme.labelLarge),
                ),
                for (final column in widget.columns)
                  Tooltip(
                    message: column.description,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(column.icon, size: 18),
                        Text(column.label, style: theme.textTheme.labelSmall),
                        Checkbox(
                          tristate: true,
                          value: _columnValue(column),
                          onChanged: _saving.contains('*|${column.field}')
                              ? null
                              : (_) => _toggleColumn(column),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            for (final row in _rows)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.name, overflow: TextOverflow.ellipsis),
                        if (row.handle != null)
                          Text(
                            '/u/${row.handle}',
                            style: theme.textTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  for (final column in widget.columns)
                    Center(
                      child: Checkbox(
                        value: row.isShared(column.field),
                        onChanged: _saving.contains('${row.userId}|${column.field}') ||
                                _saving.contains('*|${column.field}')
                            ? null
                            : (_) => _toggleCell(row, column),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _FriendRow {
  _FriendRow({
    required this.userId,
    required this.name,
    required this.handle,
    required this.sharing,
  });

  factory _FriendRow.fromJson(Map<String, dynamic> json) {
    final raw = json['mySharing'];
    final handle = json['handle']?.toString();
    return _FriendRow(
      userId: json['userId']?.toString() ?? '',
      name: (json['displayName']?.toString().trim().isNotEmpty ?? false)
          ? json['displayName'].toString()
          : (handle ?? 'Friend'),
      handle: handle == null || handle.isEmpty ? null : handle,
      // Server defaults are "shared"; an older server without mySharing in
      // the list shows everything as shared until the first change.
      sharing: {
        for (final field in FriendService.sharingFields)
          field: raw is Map ? raw[field] != false : true,
      },
    );
  }

  final String userId;
  final String name;
  final String? handle;
  final Map<String, bool> sharing;

  bool isShared(String field) => sharing[field] ?? true;
}
