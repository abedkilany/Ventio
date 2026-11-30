part of '../local_extension_store.dart';

class LocalCustomizationEntry {
  const LocalCustomizationEntry({
    required this.moduleId,
    required this.customizationId,
    required this.package,
    required this.enabled,
    required this.createdAtUtc,
  });

  final String moduleId;
  final String customizationId;
  final LocalCustomizationPackage package;
  final bool enabled;
  final DateTime createdAtUtc;
}

/// A device-local routing choice. Host permissions remain authoritative and
/// are revalidated for every request; these identifiers are never trusted by
/// the Host without matching the credential's current exact-scope grants.
class HostConnectionProfile {
  const HostConnectionProfile({
    required this.endpoint,
    required this.tenantId,
    required this.companyId,
    required this.branchId,
    this.actorId,
    this.deviceId,
  });

  final String endpoint;
  final String tenantId;
  final String companyId;
  final String branchId;
  final String? actorId;
  final String? deviceId;

  factory HostConnectionProfile.fromRow(Map<String, Object?> row) =>
      HostConnectionProfile(
        endpoint: row['endpoint']! as String,
        tenantId: row['tenant_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
        actorId: row['actor_id'] as String?,
        deviceId: row['device_id'] as String?,
      );
}
