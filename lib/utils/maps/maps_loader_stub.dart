import 'package:flutter/foundation.dart';

/// Whether a Google map can be shown at all on this platform.
bool get googleMapsSupported =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Native SDKs are configured at build time; nothing to load.
Future<bool> ensureGoogleMapsLoaded() async => googleMapsSupported;
