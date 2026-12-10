import 'dart:convert';

/// Versioned, declarative dashboard layout metadata for S088.
///
/// Content definitions remain owned by their report, chart and KPI producers.
/// This contract stores only references and bounded presentation geometry; it
/// never contains executable expressions, data values, or authorization claims.
const stage088DashboardLayoutVersion = 1;
const stage088DashboardMaxCards = 24;
const stage088DashboardMaxColumns = 12;
const stage088DashboardMaxEncodedCharacters = 32768;

enum Stage088DashboardCardKind { report, chart, kpi }

class Stage088DashboardCardLayout {
  const Stage088DashboardCardLayout({
    required this.id,
    required this.kind,
    required this.componentId,
    required this.column,
    required this.row,
    required this.columnSpan,
    required this.rowSpan,
  });

  final String id;
  final Stage088DashboardCardKind kind;

  /// ID resolved by the owning report/chart/KPI producer at render time.
  final String componentId;
  final int column;
  final int row;
  final int columnSpan;
  final int rowSpan;

  bool get isValid =>
      _isId(id) &&
      _isId(componentId) &&
      column >= 0 &&
      row >= 0 &&
      column < stage088DashboardMaxColumns &&
      row <= 10000 &&
      columnSpan > 0 &&
      columnSpan <= stage088DashboardMaxColumns &&
      column + columnSpan <= stage088DashboardMaxColumns &&
      rowSpan > 0 &&
      rowSpan <= 100;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'componentId': componentId,
    'column': column,
    'row': row,
    'columnSpan': columnSpan,
    'rowSpan': rowSpan,
  };

  factory Stage088DashboardCardLayout.fromJson(Map<String, Object?> json) {
    _onlyKeys(json, const {
      'id',
      'kind',
      'componentId',
      'column',
      'row',
      'columnSpan',
      'rowSpan',
    });
    final kind = switch (json['kind']) {
      'report' => Stage088DashboardCardKind.report,
      'chart' => Stage088DashboardCardKind.chart,
      'kpi' => Stage088DashboardCardKind.kpi,
      _ => throw const FormatException('Unsupported dashboard card kind.'),
    };
    final card = Stage088DashboardCardLayout(
      id: _requiredString(json, 'id'),
      kind: kind,
      componentId: _requiredString(json, 'componentId'),
      column: _requiredInt(json, 'column'),
      row: _requiredInt(json, 'row'),
      columnSpan: _requiredInt(json, 'columnSpan'),
      rowSpan: _requiredInt(json, 'rowSpan'),
    );
    if (!card.isValid) {
      throw const FormatException('Invalid dashboard card layout.');
    }
    return card;
  }
}

/// The portable visual arrangement of dashboard components.
///
/// References are intentionally not treated as proof that a component exists
/// or is authorized. A host must resolve each reference and enforce access
/// against the current principal before displaying its data.
class Stage088DashboardLayout {
  Stage088DashboardLayout({
    required this.id,
    required this.title,
    required List<Stage088DashboardCardLayout> cards,
    List<Map<String, Object?>> filters = const [],
    List<Map<String, Object?>> filterBindings = const [],
    this.version = stage088DashboardLayoutVersion,
  }) : cards = List.unmodifiable(cards),
       filters = List.unmodifiable(
         filters.map(
           (filter) => Map<String, Object?>.unmodifiable({
             ...filter,
             if (filter['allowedValues'] is List)
               'allowedValues': List.unmodifiable(
                 (filter['allowedValues']! as List).cast<Object?>(),
               ),
           }),
         ),
       ),
       filterBindings = List.unmodifiable(
         filterBindings.map(
           (binding) => Map<String, Object?>.unmodifiable(binding),
         ),
       );

  final String id;
  final String title;
  final int version;
  final List<Stage088DashboardCardLayout> cards;
  final List<Map<String, Object?>> filters;
  final List<Map<String, Object?>> filterBindings;

  bool get isValid =>
      _isId(id) &&
      title.trim().isNotEmpty &&
      title.length <= 120 &&
      version == stage088DashboardLayoutVersion &&
      cards.isNotEmpty &&
      cards.length <= stage088DashboardMaxCards &&
      cards.every((card) => card.isValid) &&
      cards.map((card) => card.id).toSet().length == cards.length &&
      _hasNoOverlap(cards) &&
      _validFilters &&
      _validFilterBindings;

  bool get _validFilters {
    if (filters.length > 10) return false;
    final ids = <String>{};
    for (final filter in filters) {
      if (filter.keys.toSet().difference(const {
            'id',
            'label',
            'valueType',
            'initialValue',
            'allowedValues',
          }).isNotEmpty ||
          !_isId(filter['id'] is String ? filter['id']! as String : '') ||
          !ids.add(filter['id']! as String) ||
          filter['label'] is! String ||
          (filter['label']! as String).trim().isEmpty ||
          (filter['label']! as String).length > 120 ||
          (filter['valueType'] != null &&
              !_dashboardFilterTypes.contains(filter['valueType'])) ||
          !_isDashboardScalar(filter['initialValue'])) {
        return false;
      }
      final rawValues = filter['allowedValues'];
      if (rawValues is! List ||
          rawValues.isEmpty ||
          rawValues.length > 64 ||
          rawValues.any((value) => !_isDashboardScalar(value)) ||
          rawValues.toSet().length != rawValues.length ||
          !rawValues.contains(filter['initialValue']) ||
          !_matchesDeclaredDashboardType(filter['valueType'], rawValues)) {
        return false;
      }
    }
    return true;
  }

  bool get _validFilterBindings {
    if (filterBindings.length > 64) return false;
    final filterIds = filters
        .map((filter) => filter['id'])
        .whereType<String>()
        .toSet();
    final cardIds = cards.map((card) => card.id).toSet();
    final keys = <String>{};
    final targets = <String>{};
    final usedFilters = <String>{};
    for (final binding in filterBindings) {
      if (binding.keys.toSet().difference(const {
        'filterId',
        'cardId',
        'parameterId',
      }).isNotEmpty) {
        return false;
      }
      final filterId = binding['filterId'];
      final cardId = binding['cardId'];
      final parameterId = binding['parameterId'];
      if (filterId is! String ||
          cardId is! String ||
          parameterId is! String ||
          !filterIds.contains(filterId) ||
          !cardIds.contains(cardId) ||
          !_isId(parameterId) ||
          !keys.add('$filterId:$cardId') ||
          !targets.add('$cardId:$parameterId')) {
        return false;
      }
      usedFilters.add(filterId);
    }
    return usedFilters.containsAll(filterIds);
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'id': id,
    'title': title,
    'cards': cards.map((card) => card.toJson()).toList(growable: false),
    if (filters.isNotEmpty) 'filters': filters,
    if (filterBindings.isNotEmpty) 'filterBindings': filterBindings,
  };

  /// Stable package-transfer representation. Data and authorization decisions
  /// are deliberately absent; callers must resolve and authorize references
  /// again when importing or rendering.
  String encode() {
    if (!isValid) throw const FormatException('Invalid dashboard layout.');
    final encoded = jsonEncode(toJson());
    if (utf8.encode(encoded).length > stage088DashboardMaxEncodedCharacters) {
      throw const FormatException('Dashboard layout is too large.');
    }
    return encoded;
  }

  factory Stage088DashboardLayout.fromJson(Map<String, Object?> json) {
    _onlyKeys(json, const {
      'version',
      'id',
      'title',
      'cards',
      'filters',
      'filterBindings',
    });
    final rawCards = json['cards'];
    if (rawCards is! List || rawCards.length > stage088DashboardMaxCards) {
      throw const FormatException('Invalid dashboard cards.');
    }
    final parsedCards = <Stage088DashboardCardLayout>[];
    for (final raw in rawCards) {
      if (raw is! Map) {
        throw const FormatException('Invalid dashboard card.');
      }
      parsedCards.add(
        Stage088DashboardCardLayout.fromJson(Map<String, Object?>.from(raw)),
      );
    }
    List<Map<String, Object?>> readMaps(String key, int maximum) {
      final raw = json[key];
      if (raw == null) return const [];
      if (raw is! List || raw.length > maximum) {
        throw FormatException('Invalid dashboard $key.');
      }
      return raw
          .map((item) {
            if (item is! Map || item.keys.any((entry) => entry is! String)) {
              throw FormatException('Invalid dashboard $key item.');
            }
            return Map<String, Object?>.from(item);
          })
          .toList(growable: false);
    }

    final result = Stage088DashboardLayout(
      id: _requiredString(json, 'id'),
      title: _requiredString(json, 'title'),
      version: _requiredInt(json, 'version'),
      cards: parsedCards,
      filters: readMaps('filters', 10),
      filterBindings: readMaps('filterBindings', 64),
    );
    if (!result.isValid) {
      throw const FormatException('Invalid dashboard layout.');
    }
    return result;
  }

  static Stage088DashboardLayout decode(String encoded) {
    if (encoded.length > stage088DashboardMaxEncodedCharacters ||
        utf8.encode(encoded).length > stage088DashboardMaxEncodedCharacters) {
      throw const FormatException('Dashboard layout is too large.');
    }
    final raw = jsonDecode(encoded);
    if (raw is! Map) throw const FormatException('Invalid dashboard layout.');
    return Stage088DashboardLayout.fromJson(Map<String, Object?>.from(raw));
  }
}

bool _isDashboardScalar(Object? value) =>
    value is String ||
    value is bool ||
    value is int ||
    value is double && value.isFinite;

const _dashboardFilterTypes = {
  'text',
  'long_text',
  'enum',
  'integer',
  'decimal',
  'boolean',
  'date',
  'datetime',
};

bool _matchesDashboardType(String type, Object? value) => switch (type) {
  'text' || 'long_text' || 'enum' || 'date' || 'datetime' => value is String,
  'integer' => value is int,
  'decimal' => value is num && value.isFinite,
  'boolean' => value is bool,
  _ => false,
};

bool _matchesDeclaredDashboardType(Object? type, List<dynamic> values) {
  if (type == null) return true;
  if (type is! String) return false;
  return values.every((value) => _matchesDashboardType(type, value));
}

bool _isId(String value) => RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(value);

bool _hasNoOverlap(List<Stage088DashboardCardLayout> cards) {
  for (var leftIndex = 0; leftIndex < cards.length; leftIndex++) {
    final left = cards[leftIndex];
    for (
      var rightIndex = leftIndex + 1;
      rightIndex < cards.length;
      rightIndex++
    ) {
      final right = cards[rightIndex];
      final columnsOverlap =
          left.column < right.column + right.columnSpan &&
          right.column < left.column + left.columnSpan;
      final rowsOverlap =
          left.row < right.row + right.rowSpan &&
          right.row < left.row + left.rowSpan;
      if (columnsOverlap && rowsOverlap) return false;
    }
  }
  return true;
}

void _onlyKeys(Map<String, Object?> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    throw const FormatException('Unsupported dashboard property.');
  }
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('Invalid $key.');
  return value;
}

int _requiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) throw FormatException('Invalid $key.');
  return value;
}
