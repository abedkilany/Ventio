import '../../application_manager/local_extension_store.dart';
import '../../audit/local_audit_event_repository.dart';
import '../../local_data/local_store_contracts.dart';

/// Internal owner-only read boundary for the local S046 audit trail.
///
/// This service is intentionally absent from root exports and ordinary
/// navigation. The repository rechecks the current owner session on every
/// read, so retaining a service instance cannot retain authorization.
class LocalAuditTrailService {
  LocalAuditTrailService(LocalExtensionStore store)
    : _events = LocalAuditEventRepository.forStore(store);

  final LocalAuditEventRepository _events;

  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  }) => _events.readRecent(limit: limit, beforeSequence: beforeSequence);
}
