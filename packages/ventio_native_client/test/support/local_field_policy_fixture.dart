import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

Future<void> setFixtureFieldPolicies({
  required String path,
  required String owner,
  required String password,
  required String roleId,
  required String moduleId,
  required String docTypeName,
  required List<(String, String, String)> policies,
}) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: DateTime.now,
  );
  try {
    if (await identity.authenticateLocalOwner(
          username: owner,
          password: password,
        ) ==
        null) {
      throw StateError('The fixture owner could not sign in.');
    }
    final permissions = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: identity,
      schema: LocalSchemaRepository(
        transactions: transactions,
        identity: identity,
      ),
    );
    for (final (fieldPath, operation, effect) in policies) {
      await permissions.setPolicy(
        roleId: roleId,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: fieldPath,
        operation: operation,
        effect: effect,
      );
    }
  } finally {
    identity.signOutLocalOwner();
    await transactions.close();
  }
}
