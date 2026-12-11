import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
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

String runtimeRecordTitle(LocalExtensionRecord record) {
  final first = record.values.values.firstWhere(
    (value) => value != null && value.toString().isNotEmpty,
    orElse: () => record.recordId,
  );
  return first.toString();
}
