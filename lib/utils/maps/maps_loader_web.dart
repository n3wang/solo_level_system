import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Browser key, passed with `--dart-define-from-file=secrets/maps.json` so it
/// never lands in git or in web/index.html.
const String _key = String.fromEnvironment('MAPS_API_KEY');

Future<bool>? _loading;

bool get googleMapsSupported => _key.isNotEmpty;

/// Injects the Maps JavaScript API script once. Completes false when no key
/// was given or the script fails, and callers fall back to the drawn route.
Future<bool> ensureGoogleMapsLoaded() => _loading ??= _load();

bool _hasMaps() {
  final google = globalContext['google'];
  return google != null && (google as JSObject).has('maps');
}

Future<bool> _load() async {
  if (_key.isEmpty) return false;
  if (_hasMaps()) return true;
  final done = Completer<bool>();
  final script = web.HTMLScriptElement()
    ..src =
        'https://maps.googleapis.com/maps/api/js'
        '?key=${Uri.encodeQueryComponent(_key)}'
    ..async = true;
  script.addEventListener(
    'load',
    ((web.Event _) {
      if (!done.isCompleted) done.complete(_hasMaps());
    }).toJS,
  );
  script.addEventListener(
    'error',
    ((web.Event _) {
      debugPrint('Google Maps JS failed to load');
      if (!done.isCompleted) done.complete(false);
    }).toJS,
  );
  web.document.head!.appendChild(script);
  return done.future.timeout(
    const Duration(seconds: 15),
    onTimeout: () => false,
  );
}
