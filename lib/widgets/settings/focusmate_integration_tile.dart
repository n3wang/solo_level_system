import 'package:flutter/material.dart';
import 'package:solo_level_system/services/focusmate_service.dart';
import 'package:solo_level_system/widgets/common/app_snack.dart';

/// Settings → Integrations → Apps: connect Focusmate via personal API key.
class FocusmateIntegrationTile extends StatefulWidget {
  const FocusmateIntegrationTile({super.key});

  @override
  State<FocusmateIntegrationTile> createState() =>
      _FocusmateIntegrationTileState();
}

class _FocusmateIntegrationTileState extends State<FocusmateIntegrationTile> {
  final _keyController = TextEditingController();
  bool _busy = false;
  bool _showKey = false;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    final result = await FocusmateService.instance.connect(_keyController.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      // Keep the pasted key so the user can fix a typo without re-copying.
      showAppSnack(context, text: result.error ?? 'Connect failed');
      return;
    }
    _keyController.clear();
    showAppSnack(
      context,
      text: result.imported > 0
          ? 'Focusmate connected · imported ${result.imported}'
          : 'Focusmate connected',
    );
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    final result = await FocusmateService.instance.syncNow();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      showAppSnack(context, text: result.error ?? 'Sync failed');
      return;
    }
    showAppSnack(
      context,
      text: result.imported > 0
          ? 'Imported ${result.imported} Focusmate session'
              '${result.imported == 1 ? '' : 's'}'
          : 'Already up to date',
    );
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect Focusmate?'),
        content: const Text(
          'Imported sessions stay in your journal and timer history. '
          'The API link is removed from this Solo account on every device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    await FocusmateService.instance.disconnect();
    if (!mounted) return;
    setState(() => _busy = false);
    showAppSnack(context, text: 'Focusmate disconnected');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fm = FocusmateService.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([
        fm.connected,
        fm.displayName,
        fm.lastSyncAt,
        fm.syncing,
      ]),
      builder: (context, _) {
        final connected = fm.connected.value;
        final syncing = fm.syncing.value || _busy;
        final name = fm.displayName.value;
        final last = fm.lastSyncAt.value;

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 8),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: const Color(0xFF1E88E5).withValues(
                        alpha: 0.15,
                      ),
                      child: const Icon(
                        Icons.people_outline,
                        color: Color(0xFF1E88E5),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Focusmate',
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            connected
                                ? (name ?? 'Connected')
                                : 'Import completed sessions as focus pomodoros',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (syncing)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                if (connected) ...[
                  const SizedBox(height: 12),
                  Text(
                    last == null
                        ? 'Not synced yet'
                        : 'Last sync · ${_formatWhen(last)}',
                    style: theme.textTheme.labelSmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: syncing ? null : _sync,
                          icon: const Icon(Icons.sync),
                          label: const Text('Sync now'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: syncing ? null : _disconnect,
                        child: const Text('Disconnect'),
                      ),
                    ],
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  Text(
                    'Create an API key in Focusmate → Settings, then paste it here. '
                    'We import the last 30 days (blue squares on the timer), '
                    'then sync quietly every 10 minutes. The link follows your '
                    'Solo account, so other signed-in devices pick it up.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _keyController,
                    obscureText: !_showKey,
                    enabled: !syncing,
                    decoration: InputDecoration(
                      labelText: 'API key',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _showKey ? 'Hide' : 'Show',
                        onPressed: () =>
                            setState(() => _showKey = !_showKey),
                        icon: Icon(
                          _showKey
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                    onSubmitted: (_) => _connect(),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: syncing ? null : _connect,
                    icon: const Icon(Icons.link),
                    label: const Text('Connect'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatWhen(DateTime at) {
    final local = at.toLocal();
    final now = DateTime.now();
    final sameDay = local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    final hm =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    if (sameDay) return 'today $hm';
    return '${local.month}/${local.day} $hm';
  }
}
