part of '../local_extension_store.dart';

Map<String, dynamic> _decodeConstraintRecord(Object? raw) {
  try {
    final decoded = jsonDecode(raw! as String);
    if (decoded is! Map) throw const FormatException();
    return Map<String, dynamic>.from(decoded);
  } catch (_) {
    throw const ExtensionStoreException(
      'INVALID_STORED_RECORD',
      'A stored record cannot be evaluated against the declared constraints.',
    );
  }
}
