import 'package:sqflite_common/sqlite_api.dart';

import '../application_manager/local_extension_store.dart';

/// Opens the local application store using the already selected database
/// backend and storage path. Platform path and backend selection stay with the
/// application composition boundary.
class LocalExtensionStoreFactory {
  const LocalExtensionStoreFactory._();

  static Future<LocalExtensionStore> open({
    required DatabaseFactory factory,
    required String path,
    bool enforceLocalIdentity = false,
  }) => LocalExtensionStore.open(
    factory: factory,
    path: path,
    enforceLocalIdentity: enforceLocalIdentity,
  );
}
