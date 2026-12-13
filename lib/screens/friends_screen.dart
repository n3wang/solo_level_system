import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:solo_level_system/screens/friend_detail_screen.dart';
import 'package:solo_level_system/services/auth_service.dart';
import 'package:solo_level_system/services/friend_service.dart';
import 'package:solo_level_system/services/journal_share_service.dart';
import 'package:solo_level_system/widgets/common/app_snack.dart';
import 'package:solo_level_system/widgets/friends/friend_connect_panel.dart';

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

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

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AccountSession.instance.loggedIn,
      builder: (context, loggedIn, _) {
        if (!loggedIn) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Sign in from Settings → Account to add friends',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _showAddDialog,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Add friend'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showInviteSheet,
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('My invite'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_friends.isEmpty)
                FriendConnectPanel(onFriendAdded: _load)
              else
                ..._friends.map(_buildFriendCard),
            ],
          ),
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

  Future<void> _showAddDialog() async {
    final controller = TextEditingController();
    final added = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        Future<void> submit(String value) async {
          final code = value.trim();
          if (code.isEmpty) {
            showAppSnack(dialogContext, text: 'Paste a link');
            return;
          }
          final result = await FriendService.instance.join(code);
          if (!dialogContext.mounted) return;
          if (!result.success) {
            showAppSnack(dialogContext, text: result.error!);
            return;
          }
          final friendName =
              result.data?['displayName']?.toString() ?? 'friend';
          showAppSnack(
            dialogContext,
            text: result.data?['alreadyFriends'] == true
                ? 'Already friends'
                : 'Added $friendName',
          );
          Navigator.of(dialogContext).pop(true);
        }

        return AlertDialog(
          title: const Text('Add friend'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Friend link',
                  border: OutlineInputBorder(),
                ),
                autofocus: true,
                onSubmitted: submit,
              ),
              if (canScanFriendQr) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final scanned = await Navigator.of(dialogContext)
                        .push<String>(
                      MaterialPageRoute(
                        builder: (_) => const FriendQrScanScreen(),
                      ),
                    );
                    if (scanned == null || !dialogContext.mounted) return;
                    controller.text = scanned;
                    await submit(scanned);
                  },
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan'),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => submit(controller.text),
              child: const Text('Add'),
            ),
          ],
        );
      },
    );
    if (added == true) _load();
  }

  Future<void> _showInviteSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _InviteSheet(),
    );
  }
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet();

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _linkController = TextEditingController();
  FriendInvite? _invite;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load(FriendService.instance.fetchInvite);
  }

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  Future<void> _load(Future<FriendInvite?> Function() fetch) async {
    setState(() => _loading = true);
    final invite = await fetch();
    if (!mounted) return;
    if (invite != null) _linkController.text = invite.link;
    setState(() {
      if (invite != null) _invite = invite;
      _loading = false;
    });
    if (invite == null) {
      showAppSnack(context, text: 'Could not reach the server — try again');
    }
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New code?'),
        content: const Text('Old link and QR stop working.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('New code'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _load(FriendService.instance.resetInvite);
  }

  @override
  Widget build(BuildContext context) {
    final invite = _invite;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading && invite == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: CircularProgressIndicator(),
              )
            else if (invite == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Text('Invite unavailable'),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  data: invite.link,
                  size: 200,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                readOnly: true,
                controller: _linkController,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Link',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Copy',
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: invite.link),
                      );
                      if (context.mounted) {
                        showAppSnack(context, text: 'Copied');
                      }
                    },
                    icon: const Icon(Icons.copy),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _loading ? null : _confirmReset,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('New code'),
                ),
              ),
            ],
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
