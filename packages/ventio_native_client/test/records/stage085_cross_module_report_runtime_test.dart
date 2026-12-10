// S085 cross-module report regression source. NOT_RUN under D-W02-010.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

import '../../../ventio_core/test/support/wave2_fixtures.dart';

const _targetModule = 'com.example.s085_target';
const _scope = RecordScope(
  organizationId: 'org-s085-cross',
  companyId: 'co-s085-cross',
  branchId: 'branch-s085-cross',
);

Object? _rewriteTarget(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        _rewriteTarget(entry.key) as String: _rewriteTarget(entry.value),
    };
  }
  if (value is List) return value.map(_rewriteTarget).toList();
  if (value is String) {
    return value
        .replaceAll(w2Module, _targetModule)
        .replaceAll('com_example_wave2', 'com_example_s085_target')
        .replaceAll('Asset', 'TargetRecord');
  }
  return value;
}

Map<String, dynamic> _targetBundle({String version = '1.0.0'}) {
  final bundle = _rewriteTarget(w2BundleJson()) as Map<String, dynamic>;
  (bundle['manifest'] as Map<String, dynamic>)['version'] = version;
  (bundle['manifest'] as Map<String, dynamic>)['docTypes'] = ['TargetRecord'];
  bundle['reports'] = <Object>[];
  bundle['dependencyVersions'] = <String, String>{};
  return bundle;
}

Map<String, dynamic> _ownerBundle() {
  final bundle = w2BundleJson();
  final manifest = bundle['manifest'] as Map<String, dynamic>;
  manifest['dependencies'] = [_targetModule];
  bundle['dependencyVersions'] = {_targetModule: '1.0.0'};
  final asset = (bundle['docTypes'] as List).single as Map<String, dynamic>;
  (asset['fields'] as List).add({
    'name': 'linked_record',
    'type': 'reference',
    'required': false,
    'referenceTo': 'TargetRecord',
    'referenceModuleId': _targetModule,
    'label': 'Linked record',
    'labelKey': '$w2Label.asset.linked_record',
  });
  final ui = asset['ui'] as Map<String, dynamic>;
  (ui['formFields'] as List).add('linked_record');
  (ui['detailFields'] as List).add('linked_record');
  final catalog = bundle['englishCatalog'] as Map<String, dynamic>;
  catalog
    ..['$w2Label.asset.linked_record'] = 'Linked record'
    ..['$w2Label.report.count'] = 'Linked asset count'
    ..['$w2Label.report.count.value'] = 'Assets';
  final digest = sha256
      .convert(utf8.encode('Asset.linked_record->TargetRecord'))
      .toString();
  final joinId = 'ref_${digest.substring(0, 32)}';
  bundle['reports'] = [
    {
      'schemaVersion': ReportDefinition.currentSchemaVersion,
      'id': 'linked_asset_count',
      'docType': 'Asset',
      'label': 'Linked asset count',
      'labelKey': '$w2Label.report.count',
      'filters': <String>[],
      'relationshipFields': ['linked_record'],
      'relationshipJoinPath': [joinId],
      'relationshipJoins': [
        {
          'id': joinId,
          'fromModuleId': w2Module,
          'fromDocType': 'Asset',
          'fromField': 'linked_record',
          'toModuleId': _targetModule,
          'toDocType': 'TargetRecord',
          'toField': aggregateRecordIdJoinKey,
        },
      ],
      'groupBy': null,
      'sortBy': null,
      'descending': false,
      'aggregates': [
        {
          'id': 'count',
          'operation': 'count',
          'label': 'Assets',
          'labelKey': '$w2Label.report.count.value',
        },
      ],
    },
  ];
  return bundle;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S085-RUNTIME-X01 excludes a dependency row denied by its row policy',
    () async {
      final directory = await Directory.systemTemp.createTemp('s085-cross-');
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}/workspace.sqlite',
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S085 cross-module report workspace',
        ownerDisplayName: 'S085 owner',
        username: 'owner',
        password: 'S085-cross-module-owner-password-44!',
      );
      await store.installBundle(ExtensionBundle.fromJson(_targetBundle()));
      await store.activate(_targetModule);
      await store.installBundle(ExtensionBundle.fromJson(_ownerBundle()));
      await store.activate(w2Module);

      final member = await store.createLocalUser(
        username: 's085-member',
        displayName: 'S085 member',
        password: 'S085-cross-module-member-password-44!',
      );
      final role = await store.createLocalRole(name: 'S085 report reader');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in [
        'platform.extensions.read',
        'platform.records.read',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: w2Module,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: {
          'op': 'in',
          'field': 'name',
          'value': ['Linked asset', 'Visible linked asset'],
        },
      );
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _targetModule,
        docTypeName: 'TargetRecord',
        operation: 'read',
        effect: 'ALLOW',
        predicate: {
          'op': 'eq',
          'field': 'name',
          'value': 'Member-visible target',
        },
      );

      final databasePath = '${directory.path}/workspace.sqlite';
      final permissionDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final permissionTransactions = LocalStoreTransactionCoordinator(
        permissionDatabase,
        databasePath,
      );
      final ownerIdentity = LocalIdentityRepository(
        transactions: permissionTransactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      try {
        await ownerIdentity.authenticateLocalOwner(
          username: 'owner',
          password: 'S085-cross-module-owner-password-44!',
        );
        final schema = LocalSchemaRepository(
          transactions: permissionTransactions,
          identity: ownerIdentity,
        );
        final fieldPermissions = LocalRecordFieldPermissionsRepository(
          transactions: permissionTransactions,
          identity: ownerIdentity,
          schema: schema,
        );
        await fieldPermissions.setPolicy(
          roleId: role.roleId,
          moduleId: w2Module,
          docTypeName: 'Asset',
          fieldPath: 'linked_record',
          operation: 'read',
          effect: 'ALLOW',
        );
        await fieldPermissions.setPolicy(
          roleId: role.roleId,
          moduleId: _targetModule,
          docTypeName: 'TargetRecord',
          fieldPath: 'name',
          operation: 'read',
          effect: 'ALLOW',
        );
      } finally {
        ownerIdentity.signOutLocalOwner();
        await permissionTransactions.close();
      }

      final target = await store.createRecord(
        moduleId: _targetModule,
        docTypeName: 'TargetRecord',
        scope: _scope,
        recordId: w2Id(801),
        values: {'name': 'Policy-hidden target'},
      );
      final visibleTarget = await store.createRecord(
        moduleId: _targetModule,
        docTypeName: 'TargetRecord',
        scope: _scope,
        recordId: w2Id(802),
        values: {'name': 'Member-visible target'},
      );
      await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: w2Id(803),
        values: {'name': 'Linked asset', 'linked_record': target.recordId},
      );
      await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: w2Id(804),
        values: {
          'name': 'Visible linked asset',
          'linked_record': visibleTarget.recordId,
        },
      );
      await store.createRecord(
        moduleId: w2Module,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: w2Id(805),
        values: {'name': 'Unlinked asset'},
      );

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's085-member',
        password: 'S085-cross-module-member-password-44!',
      );
      expect(
        await store.getRecord(
          moduleId: _targetModule,
          docTypeName: 'TargetRecord',
          recordId: target.recordId,
          scope: _scope,
        ),
        isNull,
      );

      await expectLater(
        LocalSampleReportService(store).run(
          moduleId: w2Module,
          reportId: 'linked_asset_count',
          scope: _scope,
          filters: const {'unsupported_field': 'probe'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      final result = await LocalSampleReportService(
        store,
      ).run(moduleId: w2Module, reportId: 'linked_asset_count', scope: _scope);
      expect(target.recordId, isNotEmpty);
      expect(result.rowCount, 1);
      expect(result.groups.single.aggregates, {'count': 1});

      // S085-R03-SNAPSHOT01: reject a stale package identity even if its
      // report shape and visible values would otherwise produce a result.
      final bundle = await store.readInstalledBundle(w2Module);
      final installedReport = bundle.reports.single;
      final sourceDocType = bundle.docTypes.single;
      await expectLater(
        store.aggregates.execute(
          moduleId: w2Module,
          docTypeName: sourceDocType.name,
          scope: _scope,
          report: installedReport,
          expectedPackageVersion: '0.0.1',
          plan: installedReport.buildAggregatePlan(
            suppliedValues: const {},
            sourceDocType: sourceDocType,
          ),
        ),
        throwsA(isA<ContractError>()),
      );

      // S090-R04-STORE01: preview uses the same authorized store projection;
      // a requested record ID is not replaced with another visible record.
      final preview = await store.readLocalPrintPreviewSnapshot(
        moduleId: _targetModule,
        docTypeName: 'TargetRecord',
        scope: _scope,
        recordId: visibleTarget.recordId,
      );
      expect(preview.recordId, visibleTarget.recordId);
      expect(preview.values['name'], 'Member-visible target');
      expect(preview.permittedFields, contains('name'));
      expect(preview.permittedFields, isNot(contains('secret')));
      expect(preview.values.containsKey('secret'), isFalse);
      await expectLater(
        store.readLocalPrintPreviewSnapshot(
          moduleId: _targetModule,
          docTypeName: 'TargetRecord',
          scope: _scope,
          recordId: target.recordId,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.readLocalPrintPreviewSnapshot(
          moduleId: _targetModule,
          docTypeName: 'TargetRecord',
          scope: _scope,
          recordId: 'missing-preview-record',
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      // A newly revoked endpoint row policy must affect the next report run.
      await store.authenticateLocalOwner(
        username: 'owner',
        password: 'S085-cross-module-owner-password-44!',
      );
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _targetModule,
        docTypeName: 'TargetRecord',
        operation: 'read',
        effect: 'DENY',
        predicate: {
          'op': 'eq',
          'field': 'name',
          'value': 'Member-visible target',
        },
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's085-member',
        password: 'S085-cross-module-member-password-44!',
      );
      final revoked = await LocalSampleReportService(
        store,
      ).run(moduleId: w2Module, reportId: 'linked_asset_count', scope: _scope);
      expect(revoked.rowCount, 0);
      expect(revoked.groups.single.aggregates, {'count': 0});
      await expectLater(
        store.readLocalPrintPreviewSnapshot(
          moduleId: _targetModule,
          docTypeName: 'TargetRecord',
          scope: _scope,
          recordId: visibleTarget.recordId,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'S085 metadata keeps supported relationships portable and rejects malformed dependency contracts',
    () {
      final installed = ExtensionBundle.fromJson(_ownerBundle());
      final restored = ExtensionBundle.fromJson(installed.toJson());
      expect(
        canonicalJson(restored.reports.single.toJson()),
        canonicalJson(installed.reports.single.toJson()),
      );
      expect(restored.manifest.dependencies, [_targetModule]);

      final missingDependency = _ownerBundle();
      (missingDependency['manifest'] as Map<String, dynamic>)['dependencies'] =
          <String>[];
      expect(
        () => ExtensionBundle.fromJson(missingDependency),
        throwsA(isA<ContractError>()),
      );

      final invalidEndpoint = _ownerBundle();
      final report =
          (invalidEndpoint['reports'] as List).single as Map<String, dynamic>;
      ((report['relationshipJoins'] as List).single
              as Map<String, dynamic>)['toField'] =
          'name';
      expect(
        () => ExtensionBundle.fromJson(invalidEndpoint),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S085 rejects an installed dependency below the report package minimum',
    () async {
      final directory = await Directory.systemTemp.createTemp('s085-version-');
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfi,
        path: '${directory.path}/workspace.sqlite',
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S085 versioned dependency workspace',
        ownerDisplayName: 'S085 owner',
        username: 'owner',
        password: 'S085-cross-module-owner-password-44!',
      );
      await store.installBundle(
        ExtensionBundle.fromJson(_targetBundle(version: '0.9.0')),
      );

      try {
        await store.installBundle(ExtensionBundle.fromJson(_ownerBundle()));
        await store.activate(_targetModule);
        await store.activate(w2Module);
      } on ContractError {
        return;
      } on ExtensionStoreException {
        return;
      }
      await expectLater(
        LocalSampleReportService(store).run(
          moduleId: w2Module,
          reportId: 'linked_asset_count',
          scope: _scope,
        ),
        throwsA(anyOf(isA<ContractError>(), isA<ExtensionStoreException>())),
      );
    },
  );
}
