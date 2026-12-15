import 'dart:async';

import 'package:flutter/material.dart';
import 'package:solo_level_system/screens/friend_detail_screen.dart';
import 'package:solo_level_system/services/app_nav.dart';
import 'package:solo_level_system/services/auth_service.dart';
import 'package:solo_level_system/services/friend_service.dart';
import 'package:solo_level_system/services/journal_share_service.dart';
import 'package:solo_level_system/widgets/friends/friend_connect_panel.dart';

/// Friends hub: invite QR / link, add friend, and the friends list.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({
    super.key,
    this.showAppBar = false,
  });

  /// When true, wraps content in a [Scaffold] (opened from journal / push).
  final bool showAppBar;

  static Future<T?> open<T>(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push<T>(
      MaterialPageRoute(
        builder: (_) => const FriendsScreen(showAppBar: true),
      ),
    );
  }

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  List<Map<String, dynamic>> _friends = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    AccountSession.instance.loggedIn.addListener(_onLoginChanged);
  }

  @override
  void dispose() {
    AccountSession.instance.loggedIn.removeListener(_onLoginChanged);
    super.dispose();
  }

  void _onLoginChanged() {
    if (!mounted) return;
    if (AccountSession.instance.loggedIn.value) {
      _load();
    } else {
      setState(() {
        _friends = [];
        _loading = false;
      });
    }
  }

  Future<void> _load() async {
    if (!AccountSession.instance.loggedIn.value) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    unawaited(JournalShareService.instance.flush());
    final friends = await FriendService.instance.fetchMine();
    if (!mounted) return;
    setState(() {
      _friends = friends;
      _loading = false;
    });
  }

  void _goSignIn() => AppNav.openSettingsAccount();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AccountSession.instance.loggedIn,
      builder: (context, loggedIn, _) {
        final body = !loggedIn
            ? _SignedOutFriends(onSignIn: _goSignIn)
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    FriendConnectPanel(
                      compact: true,
                      onFriendAdded: _load,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Friends',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(top: 24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_friends.isEmpty)
                      Text(
                        'None yet',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.6),
                            ),
                      )
                    else
                      ..._friends.map(_buildFriendCard),
                  ],
                ),
              );

        if (!widget.showAppBar) return body;

        return Scaffold(
          appBar: AppBar(title: const Text('Friends')),
          body: body,
        );
      },
    );
  }

  Widget _buildFriendCard(Map<String, dynamic> friend) {
    final name = friend['displayName']?.toString() ?? 'Friend';
    final handle = friend['handle']?.toString();
    final last = friend['lastActivity'];
    final subtitle = last is Map
        ? 'Last: ${describeActivity(last)}${_relativeDate(last['date']?.toString())}'
        : 'No shared activity yet';

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Text(name.isEmpty ? '?' : name[0].toUpperCase()),
        ),
        title: Text(handle == null ? name : '$name  ·  @$handle'),
        subtitle: Text(subtitle),
        trailing: Text('${friend['totalMinutes'] ?? 0} min'),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => FriendDetailScreen(
                friendUserId: friend['userId'].toString(),
                initialName: name,
              ),
            ),
          );
          if (mounted) _load();
        },
      ),
    );
  }
}

class _SignedOutFriends extends StatelessWidget {
  const _SignedOutFriends({required this.onSignIn});

  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Sign in to use friends', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onSignIn,
              child: const Text('Integrations'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Focus · Alpha · 25 min" / "Workout · Push · 40 min".
String describeActivity(Map activity) {
  final isWorkout = activity['type'] == 'workout';
  final label = activity['projectName']?.toString();
  final minutes = activity['minutes'];
  return '${isWorkout ? 'Workout' : 'Focus'}'
      '${label != null ? ' · $label' : ''}'
      '${minutes != null ? ' · $minutes min' : ''}';
}

String _relativeDate(String? iso) {
  final date = iso == null ? null : DateTime.tryParse(iso);
  if (date == null) return '';
  final diff = DateTime.now().difference(date.toLocal());
  if (diff.inMinutes < 60) return ' · just now';
  if (diff.inHours < 24) return ' · ${diff.inHours}h ago';
  if (diff.inDays < 30) return ' · ${diff.inDays}d ago';
  return ' · ${(diff.inDays / 30).floor()}mo ago';
}
