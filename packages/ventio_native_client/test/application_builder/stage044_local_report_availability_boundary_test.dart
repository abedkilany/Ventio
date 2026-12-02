import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

// S044-REPORT01. These source assertions use the real local package lifecycle,
// store-owned verified identities, and the trusted application service. No
// report caller can supply an actor, permission result, or identity.
const _moduleId = 'com.example.s044_report_availability';
const _ownerPassword = 'S044-Availability-Owner-2026!';
const _memberPassword = 'S044-Availability-Member-2026!';
const _scope = RecordScope(
  organizationId: 's044-availability-org',
  companyId: 's044-availability-company',
  branchId: 's044-availability-branch',
);
const _savedReportId = 'asset_count_by_category';
const _unavailableCode = 'LOCAL_REPORT_UNAVAILABLE';
const _unavailableMessage =
    'The local report is unavailable for the current workspace policy.';

Map<String, dynamic> _assetDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_report_availability.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_report_availability.asset.read',
    'create': 'extension.com_example_s044_report_availability.asset.create',
    'update': 'extension.com_example_s044_report_availability.asset.update',
  },
  'fields': [
    {
      'name': 'category',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Category',
      'labelKey':
          'extension.com_example_s044_report_availability.asset.category',
    },
  ],
  'ui': {
    'listColumns': ['category'],
    'formFields': ['category'],
    'detailFields': ['category'],
  },
};

Map<String, dynamic> _report() => {
  'id': _savedReportId,
  'docType': 'Asset',
  'label': 'Asset count by category',
  'labelKey':
      'extension.com_example.s044_report_availability.report.asset_count',
  'filters': const <String>[],
  'groupBy': 'category',
  'sortBy': 'category',
  'descending': false,
  'aggregates': [
    {
      'id': 'count',
      'operation': 'count',
      'label': 'Count',
      'labelKey':
          'extension.com_example.s044_report_availability.report.asset_count.count',
    },
  ],
};

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late String memberRoleId;

  Future<void> authenticateOwner() => store.internalAuthenticateLocalUser(
    username: 'workspace-owner',
    password: _ownerPassword,
  );

  Future<void> authenticateMember() => store.internalAuthenticateLocalUser(
    username: 'S044.Report.Availability.Member',
    password: _memberPassword,
  );

  Future<ExtensionStoreException> reportFailure(String reportId) async {
    try {
      await service.runLocalReport(
        moduleId: _moduleId,
        reportId: reportId,
        scope: _scope,
      );
    } on ExtensionStoreException catch (failure) {
      return failure;
    }
    throw StateError('Expected report lookup to fail.');
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_report_availability_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 report availability workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'S044.Report.Availability.Member',
      displayName: 'Report Availability Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'Report availability');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: memberRoleId);
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Report availability fixture',
      description: 'Synthetic report package availability boundary.',
    );
    await store.saveDocType(_assetDocType());
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(),
    );
    final package = await store.exportLocalPackage(_moduleId);
    await store.remove(_moduleId);
    await store.installLocalPackage(package);
    await store.activate(_moduleId);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'removed saved report and unknown ID have the same generic authorized denial',
    () async {
      final update = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(await store.exportLocalPackage(_moduleId)))
            as Map,
      );
      final manifest = Map<String, dynamic>.from(update['manifest'] as Map)
        ..['version'] = '0.2.0';
      update['manifest'] = manifest;
      update['reports'] = const <Object>[];

      await store.disable(_moduleId);
      await store.installLocalPackage(_seal(update));
      await store.activate(_moduleId);
      expect((await store.readInstalledBundle(_moduleId)).reports, isEmpty);

      final removedReport = await reportFailure(_savedReportId);
      final unknownReport = await reportFailure('not_a_saved_report');

      expect(removedReport.code, _unavailableCode);
      expect(removedReport.message, _unavailableMessage);
      expect(unknownReport.code, removedReport.code);
      expect(unknownReport.message, removedReport.message);
      expect(removedReport.message, isNot(contains(_savedReportId)));
      expect(unknownReport.message, isNot(contains('not_a_saved_report')));
    },
  );

  test(
    'current package-version mismatch has the same generic denial as an unknown report',
    () async {
      final unknownReport = await reportFailure('not_a_saved_report');
      await store.updateExtensionDetails(
        moduleId: _moduleId,
        displayName: 'Report availability fixture',
        description: 'Synthetic report package availability boundary.',
        version: '0.2.0',
      );

      final versionMismatch = await reportFailure(_savedReportId);

      expect(versionMismatch.code, _unavailableCode);
      expect(versionMismatch.message, _unavailableMessage);
      expect(versionMismatch.code, unknownReport.code);
      expect(versionMismatch.message, unknownReport.message);
      expect(versionMismatch.message, isNot(contains(_savedReportId)));
    },
  );

  test(
    'records.read without extensions.read cannot infer report ID existence',
    () async {
      await authenticateMember();

      final savedReport = await reportFailure(_savedReportId);
      final unknownReport = await reportFailure('not_a_saved_report');

      expect(savedReport.code, 'LOCAL_PERMISSION_DENIED');
      expect(unknownReport.code, savedReport.code);
      expect(unknownReport.message, savedReport.message);
      expect(savedReport.message, isNot(contains(_savedReportId)));
      expect(unknownReport.message, isNot(contains('not_a_saved_report')));
    },
  );
}
