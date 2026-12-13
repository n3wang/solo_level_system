import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

enum MediaPermission { microphone, camera }

extension on MediaPermission {
  String get label => this == MediaPermission.microphone ? 'Microphone' : 'Camera';
  String get purpose => this == MediaPermission.microphone
      ? 'record voice notes in your journal'
      : 'take photos for your journal';
}

/// Makes sure [kind] is allowed before using it, asking the OS when it can
/// and explaining (with a shortcut to Settings) when it can't.
///
/// Only Android goes through `permission_handler` up front: it declares the
/// CAMERA permission, so even the system camera intent needs a runtime grant,
/// and RECORD_AUDIO must be granted before `record` can start. iOS and
/// desktop prompt natively from the plugin itself (`record.hasPermission`,
/// `image_picker`); their denials are handled with [showMediaBlockedDialog].
Future<bool> ensureMediaPermission(
  BuildContext context,
  MediaPermission kind,
) async {
  if (kIsWeb || !Platform.isAndroid) return true;
  final permission = kind == MediaPermission.microphone
      ? Permission.microphone
      : Permission.camera;
  try {
    var status = await permission.status;
    if (status.isGranted || status.isLimited) return true;
    if (!status.isPermanentlyDenied && !status.isRestricted) {
      status = await permission.request();
      if (status.isGranted || status.isLimited) return true;
    }
    if (context.mounted) {
      await showMediaBlockedDialog(
        context,
        kind,
        canOpenSettings: status.isPermanentlyDenied || status.isRestricted,
      );
    }
    return false;
  } catch (e) {
    debugPrint('Permission check for ${kind.label} failed: $e');
    // Don't block on a checker failure — the plugin will surface a real
    // denial itself.
    return true;
  }
}

/// Explains why [kind] can't be used. With [canOpenSettings] (blocked for
/// good / restricted) it offers to open the app's system settings.
Future<void> showMediaBlockedDialog(
  BuildContext context,
  MediaPermission kind, {
  bool canOpenSettings = true,
}) async {
  final desktop = !kIsWeb && !(Platform.isAndroid || Platform.isIOS);
  final body = desktop
      ? '${kind.label} access is off for this app. Turn it on in your '
          'system privacy settings to ${kind.purpose}.'
      : canOpenSettings
          ? '${kind.label} access is turned off. Enable it in Settings to '
              '${kind.purpose}.'
          : '${kind.label} access is needed to ${kind.purpose}.';

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(
        kind == MediaPermission.microphone
            ? Icons.mic_off_outlined
            : Icons.no_photography_outlined,
      ),
      title: Text('${kind.label} unavailable'),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Not now'),
        ),
        if (canOpenSettings && !desktop)
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
      ],
    ),
  );
}

/// Simple visible error for failures inside modals (a SnackBar would sit
/// behind the modal barrier).
Future<void> showMediaErrorDialog(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
