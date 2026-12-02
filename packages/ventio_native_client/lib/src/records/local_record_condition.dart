import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

/// Closed internal condition tree used only by the trusted local record query.
///
/// The wire-shaped input is parsed into immutable nodes before it reaches a
/// repository. This type is intentionally internal and is not exported from
/// the package barrel.
sealed class LocalRecordCondition {
  const LocalRecordCondition();

  static const int maxDepth = 8;
  static const int maxNodes = 128;
  static const int maxInValues = 100;
  static const int maxStringLiteralUtf8Bytes = 4096;
  static const int maxQueryTextCharacters = 256;
  static const int maxRawScopedCandidates = 10000;

  static const Set<String> _operators = {
    'eq',
    'ne',
    'contains',
    'startsWith',
    'gt',
    'gte',
    'lt',
    'lte',
    'in',
    'isNull',
    'notNull',
  };

  /// Parses the closed S052 JSON tree and rejects malformed or over-bound
  /// input with a generic error that does not include caller values.
  factory LocalRecordCondition.parse(Object? source) {
    var nodeCount = 0;

    LocalRecordCondition parseNode(Object? node, int depth) {
      nodeCount++;
      if (nodeCount > maxNodes || depth > maxDepth) {
        throw _invalidCondition();
      }
      final map = _stringKeyedMap(node);
      final op = map['op'];
      if (op is! String) throw _invalidCondition();

      if (op == 'and' || op == 'or') {
        if (!_hasExactKeys(map, const {'op', 'children'})) {
          throw _invalidCondition();
        }
        final rawChildren = map['children'];
        if (rawChildren is! List || rawChildren.isEmpty) {
          throw _invalidCondition();
        }
        final children = <LocalRecordCondition>[
          for (final child in rawChildren) parseNode(child, depth + 1),
        ];
        return _ConditionGroup(op, List.unmodifiable(children));
      }

      if (!_operators.contains(op)) throw _invalidCondition();
      final isNullTest = op == 'isNull' || op == 'notNull';
      if (isNullTest) {
        if (!_hasExactKeys(map, const {'op', 'field'})) {
          throw _invalidCondition();
        }
      } else if (!_hasExactKeys(map, const {'op', 'field', 'value'})) {
        throw _invalidCondition();
      }

      final field = map['field'];
      if (field is! String ||
          field.length > 80 ||
          !RegExp(r'^[a-z][A-Za-z0-9_]*$').hasMatch(field)) {
        throw _invalidCondition();
      }

      Object? value;
      if (!isNullTest) {
        final rawValue = map['value'];
        if (op == 'in') {
          if (rawValue is! List ||
              rawValue.isEmpty ||
              rawValue.length > maxInValues) {
            throw _invalidCondition();
          }
          value = List<Object?>.unmodifiable(
            rawValue.map(_parseScalarLiteral),
          );
        } else {
          value = _parseScalarLiteral(rawValue);
        }
        if ((op == 'contains' || op == 'startsWith') &&
            value is String &&
            value.isEmpty) {
          throw _invalidCondition();
        }
      }
      return _ConditionLeaf(op, field, value);
    }

    return parseNode(source, 1);
  }

  /// All literal field references, including those in nonmatching branches.
  Set<String> get referencedFields {
    final fields = <String>{};
    void visit(LocalRecordCondition node) {
      if (node is _ConditionGroup) {
        for (final child in node.children) {
          visit(child);
        }
      } else {
        fields.add((node as _ConditionLeaf).field);
      }
    }

    visit(this);
    return Set<String>.unmodifiable(fields);
  }

  /// Validates declared fields and typed operator/value compatibility before
  /// the repository reads any record rows. Returns every referenced field.
  Set<String> validateForDocType(DocTypeDefinition definition) {
    final fields = <String>{};
    void visit(LocalRecordCondition node) {
      if (node is _ConditionGroup) {
        for (final child in node.children) {
          visit(child);
        }
        return;
      }
      final leaf = node as _ConditionLeaf;
      final matches = definition.fields.where(
        (field) => field.name == leaf.field,
      );
      if (matches.length != 1) throw _invalidCondition();
      final field = matches.single;
      if (field.type == 'table' || field.childDocType != null) {
        throw _invalidCondition();
      }
      final allowed = switch (field.type) {
        'text' || 'long_text' => const {
          'eq',
          'ne',
          'contains',
          'startsWith',
          'isNull',
          'notNull',
        },
        'integer' || 'decimal' || 'date' || 'datetime' => const {
          'eq',
          'ne',
          'gt',
          'gte',
          'lt',
          'lte',
          'in',
          'isNull',
          'notNull',
        },
        'boolean' || 'enum' || 'reference' => const {
          'eq',
          'ne',
          'in',
          'isNull',
          'notNull',
        },
        _ => const <String>{},
      };
      if (!allowed.contains(leaf.operator)) throw _invalidCondition();

      if (leaf.operator != 'isNull' && leaf.operator != 'notNull') {
        final operands = leaf.operator == 'in'
            ? leaf.value as List<Object?>
            : <Object?>[leaf.value];
        for (final operand in operands) {
          _validateOperand(field, operand);
        }
      }
      fields.add(leaf.field);
    }

    visit(this);
    return Set<String>.unmodifiable(fields);
  }

  /// Evaluates only a tree that has passed [validateForDocType]. Missing and
  /// explicit-null values share the L-025 null semantics.
  bool matches(Map<String, dynamic> values, DocTypeDefinition definition) {
    if (this is _ConditionGroup) {
      final group = this as _ConditionGroup;
      if (group.operator == 'and') {
        return group.children.every(
          (child) => child.matches(values, definition),
        );
      }
      return group.children.any(
        (child) => child.matches(values, definition),
      );
    }

    final leaf = this as _ConditionLeaf;
    final value = values[leaf.field];
    if (leaf.operator == 'isNull') return value == null;
    if (leaf.operator == 'notNull') return value != null;

    final field = definition.fields.singleWhere(
      (candidate) => candidate.name == leaf.field,
    );
    if (field.validate(value) != null) return false;
    if (leaf.operator == 'in') {
      final choices = leaf.value as List<Object?>;
      return value != null && choices.any(
        (choice) => _valuesEqual(field, value, choice),
      );
    }
    if (value == null) return false;

    switch (leaf.operator) {
      case 'eq':
        return _valuesEqual(field, value, leaf.value);
      case 'ne':
        return !_valuesEqual(field, value, leaf.value);
      case 'contains':
        if (value is! String) return false;
        return value.toLowerCase().contains(
          (leaf.value! as String).toLowerCase(),
        );
      case 'startsWith':
        if (value is! String) return false;
        return value.toLowerCase().startsWith(
          (leaf.value! as String).toLowerCase(),
        );
      case 'gt':
        final comparison = _compare(field, value, leaf.value!);
        return comparison != null && comparison > 0;
      case 'gte':
        final comparison = _compare(field, value, leaf.value!);
        return comparison != null && comparison >= 0;
      case 'lt':
        final comparison = _compare(field, value, leaf.value!);
        return comparison != null && comparison < 0;
      case 'lte':
        final comparison = _compare(field, value, leaf.value!);
        return comparison != null && comparison <= 0;
      default:
        throw StateError('A validated S052 condition has an unknown operator.');
    }
  }
}

final class _ConditionGroup extends LocalRecordCondition {
  const _ConditionGroup(this.operator, this.children);

  final String operator;
  final List<LocalRecordCondition> children;
}

final class _ConditionLeaf extends LocalRecordCondition {
  const _ConditionLeaf(this.operator, this.field, this.value);

  final String operator;
  final String field;
  final Object? value;
}

Map<String, Object?> _stringKeyedMap(Object? value) {
  if (value is! Map) throw _invalidCondition();
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    if (entry.key is! String) throw _invalidCondition();
    result[entry.key as String] = entry.value;
  }
  return result;
}

bool _hasExactKeys(Map<String, Object?> value, Set<String> expected) =>
    value.length == expected.length && value.keys.toSet().containsAll(expected);

Object _parseScalarLiteral(Object? value) {
  if (value is String) {
    if (value.length > LocalRecordCondition.maxStringLiteralUtf8Bytes ||
        utf8.encode(value).length >
        LocalRecordCondition.maxStringLiteralUtf8Bytes) {
      throw _invalidCondition();
    }
    return value;
  }
  if (value is bool) return value;
  if (value is int) return value;
  if (value is double && value.isFinite) return value;
  throw _invalidCondition();
}

void _validateOperand(FieldDefinition field, Object? value) {
  final valid = switch (field.type) {
    'text' || 'long_text' => value is String,
    'integer' => value is int,
    'decimal' => value is num && value.isFinite,
    'date' => value is String && _parseDate(value) != null,
    'datetime' => value is String && _parseDateTime(value) != null,
    'boolean' => value is bool,
    'enum' => value is String && field.enumValues.contains(value),
    'reference' => value is String && value.isNotEmpty,
    _ => false,
  };
  if (!valid) throw _invalidCondition();
  if (field.type == 'decimal' && value is num && field.precision != null) {
    try {
      ExactDecimal.toScaledInteger(value, field.precision!);
    } on FormatException {
      throw _invalidCondition();
    }
  }
}

bool _valuesEqual(FieldDefinition field, Object left, Object? right) {
  if (right == null) return false;
  switch (field.type) {
    case 'decimal':
      if (left is! num || right is! num) return false;
      return _compareDecimals(left, right, field) == 0;
    case 'integer':
      return left is int && right is int && left == right;
    case 'date':
      final leftDate = left is String ? _parseDate(left) : null;
      final rightDate = right is String ? _parseDate(right) : null;
      return leftDate != null &&
          rightDate != null &&
          leftDate.compareTo(rightDate) == 0;
    case 'datetime':
      final leftDate = left is String ? _parseDateTime(left) : null;
      final rightDate = right is String ? _parseDateTime(right) : null;
      return leftDate != null &&
          rightDate != null &&
          leftDate.compareTo(rightDate) == 0;
    default:
      return left == right;
  }
}

int? _compare(FieldDefinition field, Object left, Object right) {
  switch (field.type) {
    case 'integer':
      if (left is! int || right is! int) return null;
      return left.compareTo(right);
    case 'decimal':
      if (left is! num || right is! num) return null;
      return _compareDecimals(left, right, field);
    case 'date':
      final leftDate = left is String ? _parseDate(left) : null;
      final rightDate = right is String ? _parseDate(right) : null;
      if (leftDate == null || rightDate == null) return null;
      return leftDate.compareTo(rightDate);
    case 'datetime':
      final leftDate = left is String ? _parseDateTime(left) : null;
      final rightDate = right is String ? _parseDateTime(right) : null;
      if (leftDate == null || rightDate == null) return null;
      return leftDate.compareTo(rightDate);
    default:
      throw StateError('The field type does not support ordered comparison.');
  }
}

int _compareDecimals(num left, num right, FieldDefinition field) {
  final scale = field.precision;
  if (scale != null) {
    return ExactDecimal.toScaledInteger(left, scale).compareTo(
      ExactDecimal.toScaledInteger(right, scale),
    );
  }
  final leftParts = _decimalParts(left);
  final rightParts = _decimalParts(right);
  final commonScale = leftParts.$2 > rightParts.$2
      ? leftParts.$2
      : rightParts.$2;
  final leftScaled = leftParts.$1 *
      BigInt.from(10).pow(commonScale - leftParts.$2);
  final rightScaled =
      rightParts.$1 * BigInt.from(10).pow(commonScale - rightParts.$2);
  return leftScaled.compareTo(rightScaled);
}

(BigInt, int) _decimalParts(num value) {
  final source = value.toString().toLowerCase();
  final match = RegExp(
    r'^([+-]?)(\d+)(?:\.(\d*))?(?:e([+-]?\d+))?$',
  ).firstMatch(source);
  if (match == null) throw _invalidCondition();
  final fraction = match.group(3) ?? '';
  final exponent = int.parse(match.group(4) ?? '0');
  final digits = '${match.group(2)}$fraction';
  var scale = fraction.length - exponent;
  var coefficient = BigInt.parse(digits);
  if (match.group(1) == '-') coefficient = -coefficient;
  if (scale < 0) {
    coefficient *= BigInt.from(10).pow(-scale);
    scale = 0;
  }
  while (scale > 0 && coefficient.remainder(BigInt.from(10)) == BigInt.zero) {
    coefficient ~/= BigInt.from(10);
    scale--;
  }
  return (coefficient, scale);
}

DateTime? _parseDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final parsed = DateTime.tryParse(value);
  if (parsed == null || parsed.toIso8601String().substring(0, 10) != value) {
    return null;
  }
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}

final class _Instant implements Comparable<_Instant> {
  const _Instant(this.utcWholeSecond, this.fraction);

  final DateTime utcWholeSecond;
  final String fraction;

  @override
  int compareTo(_Instant other) {
    final wholeSecondOrder = utcWholeSecond.compareTo(other.utcWholeSecond);
    if (wholeSecondOrder != 0) return wholeSecondOrder;
    final width = fraction.length > other.fraction.length
        ? fraction.length
        : other.fraction.length;
    return fraction.padRight(width, '0').compareTo(
      other.fraction.padRight(width, '0'),
    );
  }
}

_Instant? _parseDateTime(String value) {
  final match = RegExp(
    r'^(\d{4}-\d{2}-\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?(Z|[+-]\d{2}:\d{2})$',
  ).firstMatch(value);
  if (match == null || _parseDate(match.group(1)!) == null) return null;
  final hour = int.tryParse(match.group(2)!);
  final minute = int.tryParse(match.group(3)!);
  final second = int.tryParse(match.group(4) ?? '0');
  if (hour == null ||
      hour > 23 ||
      minute == null ||
      minute > 59 ||
      second == null ||
      second > 59) {
    return null;
  }
  final offset = match.group(6)!;
  if (offset != 'Z') {
    final offsetHour = int.tryParse(offset.substring(1, 3));
    final offsetMinute = int.tryParse(offset.substring(4, 6));
    if (offsetHour == null ||
        offsetHour > 23 ||
        offsetMinute == null ||
        offsetMinute > 59) {
      return null;
    }
  }
  final seconds = match.group(4) ?? '00';
  final wholeSecond = DateTime.tryParse(
    '${match.group(1)}T${match.group(2)}:${match.group(3)}:$seconds$offset',
  );
  if (wholeSecond == null) return null;
  return _Instant(wholeSecond.toUtc(), match.group(5) ?? '');
}

ArgumentError _invalidCondition() =>
    ArgumentError('The record query condition is invalid.');
