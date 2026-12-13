import 'package:flutter/material.dart';
import 'package:solo_level_system/screens/friends_screen.dart' show describeActivity;
import 'package:solo_level_system/services/friend_service.dart';
import 'package:solo_level_system/widgets/common/app_snack.dart';
import 'package:solo_level_system/widgets/common/on_off_toggle.dart';
import 'package:solo_level_system/widgets/journal/journal_modal.dart'
    show JournalAudioTile, JournalImageTile;

class FriendDetailScreen extends StatefulWidget {
  const FriendDetailScreen({
    super.key,
    required this.friendUserId,
    required this.initialName,
  });

  final String friendUserId;
  final String initialName;

  @override
  State<FriendDetailScreen> createState() => _FriendDetailScreenState();
}

class _FriendDetailScreenState extends State<FriendDetailScreen> {
  Map<String, dynamic>? _detail;
  bool _loading = true;
  bool _savingSharing = false;

  bool _shareFocusSessions = true;
  bool _shareWorkoutSessions = true;
  bool _shareJournal = true;
  bool _shareProjectNames = true;
  List<Map<String, dynamic>> _journal = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      FriendService.instance.fetchDetail(widget.friendUserId),
      FriendService.instance.fetchJournal(widget.friendUserId),
    ]);
    final detail = results[0] as Map<String, dynamic>?;
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _journal = results[1] as List<Map<String, dynamic>>;
      _loading = false;
      final mySharing = detail?['mySharing'];
      if (mySharing is Map) {
        _shareFocusSessions = mySharing['shareFocusSessions'] != false;
        _shareWorkoutSessions = mySharing['shareWorkoutSessions'] != false;
        _shareJournal = mySharing['shareJournal'] != false;
        _shareProjectNames = mySharing['shareProjectNames'] != false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final name = _detail?['displayName']?.toString() ?? widget.initialName;
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _detail == null
              ? const Center(child: Text('Could not load this friend'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildSummaryCard(),
                      const SizedBox(height: 20),
                      _buildJournalSection(),
                      const SizedBox(height: 20),
                      _buildRecentSection(),
                      const SizedBox(height: 20),
                      _buildSharingSection(),
                      const SizedBox(height: 20),
                      OutlinedButton(
                        onPressed: _confirmRemove,
                        child: const Text('Remove friend'),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildSummaryCard() {
    final theme = Theme.of(context);
    final handle = _detail?['handle']?.toString();
    final since = DateTime.tryParse(_detail?['since']?.toString() ?? '');
    Widget stat(String label, Object? value) => Expanded(
          child: Column(
            children: [
              Text('${value ?? 0}', style: theme.textTheme.titleLarge),
              Text(label, style: theme.textTheme.bodySmall),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (handle != null || since != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  [
                    if (handle != null) '@$handle',
                    if (since != null)
                      'Friends since ${since.toLocal().toString().split(' ').first}',
                  ].join('  ·  '),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            Row(
              children: [
                stat('minutes', _detail?['totalMinutes']),
                stat('focus', _detail?['focusSessions']),
                stat('workouts', _detail?['workoutSessions']),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJournalSection() {
    final theirSharing = _detail?['theirSharing'];
    final sharesJournal = theirSharing is Map && theirSharing['shareJournal'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Journal', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_journal.isEmpty)
          Text(
            sharesJournal
                ? 'Nothing posted to friends yet.'
                : 'They aren\'t sharing their journal with you.',
          )
        else
          ..._journal.map(
            (post) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _FriendJournalPost(
                friendUserId: widget.friendUserId,
                post: post,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRecentSection() {
    final recent = (_detail?['recent'] as List?) ?? [];
    final theirSharing = _detail?['theirSharing'];
    final sharesFocus = theirSharing is Map && theirSharing['shareFocusSessions'] == true;
    final sharesWorkouts = theirSharing is Map && theirSharing['shareWorkoutSessions'] == true;
    final hidden = [
      if (!sharesFocus) 'focus sessions',
      if (!sharesWorkouts) 'workouts',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Recent activity', style: Theme.of(context).textTheme.titleMedium),
        if (hidden.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'They aren\'t sharing ${hidden.join(' or ')} with you.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        if (recent.isEmpty)
          const Text('Nothing shared yet.')
        else
          ...recent.whereType<Map>().map((item) {
            final date = DateTime.tryParse(item['date']?.toString() ?? '');
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item['type'] == 'workout' ? Icons.fitness_center : Icons.timer_outlined,
              ),
              title: Text(describeActivity(item)),
              subtitle: date == null
                  ? null
                  : Text(date.toLocal().toString().substring(0, 16)),
            );
          }),
      ],
    );
  }

  Widget _buildSharingSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What I share with them', style: Theme.of(context).textTheme.titleMedium),
        OnOffToggleListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Share focus sessions'),
          value: _shareFocusSessions,
          onChanged: (value) => setState(() => _shareFocusSessions = value),
        ),
        OnOffToggleListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Share project names'),
          subtitle: const Text('Off: focus sessions show without the project'),
          value: _shareProjectNames,
          onChanged: _shareFocusSessions
              ? (value) => setState(() => _shareProjectNames = value)
              : null,
        ),
        OnOffToggleListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Share workout sessions'),
          value: _shareWorkoutSessions,
          onChanged: (value) => setState(() => _shareWorkoutSessions = value),
        ),
        OnOffToggleListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Share journal'),
          subtitle: const Text('Entries you post with the journal set to Friends'),
          value: _shareJournal,
          onChanged: (value) => setState(() => _shareJournal = value),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _savingSharing ? null : _saveSharing,
          child: const Text('Save sharing settings'),
        ),
      ],
    );
  }

  Future<void> _saveSharing() async {
    setState(() => _savingSharing = true);
    final ok = await FriendService.instance.updateSharing(
      widget.friendUserId,
      shareFocusSessions: _shareFocusSessions,
      shareWorkoutSessions: _shareWorkoutSessions,
      shareJournal: _shareJournal,
      shareProjectNames: _shareProjectNames,
    );
    if (!mounted) return;
    setState(() => _savingSharing = false);
    showAppSnack(context, text: ok ? 'Sharing settings saved' : 'Could not save — try again');
    if (ok) _load();
  }

  Future<void> _confirmRemove() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove friend?'),
        content: const Text(
          'You\'ll both stop seeing each other\'s activity. You can re-add them with their invite code.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await FriendService.instance.remove(widget.friendUserId);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      showAppSnack(context, text: 'Could not remove — try again');
    }
  }
}

class _FriendJournalPost extends StatefulWidget {
  const _FriendJournalPost({required this.friendUserId, required this.post});

  final String friendUserId;
  final Map<String, dynamic> post;

  @override
  State<_FriendJournalPost> createState() => _FriendJournalPostState();
}

class _FriendJournalPostState extends State<_FriendJournalPost> {
  Future<String?>? _media;

  String get _type => widget.post['type']?.toString() ?? 'text';

  @override
  void initState() {
    super.initState();
    if (_type != 'text') {
      _media = FriendService.instance.mediaFile(
        widget.friendUserId,
        widget.post['id'].toString(),
        contentType: widget.post['mediaContentType']?.toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = DateTime.tryParse(widget.post['createdAt']?.toString() ?? '');
    final text = widget.post['text']?.toString();

    Widget body;
    if (_type == 'text') {
      body = Text(text ?? '', style: theme.textTheme.bodyMedium);
    } else {
      body = FutureBuilder<String?>(
        future: _media,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 48,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          final path = snap.data;
          if (path == null) {
            return Text(
              _type == 'image'
                  ? 'Photo unavailable offline'
                  : 'Clip unavailable offline',
              style: theme.textTheme.bodySmall,
            );
          }
          return _type == 'audio'
              ? JournalAudioTile(
                  path: path,
                  durationMs: widget.post['durationMs'] as int?,
                )
              : JournalImageTile(path: path);
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (date != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              date.toLocal().toString().substring(0, 16),
              style: theme.textTheme.bodySmall,
            ),
          ),
        body,
      ],
    );
  }
}
