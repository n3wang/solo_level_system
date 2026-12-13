import 'dart:convert';

/// Stable content hashes for change detection.
///
/// Values are first turned into canonical JSON (map keys sorted at every
/// level) so the same data always hashes the same, whatever order Hive or the
/// codec produced. The hash is two 32-bit FNV-1a passes (forward and
/// backward) plus the length. Collisions only cost a missed change, so this
/// doesn't need to be cryptographic, and it uses only arithmetic that is
/// exact on the web (no 64-bit ints).
class SyncHash {
  SyncHash._();

  static String of(Object? value) {
    final bytes = utf8.encode(canonicalJson(value));
    var forward = 0x811c9dc5;
    var backward = 0x050c5d1f;
    for (var i = 0; i < bytes.length; i++) {
      forward = _mul32(forward ^ bytes[i], 0x01000193);
      backward = _mul32(backward ^ bytes[bytes.length - 1 - i], 0x01000193);
    }
    return '${_hex(forward)}${_hex(backward)}${bytes.length.toRadixString(36)}';
  }

  static String canonicalJson(Object? value) => jsonEncode(_canonical(value));

  static Object? _canonical(Object? value) {
    if (value is Map) {
      final entries = value.entries
          .map((e) => MapEntry(e.key.toString(), e.value))
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return {for (final e in entries) e.key: _canonical(e.value)};
    }
    if (value is Iterable) return value.map(_canonical).toList();
    if (value is DateTime) return value.toUtc().toIso8601String();
    return value;
  }

  /// (a * b) mod 2^32 without exceeding 2^53 (exact on the web).
  static int _mul32(int a, int b) {
    final lo = (a & 0xffff) * b;
    final hi = (((a >>> 16) & 0xffff) * b) & 0xffff;
    return (lo + hi * 0x10000) & 0xffffffff;
  }

  static String _hex(int v) => (v & 0xffffffff).toRadixString(16).padLeft(8, '0');
}
