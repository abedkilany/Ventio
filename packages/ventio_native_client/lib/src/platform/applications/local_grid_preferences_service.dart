import '../../application_manager/local_extension_store.dart';
import '../../records/local_grid_preferences_repository.dart';

export '../../records/local_grid_preferences_repository.dart'
    show LocalGridColumnPreference, LocalGridPreferences;

/// Internal display-preference boundary for the trusted local record grid.
/// The store supplies identity and live authorization; callers supply no actor
/// or field mask.
final class LocalGridPreferencesService {
  LocalGridPreferencesService(LocalExtensionStore store)
    : _repository = LocalGridPreferencesRepository.forStore(store);

  final LocalGridPreferencesRepository _repository;

  Future<LocalGridPreferences> read({
    required String moduleId,
    required String docTypeName,
    String? childTableFieldName,
  }) => _repository.read(
    moduleId: moduleId,
    docTypeName: docTypeName,
    childTableFieldName: childTableFieldName,
  );

  Future<LocalGridPreferences> save({
    required String moduleId,
    required String docTypeName,
    String? childTableFieldName,
    required List<String> orderedFieldNames,
    required Map<String, int> widthsByFieldName,
  }) => _repository.save(
    moduleId: moduleId,
    docTypeName: docTypeName,
    childTableFieldName: childTableFieldName,
    orderedFieldNames: orderedFieldNames,
    widthsByFieldName: widthsByFieldName,
  );
}
