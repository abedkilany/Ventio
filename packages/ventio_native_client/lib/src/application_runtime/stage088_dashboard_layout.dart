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
    this.version = stage088DashboardLayoutVersion,
  }) : cards = List.unmodifiable(cards);

  final String id;
  final String title;
  final int version;
  final List<Stage088DashboardCardLayout> cards;

  bool get isValid =>
      _isId(id) &&
      title.trim().isNotEmpty &&
      title.length <= 120 &&
      version == stage088DashboardLayoutVersion &&
      cards.isNotEmpty &&
      cards.length <= stage088DashboardMaxCards &&
      cards.every((card) => card.isValid) &&
      cards.map((card) => card.id).toSet().length == cards.length &&
      _hasNoOverlap(cards);

  Map<String, Object?> toJson() => {
        'version': version,
        'id': id,
        'title': title,
        'cards': cards.map((card) => card.toJson()).toList(growable: false),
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
    _onlyKeys(json, const {'version', 'id', 'title', 'cards'});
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
        Stage088DashboardCardLayout.fromJson(
          Map<String, Object?>.from(raw),
        ),
      );
    }
    final result = Stage088DashboardLayout(
      id: _requiredString(json, 'id'),
      title: _requiredString(json, 'title'),
      version: _requiredInt(json, 'version'),
      cards: parsedCards,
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

bool _isId(String value) =>
    RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(value);

bool _hasNoOverlap(List<Stage088DashboardCardLayout> cards) {
  for (var leftIndex = 0; leftIndex < cards.length; leftIndex++) {
    final left = cards[leftIndex];
    for (var rightIndex = leftIndex + 1;
        rightIndex < cards.length;
        rightIndex++) {
      final right = cards[rightIndex];
      final columnsOverlap =
          left.column < right.column + right.columnSpan &&
              right.column < left.column + left.columnSpan;
      final rowsOverlap = left.row < right.row + right.rowSpan &&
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
