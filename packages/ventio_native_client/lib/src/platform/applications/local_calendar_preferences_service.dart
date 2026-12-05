import '../../application_manager/local_extension_store.dart';
import '../../records/local_calendar_preferences_repository.dart';

export '../../records/local_calendar_preferences_repository.dart'
    show LocalCalendarPreferences, LocalCalendarViewMode;

/// Trusted boundary for persistent standalone-local calendar display settings.
/// The store resolves the current user, schema and readable date fields.
final class LocalCalendarPreferencesService {
  LocalCalendarPreferencesService(LocalExtensionStore store)
    : _repository = LocalCalendarPreferencesRepository.forStore(store);

  final LocalCalendarPreferencesRepository _repository;

  Future<LocalCalendarPreferences> read({
    required String moduleId,
    required String docTypeName,
  }) => _repository.read(moduleId: moduleId, docTypeName: docTypeName);

  Future<LocalCalendarPreferences> save({
    required String moduleId,
    required String docTypeName,
    required LocalCalendarViewMode mode,
    required String startDateField,
    String? endDateField,
    required String anchorDate,
  }) => _repository.save(
    moduleId: moduleId,
    docTypeName: docTypeName,
    mode: mode,
    startDateField: startDateField,
    endDateField: endDateField,
    anchorDate: anchorDate,
  );
}
