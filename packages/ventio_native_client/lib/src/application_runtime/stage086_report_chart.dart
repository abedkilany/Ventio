import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

import '../application_manager/local_extension_store.dart' show RecordScope;
import '../platform/applications/local_application_service.dart';
import 'runtime_presentation_support.dart';

const int stage086MaximumChartPoints = 100;
const int _maximumChartIdLength = 64;

enum Stage086ChartType { bar, line, pie }

enum Stage086ChartStatus { ready, empty, invalid }

/// Portable chart configuration. A chart selects one declared aggregate from
/// a grouped S083 report; it cannot supply a query, field path, or expression.
class Stage086ReportChartDefinition {
  Stage086ReportChartDefinition({
    required this.id,
    required this.moduleId,
    required this.packageVersion,
    required this.reportId,
    required this.aggregateId,
    required this.title,
    required this.type,
    this.xAxisLabel,
    this.yAxisLabel,
    this.maximumPoints = stage086MaximumChartPoints,
  });

  final String id;
  final String moduleId;
  final String packageVersion;
  final String reportId;
  final String aggregateId;
  final String title;
  final Stage086ChartType type;
  final String? xAxisLabel;
  final String? yAxisLabel;
  final int maximumPoints;

  /// Resolves only a chart declared by an installed extension report. Callers
  /// should load [bundle] through the trusted local extension store.
  static Stage086ReportChartDefinition? fromInstalledMetadata({
    required ExtensionBundle bundle,
    required String reportId,
    required String chartId,
  }) {
    final reports = bundle.reports.where((report) => report.id == reportId);
    if (reports.length != 1 || reports.single.moduleId != bundle.moduleId) {
      return null;
    }
    final report = reports.single;
    final charts = report.charts.where((chart) => chart.id == chartId);
    if (charts.length != 1) return null;
    final chart = charts.single;
    final title = bundle.englishCatalog[chart.titleKey];
    final type = Stage086ChartType.values.where(
      (value) => value.name == chart.type,
    );
    if (title == null || type.length != 1) return null;
    final aggregateLabel =
        report.aggregates
            .where((aggregate) => aggregate.id == chart.aggregateId)
            .map((aggregate) => aggregate.label)
            .firstOrNull ??
        report.calculatedColumns
            .where((column) => column.id == chart.aggregateId)
            .map((column) => column.label)
            .firstOrNull;
    final configuredYAxisLabel = chart.yAxisLabel;
    return Stage086ReportChartDefinition(
      id: chart.id,
      moduleId: bundle.moduleId,
      packageVersion: bundle.version,
      reportId: report.id,
      aggregateId: chart.aggregateId,
      title: title,
      type: type.single,
      xAxisLabel: chart.xAxisLabel,
      yAxisLabel:
          configuredYAxisLabel == null ||
              configuredYAxisLabel == chart.aggregateId
          ? aggregateLabel ?? 'Value'
          : configuredYAxisLabel,
      maximumPoints: chart.maximumPoints,
    );
  }

  bool get isValid =>
      _validId(id) &&
      RegExp(r'^[a-z][a-z0-9_.-]{0,127}$').hasMatch(moduleId) &&
      packageVersion.trim().isNotEmpty &&
      packageVersion.length <= 64 &&
      _validId(reportId) &&
      _validId(aggregateId) &&
      title.trim().isNotEmpty &&
      title.length <= 120 &&
      (xAxisLabel == null || xAxisLabel!.length <= 80) &&
      (yAxisLabel == null || yAxisLabel!.length <= 80) &&
      maximumPoints > 0 &&
      maximumPoints <= stage086MaximumChartPoints;

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'moduleId': moduleId,
    'packageVersion': packageVersion,
    'reportId': reportId,
    'aggregateId': aggregateId,
    'title': title,
    'type': type.name,
    if (xAxisLabel != null) 'xAxisLabel': xAxisLabel,
    if (yAxisLabel != null) 'yAxisLabel': yAxisLabel,
    'maximumPoints': maximumPoints,
  };

  String encode() => jsonEncode(toJson());

  static Stage086ReportChartDefinition? tryDecode(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic> ||
          decoded['schemaVersion'] is! int ||
          decoded['schemaVersion'] != 1 ||
          decoded.keys.any(
            (key) => !const {
              'schemaVersion',
              'id',
              'moduleId',
              'packageVersion',
              'reportId',
              'aggregateId',
              'title',
              'type',
              'xAxisLabel',
              'yAxisLabel',
              'maximumPoints',
            }.contains(key),
          )) {
        return null;
      }
      final type = Stage086ChartType.values.where(
        (value) => value.name == decoded['type'],
      );
      if (type.length != 1 ||
          decoded['maximumPoints'] is! int ||
          decoded['id'] is! String ||
          decoded['moduleId'] is! String ||
          decoded['packageVersion'] is! String ||
          decoded['reportId'] is! String ||
          decoded['aggregateId'] is! String ||
          decoded['title'] is! String ||
          (decoded['xAxisLabel'] != null && decoded['xAxisLabel'] is! String) ||
          (decoded['yAxisLabel'] != null && decoded['yAxisLabel'] is! String)) {
        return null;
      }
      final result = Stage086ReportChartDefinition(
        id: decoded['id'] as String,
        moduleId: decoded['moduleId'] as String,
        packageVersion: decoded['packageVersion'] as String,
        reportId: decoded['reportId'] as String,
        aggregateId: decoded['aggregateId'] as String,
        title: decoded['title'] as String,
        type: type.single,
        xAxisLabel: decoded['xAxisLabel'] as String?,
        yAxisLabel: decoded['yAxisLabel'] as String?,
        maximumPoints: decoded['maximumPoints'] as int,
      );
      return result.isValid ? result : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}

bool _validId(String value) =>
    value.length <= _maximumChartIdLength &&
    RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(value);

class Stage086ChartPoint {
  const Stage086ChartPoint({
    required this.label,
    required this.value,
    required this.sourceValue,
  });

  final String label;

  /// Double used only for local rendering; the exact canonical source is kept
  /// for labels, audits and downstream consumers.
  final double value;
  final Object sourceValue;
}

/// Per-result reference labels resolved through the normal authorized
/// application service. No raw reference IDs are ever rendered as labels.
class Stage086ReferenceLabels {
  Stage086ReferenceLabels._(this.result, Map<String, String> labels)
    : labels = Map.unmodifiable(labels);

  final LocalSampleReportResult result;
  final Map<String, String> labels;

  static Future<Stage086ReferenceLabels?> load({
    required LocalApplicationService applications,
    required ExtensionBundle bundle,
    required LocalSampleReportResult result,
    required RecordScope scope,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() ||
        result.moduleId != bundle.moduleId ||
        result.packageVersion != bundle.version) {
      throw const FormatException('The chart context changed.');
    }
    final reports = bundle.reports.where((item) => item.id == result.reportId);
    if (reports.length != 1) return null;
    final report = reports.single;
    if (report.groupBy == null) return null;
    final sources = bundle.docTypes.where(
      (item) => item.name == report.docType,
    );
    if (sources.length != 1) return null;
    final fields = sources.single.fields.where(
      (item) => item.name == report.groupBy,
    );
    if (fields.length != 1) return null;
    final field = fields.single;
    if (field.type != 'reference') return null;
    final target = field.referenceTo;
    if (target == null || result.groups.length > stage086MaximumChartPoints) {
      return null;
    }
    await applications.requireReadableReportFields(
      moduleId: bundle.moduleId,
      docTypeName: report.docType,
      requiredFields: [field.name],
    );
    if (!isCurrent()) throw const FormatException('The chart context changed.');
    final targetModule = field.referenceModuleId ?? bundle.moduleId;
    final references = <RuntimeReferenceKey>{
      for (final group in result.groups)
        if (group.key case final String id)
          if (id.isNotEmpty) (targetModule, target, id),
    };
    final resolved = await loadRuntimeReferenceLabels(
      applications: applications,
      moduleId: bundle.moduleId,
      scope: scope,
      fields: const [],
      records: const [],
      isCurrent: isCurrent,
      additionalReferences: references,
    );
    if (!isCurrent()) throw const FormatException('The chart context changed.');
    return Stage086ReferenceLabels._(result, {
      for (final entry in resolved.entries) entry.key.$3: entry.value,
    });
  }
}

class Stage086ChartProjection {
  Stage086ChartProjection._({
    required this.status,
    required this.points,
    this.message,
  });

  final Stage086ChartStatus status;
  final List<Stage086ChartPoint> points;
  final String? message;

  /// Projects only an S083 result obtained through the authorized local report
  /// service; this adapter never queries records or expands field access.
  static Stage086ChartProjection project({
    required ExtensionBundle bundle,
    required Stage086ReportChartDefinition definition,
    required LocalSampleReportResult result,
    Stage086ReferenceLabels? referenceLabels,
  }) {
    final installedDefinition =
        Stage086ReportChartDefinition.fromInstalledMetadata(
          bundle: bundle,
          reportId: definition.reportId,
          chartId: definition.id,
        );
    if (installedDefinition == null ||
        canonicalJson(installedDefinition.toJson()) !=
            canonicalJson(definition.toJson()) ||
        !definition.isValid ||
        result.moduleId != definition.moduleId ||
        result.packageVersion != definition.packageVersion ||
        result.reportId != definition.reportId) {
      return Stage086ChartProjection._(
        status: Stage086ChartStatus.invalid,
        points: const [],
        message: 'The chart binding is unavailable.',
      );
    }
    final report = bundle.reports.singleWhere(
      (item) => item.id == definition.reportId,
    );
    var referenceGroup = false;
    if (report.groupBy != null) {
      final source = bundle.docTypes.where(
        (item) => item.name == report.docType,
      );
      if (source.length != 1) {
        return Stage086ChartProjection._(
          status: Stage086ChartStatus.invalid,
          points: const [],
          message: 'Chart labels are unavailable under the current policy.',
        );
      }
      referenceGroup = source.single.fields.any(
        (field) => field.name == report.groupBy && field.type == 'reference',
      );
      if (referenceGroup &&
          (referenceLabels == null ||
              !identical(referenceLabels.result, result))) {
        return Stage086ChartProjection._(
          status: Stage086ChartStatus.invalid,
          points: const [],
          message: 'Chart labels are unavailable under the current policy.',
        );
      }
    }
    if (result.groups.isEmpty) {
      return Stage086ChartProjection._(
        status: Stage086ChartStatus.empty,
        points: const [],
        message: 'No chart data is available.',
      );
    }
    if (result.groups.length > definition.maximumPoints) {
      return Stage086ChartProjection._(
        status: Stage086ChartStatus.invalid,
        points: const [],
        message: 'The chart contains too many points.',
      );
    }
    final points = <Stage086ChartPoint>[];
    final labels = <String>{};
    final referenceKeys = <Object?>{};
    for (final group in result.groups) {
      final raw = group.aggregates[definition.aggregateId];
      String? label;
      if (referenceGroup) {
        final key = group.key;
        if (!referenceKeys.add(key)) {
          return Stage086ChartProjection._(
            status: Stage086ChartStatus.invalid,
            points: const [],
            message: 'The chart data is invalid.',
          );
        }
        if (key == null) {
          label = '(empty)';
        } else if (key is String) {
          label =
              _safeLabel(referenceLabels!.labels[key] ?? 'Unavailable') ??
              'Unavailable';
        }
        // Distinct IDs with identical readable names remain separate groups.
        // Never append raw IDs to disambiguate display categories.
        if (label != null) {
          final original = label;
          var suffix = 2;
          while (labels.contains(label)) {
            final prefix = original.length > 108
                ? original.substring(0, 108)
                : original;
            label = '$prefix (${suffix++})';
          }
        }
      } else {
        label = _safeLabel(group.key);
      }
      final value = _chartNumber(raw);
      if (raw == null || label == null || value == null || !labels.add(label)) {
        return Stage086ChartProjection._(
          status: Stage086ChartStatus.invalid,
          points: const [],
          message: 'The chart data is invalid.',
        );
      }
      if (definition.type == Stage086ChartType.pie && value < 0) {
        return Stage086ChartProjection._(
          status: Stage086ChartStatus.invalid,
          points: const [],
          message: 'Pie charts require non-negative values.',
        );
      }
      points.add(
        Stage086ChartPoint(label: label, value: value, sourceValue: raw),
      );
    }
    if (definition.type == Stage086ChartType.pie &&
        (points.length < 2 || points.every((point) => point.value == 0))) {
      return Stage086ChartProjection._(
        status: Stage086ChartStatus.invalid,
        points: const [],
        message:
            'Pie charts require at least two categories and a positive total.',
      );
    }
    return Stage086ChartProjection._(
      status: Stage086ChartStatus.ready,
      points: List.unmodifiable(points),
    );
  }
}

String? _safeLabel(Object? value) {
  if (value == null) return '(empty)';
  if (value is String) {
    final label = value.trim();
    return label.isEmpty || label.length > 120 ? null : label;
  }
  if (value is int || value is BigInt || value is bool) return value.toString();
  if (value is AggregateDecimal) {
    final negative = value.coefficient.isNegative;
    var digits = value.coefficient.abs().toString();
    if (value.scale == 0) return value.coefficient.toString();
    digits = digits.padLeft(value.scale + 1, '0');
    final split = digits.length - value.scale;
    final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
    final whole = digits.substring(0, split);
    return '${negative ? '-' : ''}$whole${fraction.isEmpty ? '' : '.$fraction'}';
  }
  return null;
}

double? _chartNumber(Object? raw) {
  if (raw is int) {
    if (raw.abs() > 9007199254740991) return null;
    return raw.toDouble();
  }
  if (raw is BigInt) {
    if (raw.abs() > BigInt.from(9007199254740991)) return null;
    return raw.toDouble();
  }
  if (raw is double) return raw.isFinite ? raw : null;
  if (raw is num) {
    final value = raw.toDouble();
    return value.isFinite ? value : null;
  }
  // S083 serializes AggregateDecimal values as canonical decimal strings.
  if (raw is String &&
      RegExp(r'^-?(?:0|[1-9][0-9]{0,15})(?:\.[0-9]{1,12})?$').hasMatch(raw)) {
    final unsigned = raw.startsWith('-') ? raw.substring(1) : raw;
    final whole = unsigned.split('.').first;
    if (BigInt.parse(whole) > BigInt.from(9007199254740991)) return null;
    final significantDigits = unsigned
        .replaceAll('.', '')
        .replaceFirst(RegExp(r'^0+'), '')
        .replaceFirst(RegExp(r'0+$'), '');
    if (significantDigits.length > 15) return null;
    final value = double.tryParse(raw);
    return value != null && value.isFinite ? value : null;
  }
  return null;
}

/// Responsive local chart surface consumed by dashboards and report screens.
Color _stage086PieColor(int index) =>
    HSLColor.fromAHSL(1, (index * 137.508) % 360, 0.62, 0.5).toColor();

class Stage086ReportChart extends StatelessWidget {
  const Stage086ReportChart({
    required this.bundle,
    required this.definition,
    required this.result,
    this.referenceLabels,
    super.key,
  });

  final ExtensionBundle bundle;
  final Stage086ReportChartDefinition definition;
  final LocalSampleReportResult result;
  final Stage086ReferenceLabels? referenceLabels;

  @override
  Widget build(BuildContext context) {
    final projection = Stage086ChartProjection.project(
      bundle: bundle,
      definition: definition,
      result: result,
      referenceLabels: referenceLabels,
    );
    if (projection.status != Stage086ChartStatus.ready) {
      return Semantics(
        label: definition.title,
        child: Center(child: Text(projection.message ?? 'Chart unavailable')),
      );
    }
    return Semantics(
      label: definition.title,
      value: projection.points
          .map((point) => '${point.label}: ${point.sourceValue}')
          .join(', '),
      child: SizedBox(
        width: double.infinity,
        height: 248,
        child: Column(
          children: [
            Text(
              definition.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Expanded(
              child: CustomPaint(
                key: const ValueKey('stage086-report-chart-surface'),
                painter: _Stage086ChartPainter(
                  type: definition.type,
                  points: projection.points,
                  color: Theme.of(context).colorScheme.primary,
                  surface: Theme.of(context).colorScheme.surface,
                  labelColor: Theme.of(context).colorScheme.onSurface,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: definition.type == Stage086ChartType.pie
                          ? const SizedBox.shrink()
                          : Text(
                              '${definition.xAxisLabel ?? 'Category'} · ${definition.yAxisLabel ?? definition.aggregateId}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                  ),
                ),
              ),
            ),
            if (definition.type == Stage086ChartType.pie)
              SizedBox(
                height: 24,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < projection.points.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 4,
                                backgroundColor: _stage086PieColor(i),
                              ),
                              const SizedBox(width: 4),
                              Text(projection.points[i].label),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Stage086ChartPainter extends CustomPainter {
  const _Stage086ChartPainter({
    required this.type,
    required this.points,
    required this.color,
    required this.surface,
    required this.labelColor,
  });

  final Stage086ChartType type;
  final List<Stage086ChartPoint> points;
  final Color color;
  final Color surface;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final bounds = Rect.fromLTRB(48, 12, size.width - 12, size.height - 48);
    if (bounds.width <= 0 || bounds.height <= 0) return;
    if (type == Stage086ChartType.pie) {
      _paintPie(canvas, bounds);
    } else {
      _paintCartesian(canvas, bounds);
    }
    _paintCategoryLabels(canvas, bounds);
  }

  void _paintCartesian(Canvas canvas, Rect bounds) {
    final rawMinimum = points
        .map((point) => point.value)
        .reduce((a, b) => a < b ? a : b);
    final rawMaximum = points
        .map((point) => point.value)
        .reduce((a, b) => a > b ? a : b);
    final minimum = rawMinimum < 0 ? rawMinimum : 0.0;
    final maximum = rawMaximum > 0 ? rawMaximum : 0.0;
    final span = maximum - minimum;
    for (var tick = 0; tick <= 4; tick++) {
      final fraction = tick / 4;
      final y = bounds.bottom - fraction * bounds.height;
      final value = minimum + fraction * span;
      canvas.drawLine(
        Offset(bounds.left, y),
        Offset(bounds.right, y),
        Paint()
          ..color = surface.withValues(alpha: tick == 0 ? 0.42 : 0.2)
          ..strokeWidth = 1,
      );
      final tickLabel = TextPainter(
        text: TextSpan(
          text: _stage086AxisValue(value),
          style: TextStyle(color: labelColor, fontSize: 9),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 40);
      tickLabel.paint(
        canvas,
        Offset(bounds.left - tickLabel.width - 5, y - tickLabel.height / 2),
      );
    }
    final baseline = rawMinimum < 0 && rawMaximum > 0
        ? bounds.top + maximum / span * bounds.height
        : rawMaximum < 0
        ? bounds.top
        : bounds.bottom;
    final step = bounds.width / points.length;
    final paint = Paint()..color = color;
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final normalized = span == 0
          ? (type == Stage086ChartType.bar && points[i].value == 0 ? 0.0 : 0.5)
          : (points[i].value - minimum) / span;
      final x = bounds.left + step * (i + 0.5);
      final y = bounds.bottom - normalized * bounds.height;
      if (type == Stage086ChartType.bar) {
        final top = y < baseline ? y : baseline;
        final height = (y - baseline).abs();
        canvas.drawRect(
          Rect.fromLTWH(x - step * 0.3, top, step * 0.6, height),
          paint,
        );
      } else {
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
        canvas.drawCircle(Offset(x, y), 3, paint);
      }
      final valueLabel =
          TextPainter(
            text: TextSpan(
              text: _stage086SourceValue(points[i].sourceValue),
              style: TextStyle(color: labelColor, fontSize: 9),
            ),
            maxLines: 1,
            ellipsis: '…',
            textDirection: TextDirection.ltr,
          )..layout(
            maxWidth: (step > 12 ? step * 1.4 : step) < bounds.width
                ? (step > 12 ? step * 1.4 : step)
                : bounds.width,
          );
      final labelY = type == Stage086ChartType.bar && points[i].value < 0
          ? (y + baseline) / 2 + 3
          : y - valueLabel.height - 3;
      valueLabel.paint(
        canvas,
        Offset(
          (x - valueLabel.width / 2)
              .clamp(bounds.left, bounds.right - valueLabel.width)
              .toDouble(),
          labelY.clamp(0, bounds.bottom - valueLabel.height).toDouble(),
        ),
      );
    }
    if (type == Stage086ChartType.line) canvas.drawPath(path, linePaint);
    canvas.drawLine(
      Offset(bounds.left, baseline),
      Offset(bounds.right, baseline),
      Paint()
        ..color = surface.withValues(alpha: 0.45)
        ..strokeWidth = 1,
    );
  }

  void _paintPie(Canvas canvas, Rect bounds) {
    final total = points.fold<double>(0, (sum, point) => sum + point.value);
    if (!total.isFinite || total <= 0) return;
    final rect = Rect.fromCenter(
      center: bounds.center,
      width: bounds.height < bounds.width ? bounds.height : bounds.width,
      height: bounds.height < bounds.width ? bounds.height : bounds.width,
    );
    var start = -1.5707963267948966;
    for (var i = 0; i < points.length; i++) {
      final sweep = points[i].value / total * 6.283185307179586;
      final paint = Paint()..color = _stage086PieColor(i);
      canvas.drawArc(rect, start, sweep, true, paint);
      start += sweep;
    }
  }

  void _paintCategoryLabels(Canvas canvas, Rect bounds) {
    if (type == Stage086ChartType.pie || points.isEmpty) return;
    final step = bounds.width / points.length;
    for (var i = 0; i < points.length; i++) {
      final label = points[i].label.length <= 12
          ? points[i].label
          : '${points[i].label.substring(0, 11)}…';
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: labelColor, fontSize: 10),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: step > 0 ? step : 0);
      painter.paint(
        canvas,
        Offset(
          bounds.left + step * i + (step - painter.width) / 2,
          bounds.bottom + 4,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_Stage086ChartPainter oldDelegate) =>
      oldDelegate.type != type ||
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.surface != surface ||
      oldDelegate.labelColor != labelColor;
}

String _stage086AxisValue(double value) {
  if (!value.isFinite) return '—';
  if (value.abs() >= 1000000 || (value != 0 && value.abs() < 0.001)) {
    return value.toStringAsExponential(1);
  }
  return value.toStringAsFixed(value.abs() < 10 ? 1 : 0);
}

String _stage086SourceValue(Object value) {
  if (value is AggregateDecimal) {
    return _stage086ExactDecimalText(value);
  }
  if (value is BigInt || value is int) return value.toString();
  if (value is double && value.isFinite) return _stage086AxisValue(value);
  if (value is String) return value;
  return '—';
}

String _stage086ExactDecimalText(AggregateDecimal value) {
  if (value.scale < 0 || value.scale > 9) return '—';
  final digits = value.coefficient.abs().toString().padLeft(
    value.scale + 1,
    '0',
  );
  final sign = value.coefficient.isNegative ? '-' : '';
  if (value.scale == 0) return '$sign$digits';
  final split = digits.length - value.scale;
  return '$sign${digits.substring(0, split)}.${digits.substring(split)}';
}
