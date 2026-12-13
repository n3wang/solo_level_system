import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../services/friend_service.dart';
import '../common/app_snack.dart';

bool get canScanFriendQr => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Compact invite + add UI: my QR, copyable link, paste field, optional scan.
class FriendConnectPanel extends StatefulWidget {
  const FriendConnectPanel({
    super.key,
    this.service,
    this.onFriendAdded,
    this.compact = false,
  });

  final FriendService? service;
  final VoidCallback? onFriendAdded;

  /// Smaller QR for tight settings layouts.
  final bool compact;

  @override
  State<FriendConnectPanel> createState() => _FriendConnectPanelState();
}

class _FriendConnectPanelState extends State<FriendConnectPanel> {
  final _pasteController = TextEditingController();
  final _linkController = TextEditingController();
  FriendInvite? _invite;
  bool _loadingInvite = true;
  bool _adding = false;

  FriendService get _service => widget.service ?? FriendService.instance;

  @override
  void initState() {
    super.initState();
    _loadInvite();
  }

  @override
  void dispose() {
    _pasteController.dispose();
    _linkController.dispose();
    super.dispose();
  }

  Future<void> _loadInvite() async {
    setState(() => _loadingInvite = true);
    final invite = await _service.fetchInvite();
    if (!mounted) return;
    _linkController.text = invite?.link ?? '';
    setState(() {
      _invite = invite;
      _loadingInvite = false;
    });
  }

  Future<void> _copyLink() async {
    final link = _invite?.link;
    if (link == null || link.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    showAppSnack(context, text: 'Copied');
  }

  Future<void> _addFrom(String raw) async {
    final value = raw.trim();
    if (value.isEmpty) {
      showAppSnack(context, text: 'Paste a link');
      return;
    }
    if (_adding) return;
    setState(() => _adding = true);
    final result = await _service.join(value);
    if (!mounted) return;
    setState(() => _adding = false);
    if (!result.success) {
      showAppSnack(context, text: result.error ?? 'Could not add');
      return;
    }
    final name = result.data?['displayName']?.toString() ?? 'friend';
    showAppSnack(
      context,
      text: result.data?['alreadyFriends'] == true
          ? 'Already friends'
          : 'Added $name',
    );
    _pasteController.clear();
    widget.onFriendAdded?.call();
  }

  Future<void> _scan() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const FriendQrScanScreen()),
    );
    if (scanned == null || !mounted) return;
    _pasteController.text = scanned;
    await _addFrom(scanned);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invite = _invite;
    final qrSize = widget.compact ? 140.0 : 180.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingInvite && invite == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (invite == null)
          Text(
            'Invite unavailable',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          )
        else ...[
          Center(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: QrImageView(
                data: invite.link,
                size: qrSize,
                backgroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            readOnly: true,
            controller: _linkController,
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Link',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Copy',
                onPressed: _copyLink,
                icon: const Icon(Icons.copy),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _pasteController,
          decoration: InputDecoration(
            isDense: true,
            labelText: 'Friend link',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'Add',
              onPressed: _adding ? null : () => _addFrom(_pasteController.text),
              icon: _adding
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.person_add_alt_1),
            ),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: _adding ? null : _addFrom,
        ),
        if (canScanFriendQr) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _adding ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan'),
          ),
        ],
      ],
    );
  }
}

class FriendQrScanScreen extends StatefulWidget {
  const FriendQrScanScreen({super.key});

  @override
  State<FriendQrScanScreen> createState() => _FriendQrScanScreenState();
}

class _FriendQrScanScreenState extends State<FriendQrScanScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          final value = capture.barcodes
              .map((b) => b.rawValue)
              .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
          if (value == null) return;
          _handled = true;
          Navigator.of(context).pop(value);
        },
      ),
    );
  }
}
