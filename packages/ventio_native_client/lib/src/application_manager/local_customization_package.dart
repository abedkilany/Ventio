import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:ventio_core/ventio_core.dart';

/// Versioned canonical envelope for a separately owned customization overlay.
/// It contains metadata only; record data is never serialized here.
class LocalCustomizationPackage {
  LocalCustomizationPackage._(this.json, this.overlay);

  static const formatVersion = 1;
  final Map<String, dynamic> json;
  final MetadataCustomization overlay;

  Map<String, dynamic> toJson() => json;

  factory LocalCustomizationPackage.create({
    required MetadataCustomization overlay,
    required DateTime createdAtUtc,
    String source = 'local',
  }) {
    if (!const {'local', 'imported'}.contains(source)) {
      throw const ContractError(
        'INVALID_CUSTOMIZATION_PROVENANCE',
        'Unsupported customization provenance.',
      );
    }
    final payload = <String, dynamic>{
      'formatVersion': formatVersion,
      'provenance': {
        'source': source,
        'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
      },
      'moduleId': overlay.moduleId,
      'moduleVersion': overlay.moduleVersion,
      'baseSha256': overlay.baseSha256,
      'overlay': overlay.json,
    };
    final digest = sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString();
    return LocalCustomizationPackage.fromJson({
      ...payload,
      'packageSha256': digest,
    });
  }

  factory LocalCustomizationPackage.fromJson(Map<String, dynamic> source) {
    wave2Keys(source, const {
      'formatVersion',
      'provenance',
      'moduleId',
      'moduleVersion',
      'baseSha256',
      'overlay',
      'packageSha256',
    });
    if (source['formatVersion'] != formatVersion ||
        utf8.encode(canonicalJson(source)).length > 65536 ||
        !RegExp(
          r'^[0-9a-f]{64}$',
        ).hasMatch(requireString(source, 'packageSha256'))) {
      throw const ContractError(
        'INVALID_CUSTOMIZATION_PACKAGE',
        'Invalid customization package envelope.',
      );
    }
    final payload = Map<String, dynamic>.from(source)..remove('packageSha256');
    final actual = sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString();
    if (actual != source['packageSha256']) {
      throw const ContractError(
        'CUSTOMIZATION_PACKAGE_TAMPERED',
        'The customization package integrity check failed.',
      );
    }
    final provenance = requireMap(source['provenance'], 'provenance');
    wave2Keys(provenance, const {'source', 'createdAtUtc'});
    final created = DateTime.tryParse(
      requireString(provenance, 'createdAtUtc'),
    );
    final overlay = MetadataCustomization.fromJson(
      Map<String, dynamic>.from(requireMap(source['overlay'], 'overlay')),
    );
    if (!const {'local', 'imported'}.contains(provenance['source']) ||
        created == null ||
        requireString(source, 'moduleId') != overlay.moduleId ||
        requireString(source, 'moduleVersion') != overlay.moduleVersion ||
        requireString(source, 'baseSha256') != overlay.baseSha256) {
      throw const ContractError(
        'INVALID_CUSTOMIZATION_PACKAGE',
        'Envelope identity and provenance must match the validated overlay.',
      );
    }
    return LocalCustomizationPackage._(
      _freezePackageValue(source) as Map<String, dynamic>,
      overlay,
    );
  }

  /// Validates exact base identity and all metadata conflicts before returning
  /// a merged declarative package. This operation has no storage side effects.
  ExtensionBundle previewApply(ExtensionBundle base) {
    final digest = sha256
        .convert(utf8.encode(canonicalJson(base.toJson())))
        .toString();
    if (digest != overlay.baseSha256 ||
        base.moduleId != overlay.moduleId ||
        base.version != overlay.moduleVersion) {
      throw const ContractError(
        'CUSTOMIZATION_BASE_INCOMPATIBLE',
        'The customization is pinned to another base package version or digest.',
      );
    }
    return overlay.merge(base, allowSensitiveDocTypes: true);
  }

  LocalCustomizationPackage rebaseOnto(
    ExtensionBundle target, {
    required DateTime createdAtUtc,
  }) {
    final digest = sha256
        .convert(utf8.encode(canonicalJson(target.toJson())))
        .toString();
    final rebased = overlay.rebase(
      target,
      digest,
      allowSensitiveDocTypes: true,
    );
    return LocalCustomizationPackage.create(
      overlay: rebased,
      createdAtUtc: createdAtUtc,
      source: 'imported',
    );
  }
}

Object? _freezePackageValue(Object? value) => switch (value) {
  Map() => Map<String, dynamic>.unmodifiable({
    for (final entry in value.entries)
      entry.key as String: _freezePackageValue(entry.value),
  }),
  List() => List<dynamic>.unmodifiable(value.map(_freezePackageValue)),
  _ => value,
};
