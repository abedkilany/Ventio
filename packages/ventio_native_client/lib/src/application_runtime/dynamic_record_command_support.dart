import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../database/local_command_queue.dart';
import '../synchronization/command_id.dart';

Future<void> queueDynamicRecordCommand({
  required LocalCommandQueue? queue,
  required LocalExtensionStore store,
  required HostConnectionProfile? profile,
  required LocalExtensionRecord record,
  required String? moduleVersion,
  required DocTypeDefinition definition,
  required Map<String, dynamic> values,
}) async {
  if (queue == null || profile == null) return;
  final actorId = profile.actorId;
  final deviceId = profile.deviceId;
  if (actorId == null || deviceId == null || moduleVersion == null) {
    throw StateError('Reconnect to Host to refresh the persistent identity.');
  }
  final hostValues = Map<String, dynamic>.of(values);
  final provisionalNameField = definition.namingSeries?.field;
  if (provisionalNameField != null) {
    hostValues.remove(provisionalNameField);
  }
  final commandId = createCommandId();
  final command = record.hostRevision == null
      ? ExtensionRecordCommand.create(
          commandId: commandId,
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
          recordId: record.recordId,
          actorId: actorId,
          deviceId: deviceId,
          moduleId: record.moduleId,
          moduleVersion: moduleVersion,
          docType: definition.name,
          schemaVersion: definition.schemaVersion,
          values: hostValues,
        )
      : ExtensionRecordCommand.update(
          commandId: commandId,
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
          recordId: record.recordId,
          expectedRevision: record.hostRevision!,
          actorId: actorId,
          deviceId: deviceId,
          moduleId: record.moduleId,
          moduleVersion: moduleVersion,
          docType: definition.name,
          schemaVersion: definition.schemaVersion,
          values: hostValues,
        );
  await queue.enqueue(command.envelope);
  await store.markRecordPending(
    recordId: record.recordId,
    scope: record.scope,
    commandId: commandId,
  );
}
