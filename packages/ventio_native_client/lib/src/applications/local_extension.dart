import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

const localExtensionsTableName = 'local_extensions';

bool isValidLocalModuleId(String value) =>
    RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$').hasMatch(value);

enum ExtensionState {
  draft('DRAFT'),
  active('ACTIVE_LOCAL'),
  disabled('DISABLED_LOCAL');

  const ExtensionState(this.databaseValue);

  final String databaseValue;

  static ExtensionState fromDatabase(Object? value) =>
      ExtensionState.values.firstWhere(
        (state) => state.databaseValue == value,
        orElse: () => throw FormatException('Unknown extension state: $value'),
      );
}

class LocalExtension {
  const LocalExtension({
    required this.moduleId,
    required this.displayName,
    required this.description,
    required this.version,
    required this.dependencies,
    required this.reportDefinitions,
    required this.printFormatDefinitions,
    required this.state,
    required this.isInstalled,
    required this.updatedAtUtc,
  });

  final String moduleId;
  final String displayName;
  final String description;
  final String version;
  final Map<String, String> dependencies;
  final List<Map<String, dynamic>> reportDefinitions;
  final List<Map<String, dynamic>> printFormatDefinitions;
  final ExtensionState state;
  final bool isInstalled;
  final DateTime updatedAtUtc;

  /// Local metadata is never evidence of Host approval or shared installation.
  String get authorityState => 'LOCAL_ONLY';

  factory LocalExtension.fromRow(Map<String, Object?> row) {
    final rawDependencies = jsonDecode(row['dependencies_json']! as String);
    if (rawDependencies is! Map ||
        rawDependencies.keys.any((key) => key is! String) ||
        rawDependencies.values.any((value) => value is! String)) {
      throw const FormatException('Stored extension dependencies are invalid.');
    }
    final dependencies = <String, String>{};
    for (final entry in rawDependencies.entries) {
      final id = entry.key as String;
      final version = entry.value as String;
      if (!isValidLocalModuleId(id) || isReservedModuleId(id)) {
        throw const FormatException(
          'Stored extension dependency ID is invalid.',
        );
      }
      semverParts(version);
      dependencies[id] = version;
    }
    final rawReports = jsonDecode(row['reports_json'] as String? ?? '[]');
    if (rawReports is! List || rawReports.any((report) => report is! Map)) {
      throw const FormatException('Stored extension reports are invalid.');
    }
    final rawPrintFormats = jsonDecode(
      row['print_formats_json'] as String? ?? '[]',
    );
    if (rawPrintFormats is! List ||
        rawPrintFormats.any((format) => format is! Map)) {
      throw const FormatException(
        'Stored extension print formats are invalid.',
      );
    }
    return LocalExtension(
      moduleId: row['module_id']! as String,
      displayName: row['display_name']! as String,
      description: row['description']! as String,
      version: row['version']! as String,
      dependencies: Map.unmodifiable(dependencies),
      reportDefinitions: List.unmodifiable(
        rawReports.map((report) => Map<String, dynamic>.from(report as Map)),
      ),
      printFormatDefinitions: List.unmodifiable(
        rawPrintFormats.map(
          (format) => Map<String, dynamic>.from(format as Map),
        ),
      ),
      state: ExtensionState.fromDatabase(row['state']),
      isInstalled: row['installation_state'] != 'UNINSTALLED',
      updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String).toUtc(),
    );
  }
}

