part of '../local_extension_store.dart';

extension _LocalStorePackageMetadataOperations on LocalExtensionStore {
  Future<Map<String, dynamic>> exportLocalPackage(String moduleId) async {
    final payload = (await exportBundle(moduleId)).toJson();
    final digest = sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString();
    return Map.unmodifiable({...payload, 'packageSha256': digest});
  }

  /// Validates an imported local package before preview or persistence.
  /// Current packages require a checksum. The explicit compatibility option
  /// accepts only a legacy manifest-v0 package without one; the UI must obtain
  /// informed confirmation before passing this option.
  ExtensionBundle parseLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) {
    final payload = Map<String, dynamic>.from(source)..remove('packageSha256');
    if (source.containsKey('packageSha256')) {
      final supplied = source['packageSha256'];
      final actual = sha256
          .convert(utf8.encode(canonicalJson(payload)))
          .toString();
      if (supplied is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(supplied) ||
          supplied != actual) {
        throw const ExtensionStoreException(
          'PACKAGE_DIGEST_MISMATCH',
          'The package checksum does not match its content.',
        );
      }
    } else {
      final manifest = payload['manifest'];
      if (!allowLegacyWithoutChecksum ||
          manifest is! Map ||
          manifest['manifestVersion'] != 0) {
        throw const ExtensionStoreException(
          'PACKAGE_CHECKSUM_REQUIRED',
          'This package has no checksum. Use the explicit legacy compatibility flow only for a trusted source.',
        );
      }
    }
    return ExtensionBundle.fromJson(payload);
  }
}
