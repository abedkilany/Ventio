import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/localization/app_localization.dart';

/// Shared first-party presentation for the Studio Builder and record runtime.
class RuntimeLocalOnlyNotice extends StatelessWidget {
  const RuntimeLocalOnlyNotice({
    required this.title,
    required this.body,
    required this.icon,
    super.key,
  });

  final String title;
  final String body;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(body),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

String runtimeEnumLabel(
  BuildContext context,
  FieldDefinition field,
  String value,
) {
  final raw = field.enumValues;
  if (!raw.contains(value)) return value;
  final fallback =
      field.enumLabels[value] ??
      value
          .replaceAll('_', ' ')
          .split(' ')
          .map((part) {
            if (part.isEmpty) return part;
            return '${part[0].toUpperCase()}${part.substring(1)}';
          })
          .join(' ');
  final key =
      field.enumLabelKeys[value] ??
      '${field.labelKey.substring(0, field.labelKey.lastIndexOf('.label'))}.enum.$value';
  return context.extensionMetadataText(key, fallback);
}

typedef RuntimeReferenceKey = (String, String, String);

/// Resolve only reference IDs present in the current authorized projection.
/// Each target is read through the normal scope/row/field permission boundary.
/// The result belongs to this load only; no process-wide label cache.
Future<Map<RuntimeReferenceKey, String>> loadRuntimeReferenceLabels({
  required LocalApplicationService applications,
  required String moduleId,
  required RecordScope scope,
  required Iterable<FieldDefinition> fields,
  required Iterable<LocalExtensionRecord> records,
  required bool Function() isCurrent,
  Iterable<RuntimeReferenceKey> additionalReferences = const [],
}) async {
  final references = <RuntimeReferenceKey>{};
  for (final field in fields) {
    if (field.type != 'reference' || field.referenceTo == null) continue;
    for (final record in records) {
      if (record.readableFields != null &&
          !record.readableFields!.contains(field.name)) continue;
      final value = record.values[field.name];
      if (value is String && value.isNotEmpty && references.length < 200) {
        references.add((
          field.referenceModuleId ?? moduleId,
          field.referenceTo!,
          value,
        ));
      }
    }
  }
  for (final reference in additionalReferences) {
    if (references.length >= 200) break;
    references.add(reference);
  }
  final labels = <RuntimeReferenceKey, String>{};
  for (final key in references) {
    if (!isCurrent()) return const {};
    try {
      final target = await applications.getRecord(
        moduleId: key.$1,
        docTypeName: key.$2,
        recordId: key.$3,
        scope: scope,
      );
      if (!isCurrent()) return const {};
      if (target != null) {
        final label = runtimeRecordTitle(target);
        if (label != null) labels[key] = label;
      }
    } on Object {
      // An inaccessible, missing, or invalid target has the same presentation.
    }
  }
  return isCurrent() ? Map.unmodifiable(labels) : const {};
}

String runtimeReferenceDisplayValue(
  BuildContext context,
  FieldDefinition field,
  Object? value, {
  required String moduleId,
  required Map<RuntimeReferenceKey, String> labels,
}) {
  if (field.type != 'reference' || value == null || value == '') {
    return runtimeDisplayValue(context, field, value);
  }
  if (value is! String || field.referenceTo == null) {
    return context.ventioText('native.ui.report_value_unavailable');
  }
  return labels[(field.referenceModuleId ?? moduleId, field.referenceTo!, value)]
      ?? context.ventioText('native.ui.report_value_unavailable');
}

String runtimeDisplayValue(
  BuildContext context,
  FieldDefinition field,
  Object? value,
) {
  if (value == null || value == '') return '—';
  if (field.type == 'enum') {
    return runtimeEnumLabel(context, field, value.toString());
  }
  if (field.type == 'decimal' && value is num && value.isFinite &&
      field.precision != null) {
    final precision = field.precision!;
    if (precision >= 0 && precision <= 9) {
      try {
        final scaled = ExactDecimal.toScaledInteger(value, precision);
        final digits = scaled.abs().toString().padLeft(precision + 1, '0');
        final sign = scaled.isNegative ? '-' : '';
        if (precision == 0) return '$sign$digits';
        final split = digits.length - precision;
        return '$sign${digits.substring(0, split)}.${digits.substring(split)}';
      } on Object {
        // Do not silently round an invalid stored value.
      }
    }
  }
  return value.toString();
}

String? runtimeRecordTitle(LocalExtensionRecord record) {
  const preferredFields = [
    'display_name',
    'name',
    'title',
    'label',
    'product_name',
    'customer_name',
    'category_name',
    'employee_name',
    'code',
    'barcode',
  ];
  final entries = record.values.entries.indexed.where((entry) {
    final fieldName = entry.$2.key;
    return (record.readableFields == null ||
            record.readableFields!.contains(fieldName)) &&
        !const {'record_id', 'uuid', 'id'}.contains(fieldName) &&
        entry.$2.value is String &&
        (entry.$2.value as String).trim().isNotEmpty &&
        entry.$2.value != record.recordId &&
        !RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
        ).hasMatch((entry.$2.value as String).trim());
  }).toList();
  entries.sort((left, right) {
    final leftPriority = preferredFields.indexOf(left.$2.key);
    final rightPriority = preferredFields.indexOf(right.$2.key);
    final normalizedLeft = leftPriority < 0 ? preferredFields.length : leftPriority;
    final normalizedRight = rightPriority < 0
        ? preferredFields.length
        : rightPriority;
    final byPriority = normalizedLeft.compareTo(normalizedRight);
    return byPriority != 0 ? byPriority : left.$1.compareTo(right.$1);
  });
  return entries.isEmpty ? null : (entries.first.$2.value as String).trim();
}
