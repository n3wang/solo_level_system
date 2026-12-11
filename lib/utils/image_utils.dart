import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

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

Future<String?> capturePhoto(BuildContext context) async {
  final picker = ImagePicker();
  final pickedFile = await picker.pickImage(source: ImageSource.camera);
  if (pickedFile == null) return null;

  final dir = await getApplicationDocumentsDirectory();
  final newPath =
      '${dir.path}/photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
  final newFile = await File(pickedFile.path).copy(newPath);
  // Camera shots go to the app copy and the phone gallery.
  await saveImageToGallery(newFile.path);
  return newFile.path;
}
