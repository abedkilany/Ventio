import '../../application_manager/local_extension_store.dart';
import '../../records/local_record_revision_history_repository.dart';

/// Internal, store-bound read service for one record's local revision history.
/// It accepts no actor, permission set, or field mask; the repository resolves
/// the live authenticated session and projects each changed field on every call.
final class LocalRecordRevisionHistoryService {
  const LocalRecordRevisionHistoryService(this._store);

  final LocalExtensionStore _store;

  Future<List<LocalRecordRevisionHistoryEntry>> readHistory({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    int limit = 100,
  }) => LocalRecordRevisionHistoryRepository.forStore(_store).readHistory(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    limit: limit,
  );
}
