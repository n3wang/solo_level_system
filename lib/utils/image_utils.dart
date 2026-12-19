import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:solo_level_system/utils/media_permissions.dart';

/// Album name used when mirroring captured photos into the phone gallery.
const String kGalleryAlbumName = 'Solo Level';

/// Best-effort copy of a captured photo into the phone gallery (Android/iOS).
///
/// Never throws: a denied permission or unsupported platform simply means the
/// photo stays app-private, which is the previous behavior.
Future<bool> saveImageToGallery(String path) async {
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return false;
  try {
    var allowed = await Gal.hasPermission(toAlbum: true);
    if (!allowed) allowed = await Gal.requestPermission(toAlbum: true);
    if (!allowed) return false;
    await Gal.putImage(path, album: kGalleryAlbumName);
    return true;
  } catch (e) {
    debugPrint('Save to gallery failed: $e');
    return false;
  }
}

bool _capturing = false;

/// Phones open the camera; desktop/web have no camera source in
/// image_picker, so they pick an image file instead.
bool get _hasCameraSource => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Takes (or, on desktop, picks) a photo and copies it into app storage.
/// Returns the stored path, or null when cancelled / not possible — every
/// failure is explained to the user, nothing throws.
Future<String?> capturePhoto(BuildContext context) async {
  if (_capturing) return null; // A second tap while the camera is opening.
  _capturing = true;
  try {
    if (_hasCameraSource &&
        !await ensureMediaPermission(context, MediaPermission.camera)) {
      return null;
    }

    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: _hasCameraSource ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 85,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      if (!context.mounted) return null;
      await _explainPickerError(context, e);
      return null;
    }
    if (picked == null) return null; // User cancelled.

    final stored = await _storePickedPhoto(picked);
    if (stored == null) {
      if (context.mounted) {
        await showMediaErrorDialog(
          context,
          title: 'Photo not saved',
          message:
              'The photo couldn\'t be saved to the journal. Please try again.',
        );
      }
      return null;
    }
    // Mirror camera shots into the phone gallery without delaying the entry.
    if (_hasCameraSource) unawaited(saveImageToGallery(stored));
    return stored;
  } catch (e) {
    debugPrint('capturePhoto failed: $e');
    if (context.mounted) {
      await showMediaErrorDialog(
        context,
        title: 'Camera problem',
        message: 'Something went wrong taking the photo. Please try again.',
      );
    }
    return null;
  } finally {
    _capturing = false;
  }
}

/// Android may kill the app while the camera is open (low memory); the shot
/// is then delivered on the next launch. Returns its stored path, if any.
Future<String?> recoverLostPhoto() async {
  if (kIsWeb || !Platform.isAndroid) return null;
  try {
    final response = await ImagePicker().retrieveLostData();
    if (response.isEmpty) return null;
    final file = response.file ?? response.files?.firstOrNull;
    if (file == null) return null;
    return _storePickedPhoto(file);
  } catch (e) {
    debugPrint('recoverLostPhoto failed: $e');
    return null;
  }
}

Future<String?> _storePickedPhoto(XFile picked) async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    await dir.create(recursive: true);
    final ext = picked.path.contains('.')
        ? picked.path.split('.').last.toLowerCase()
        : 'jpg';
    final newPath =
        '${dir.path}/photo_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await picked.saveTo(newPath);
    final file = File(newPath);
    if (!await file.exists() || await file.length() == 0) return null;
    return newPath;
  } catch (e) {
    debugPrint('Storing photo failed: $e');
    return null;
  }
}

Future<void> _explainPickerError(BuildContext context, PlatformException e) {
  debugPrint('Image picker error: ${e.code} ${e.message}');
  switch (e.code) {
    case 'camera_access_denied':
    case 'photo_access_denied':
      return showMediaBlockedDialog(context, MediaPermission.camera);
    case 'no_available_camera':
      return showMediaErrorDialog(
        context,
        title: 'No camera found',
        message: 'This device has no camera available right now.',
      );
    case 'already_active':
      return Future.value();
    default:
      return showMediaErrorDialog(
        context,
        title: 'Camera problem',
        message: 'The camera couldn\'t be opened. Please try again.',
      );
  }
}
