import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';

/// Owns pure package digesting and imported package validation.
class LocalPackageMetadataRepository {
  const LocalPackageMetadataRepository();

  Map<String, dynamic> seal(ExtensionBundle bundle) {
    final payload = bundle.toJson();
    final digest = sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString();
    return Map.unmodifiable({...payload, 'packageSha256': digest});
  }

  ExtensionBundle parse(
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
    return ExtensionBundle.fromJson(payload, allowSensitiveDocTypes: true);
  }
}
