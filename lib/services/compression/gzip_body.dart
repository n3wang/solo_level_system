/// gzip for request bodies where the platform has it (not on the web, where
/// the browser can't set Content-Encoding on fetch bodies anyway).
library;

export 'gzip_body_stub.dart' if (dart.library.io) 'gzip_body_io.dart';
