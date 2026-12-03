import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_grid_preferences_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S050 display-preference source assertions use disposable SQLite and the
// store-owned authenticated identity. Preferences are never an authorization
// source. Every assertion remains NOT_RUN under D-005.
const _moduleId = 'com.example.s050_grid_preferences';
const _ownerPassword = 'S050-Grid-Preferences-Owner-Password-2026!';
const _memberPassword = 'S050-Grid-Preferences-Member-Password-2026!';
const _ownerUsername = 's050-grid-owner';
const _memberUsername = 's050-grid-member';

Map<String, dynamic> _docType({
  bool includeQuantity = true,
  bool includeCategory = false,
  bool includeChildName = false,
}) => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': includeCategory || includeChildName ? 2 : 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s050_grid_preferences.asset.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s050_grid_preferences.asset.read',
    'create': 'extension.com_example_s050_grid_preferences.asset.create',
    'update': 'extension.com_example_s050_grid_preferences.asset.update',
    'delete': 'extension.com_example_s050_grid_preferences.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s050_grid_preferences.asset.name',
    },
    if (includeQuantity)
      {
        'name': 'quantity',
        'type': 'integer',
        'required': false,
        'minValue': 0,
        'label': 'Quantity',
        'labelKey':
            'extension.com_example_s050_grid_preferences.asset.quantity',
      },
    if (includeCategory)
      {
        'name': 'category',
        'type': 'text',
        'required': false,
        'maxLength': 80,
        'label': 'Category',
        'labelKey':
            'extension.com_example_s050_grid_preferences.asset.category',
      },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s050_grid_preferences.asset.secret',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': false,
      'label': 'Lines',
      'labelKey': 'extension.com_example_s050_grid_preferences.asset.lines',
      'childDocType': {
        'name': 'AssetLine',
        'label': 'Asset line',
        'labelKey':
            'extension.com_example_s050_grid_preferences.asset_line.label',
        'fields': [
          {
            'name': 'sku',
            'type': 'text',
            'required': true,
            'maxLength': 80,
            'label': 'SKU',
            'labelKey':
                'extension.com_example_s050_grid_preferences.asset_line.sku',
          },
          if (includeChildName)
            {
              'name': 'name',
              'type': 'text',
              'required': false,
              'maxLength': 80,
              'label': 'Line name',
              'labelKey':
                  'extension.com_example_s050_grid_preferences.asset_line.name',
            },
          {
            'name': 'lineQuantity',
            'type': 'integer',
            'required': true,
            'minValue': 1,
            'label': 'Line quantity',
            'labelKey':
                'extension.com_example_s050_grid_preferences.asset_line.quantity',
          },
        ],
      },
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': [
      'name',
      if (includeQuantity) 'quantity',
      if (includeCategory) 'category',
      'secret',
      'lines',
    ],
    'detailFields': ['name'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late String memberRoleId;

  Future<void> openStore({bool authenticateOwner = true}) async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      singleInstance: false,
    );
    if (authenticateOwner) {
      await store.authenticateLocalOwner(
        username: _ownerUsername,
        password: _ownerPassword,
      );
    }
  }

  Future<void> installMemberReadPolicies() async {
    final member = await store.createLocalUser(
      username: _memberUsername,
      displayName: 'S050 Grid Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S050 Grid Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );

    final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final transactions = LocalStoreTransactionCoordinator(
      policyDatabase,
      databasePath,
    );
    final ownerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: DateTime.now,
    );
    await ownerIdentity.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      ),
    );
    for (final fieldName in const ['name', 'quantity']) {
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldName,
        operation: 'read',
        effect: 'ALLOW',
      );
    }
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      fieldPath: 'secret',
      operation: 'read',
      effect: 'DENY',
    );
    for (final fieldPath in const ['lines', 'lines.sku']) {
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldPath,
        operation: 'read',
        effect: 'ALLOW',
      );
    }
    ownerIdentity.signOutLocalOwner();
    await transactions.close();
  }

  Future<void> changeMemberReadPolicy({
    required String fieldPath,
    required String? effect,
  }) async {
    final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final transactions = LocalStoreTransactionCoordinator(
      policyDatabase,
      databasePath,
    );
    final ownerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: DateTime.now,
    );
    await ownerIdentity.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      ),
    );
    if (effect == null) {
      await fieldPolicies.removePolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldPath,
        operation: 'read',
      );
    } else {
      await fieldPolicies.setPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldPath,
        operation: 'read',
        effect: effect,
      );
    }
    ownerIdentity.signOutLocalOwner();
    await transactions.close();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s050_grid_prefs_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    await openStore(authenticateOwner: false);
    await store.createLocalWorkspace(
      workspaceName: 'S050 grid preferences workspace',
      ownerDisplayName: 'S050 Grid Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S050 Grid Preferences',
      description: 'Synthetic local grid preferences fixture.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await installMemberReadPolicies();
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  List<(String, int)> columns(LocalGridPreferences preferences) => [
    for (final column in preferences.columns)
      (column.fieldName, column.widthLogicalPixels),
  ];

  test(
    'S050 preferences clamp widths, retain order, and isolate local users',
    () async {
      final ownerPreferences = LocalGridPreferencesService(store);
      final ownerSaved = await ownerPreferences.save(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        orderedFieldNames: const ['secret', 'name', 'secret', 'quantity'],
        widthsByFieldName: const {'secret': 20, 'name': 245, 'quantity': 900},
      );
      expect(columns(ownerSaved), [
        ('secret', 80),
        ('name', 245),
        ('quantity', 600),
      ]);
      final ownerChildSaved = await ownerPreferences.save(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        childTableFieldName: 'lines',
        orderedFieldNames: const ['lineQuantity', 'sku'],
        widthsByFieldName: const {'lineQuantity': 300, 'sku': 220},
      );
      expect(columns(ownerChildSaved), [('lineQuantity', 300), ('sku', 220)]);

      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      final memberPreferences = LocalGridPreferencesService(store);
      final memberSaved = await memberPreferences.save(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        orderedFieldNames: const ['quantity', 'secret', 'name'],
        widthsByFieldName: const {'quantity': 190, 'secret': 320, 'name': 260},
      );
      expect(columns(memberSaved), [('quantity', 190), ('name', 260)]);

      store.signOutLocalOwner();
      await store.close();
      await openStore(authenticateOwner: false);
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      expect(
        columns(
          await LocalGridPreferencesService(
            store,
          ).read(moduleId: _moduleId, docTypeName: 'Asset'),
        ),
        [('quantity', 190), ('name', 260)],
        reason: 'member display order survives SQLite close/reopen',
      );

      store.signOutLocalOwner();
      await store.close();
      await openStore();
      expect(
        columns(
          await LocalGridPreferencesService(
            store,
          ).read(moduleId: _moduleId, docTypeName: 'Asset'),
        ),
        [('secret', 80), ('name', 245), ('quantity', 600)],
        reason: 'preferences are keyed by the store-verified local user',
      );
      expect(
        columns(
          await LocalGridPreferencesService(store).read(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            childTableFieldName: 'lines',
          ),
        ),
        [('lineQuantity', 300), ('sku', 220)],
        reason: 'child-table layout has its own stable preference identity',
      );
    },
  );

  // This case performs repeated real 600k-round password verification while
  // changing S043 policies and reprojecting the schema-backed preferences.
  test(
    'S050 read reprojects preferences after live S043 revocation and schema change',
    () async {
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      final memberPreferences = LocalGridPreferencesService(store);
      final saved = await memberPreferences.save(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        orderedFieldNames: const ['quantity', 'secret', 'name', 'removedField'],
        widthsByFieldName: const {
          'quantity': 200,
          'secret': 300,
          'name': 220,
          'removedField': 180,
        },
      );
      expect(columns(saved), [('quantity', 200), ('name', 220)]);

      store.signOutLocalOwner();
      await changeMemberReadPolicy(fieldPath: 'secret', effect: 'ALLOW');
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      expect(
        columns(
          await LocalGridPreferencesService(
            store,
          ).read(moduleId: _moduleId, docTypeName: 'Asset'),
        ),
        [('quantity', 200), ('name', 220)],
        reason:
            'a denied field dropped on save is not restored by a later grant',
      );

      store.signOutLocalOwner();
      await changeMemberReadPolicy(fieldPath: 'quantity', effect: null);
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      final afterRevocation = await LocalGridPreferencesService(
        store,
      ).read(moduleId: _moduleId, docTypeName: 'Asset');
      expect(columns(afterRevocation), [('name', 220)]);

      store.signOutLocalOwner();
      await changeMemberReadPolicy(fieldPath: 'quantity', effect: 'ALLOW');
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      final afterRegrant = await LocalGridPreferencesService(store).save(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        orderedFieldNames: const ['quantity', 'name'],
        widthsByFieldName: const {'quantity': 200, 'name': 220},
      );
      expect(columns(afterRegrant), [('quantity', 200), ('name', 220)]);

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: _ownerUsername,
        password: _ownerPassword,
      );
      await store.saveDocType(_docType(includeCategory: true));
      store.signOutLocalOwner();
      await changeMemberReadPolicy(fieldPath: 'category', effect: 'ALLOW');
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      expect(
        columns(
          await LocalGridPreferencesService(
            store,
          ).read(moduleId: _moduleId, docTypeName: 'Asset'),
        ),
        [('quantity', 200), ('name', 220), ('category', 180)],
        reason:
            'a newly added schema field joins the saved layout in schema order',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'S050 child preferences retain child exclusions and live field projection',
    () async {
      await store.saveDocType(_docType(includeChildName: true));
      await changeMemberReadPolicy(fieldPath: 'lines.name', effect: 'ALLOW');
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      final preferences = LocalGridPreferencesService(store);
      final saved = await preferences.save(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        childTableFieldName: 'lines',
        orderedFieldNames: const ['name', 'sku', 'lineQuantity'],
        widthsByFieldName: const {
          'name': 210,
          'sku': 230,
          'lineQuantity': 250,
        },
      );
      expect(columns(saved), [('name', 210), ('sku', 230)]);

      store.signOutLocalOwner();
      await changeMemberReadPolicy(
        fieldPath: 'lines.lineQuantity',
        effect: 'ALLOW',
      );
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      expect(
        columns(
          await preferences.read(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            childTableFieldName: 'lines',
          ),
        ),
        [('name', 210), ('sku', 230)],
        reason:
            'a child field excluded while unavailable stays excluded '
            'after grant',
      );

      store.signOutLocalOwner();
      await changeMemberReadPolicy(fieldPath: 'lines.sku', effect: 'DENY');
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      expect(
        columns(
          await preferences.read(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            childTableFieldName: 'lines',
          ),
        ),
        [('name', 210)],
        reason:
            'child permissions are reprojected live without changing '
            'parent layout',
      );

      store.signOutLocalOwner();
      await changeMemberReadPolicy(fieldPath: 'lines.sku', effect: 'ALLOW');
      await store.internalAuthenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      );
      expect(
        columns(
          await preferences.save(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            childTableFieldName: 'lines',
            orderedFieldNames: const ['name', 'sku'],
            widthsByFieldName: const {'name': 210, 'sku': 230},
          ),
        ),
        [('name', 210), ('sku', 230)],
        reason:
            'child regrant allows the previously included column to be saved '
            'again',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
