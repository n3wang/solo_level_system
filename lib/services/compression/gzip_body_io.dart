import 'dart:io';

List<int>? gzipBody(List<int> bytes) => gzip.encode(bytes);
