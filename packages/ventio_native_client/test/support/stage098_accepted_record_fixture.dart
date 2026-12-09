import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

/// Seed a legacy Host-accepted record using a separate Host-mode connection.
/// The store being exercised by authorization tests stays in standalone mode.
Future<void> seedLegacyAcceptedRecord({
  required DatabaseFactory factory,
  required String path,
  required String recordId,
  required RecordScope scope,
  required String commandId,
}) async {
  final hostFixture = await LocalExtensionStore.open(
    factory: factory,
    path: path,
    singleInstance: false,
    enforceLocalIdentity: false,
  );
  try {
    await hostFixture.markRecordPending(
      recordId: recordId,
      scope: scope,
      commandId: commandId,
    );
    await hostFixture.applyHostReceipt(
      recordId: recordId,
      scope: scope,
      commandId: commandId,
      receipt: CommandReceipt(
        commandId: commandId,
        status: 'ACCEPTED',
        hostRevision: 1,
      ),
      documentStatus: 1,
    );
  } finally {
    await hostFixture.close();
  }
}
