/// Loads the Google Maps JavaScript API on web from the `MAPS_API_KEY`
/// dart-define. On phones the native SDK needs nothing and this reports
/// ready; on desktop there is no map.
export 'maps_loader_stub.dart'
    if (dart.library.js_interop) 'maps_loader_web.dart';
