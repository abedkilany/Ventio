const _relationshipIdPattern = r'^[A-Za-z][A-Za-z0-9_]{0,63}$';

class LocalRelationshipDefinition {
  const LocalRelationshipDefinition({
    required this.id,
    required this.name,
    required this.targetDocType,
    required this.cardinality,
    required this.onDelete,
  });

  final String id;
  final String name;
  final String targetDocType;
  final String cardinality;
  final String onDelete;

  factory LocalRelationshipDefinition.fromJson(Map<String, dynamic> json) {
    const keys = {'id', 'name', 'targetDocType', 'cardinality', 'onDelete'};
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        !json.keys.toSet().containsAll(keys)) {
      throw const FormatException('Relationship declaration is malformed.');
    }
    final id = json['id'];
    final name = json['name'];
    final targetDocType = json['targetDocType'];
    final cardinality = json['cardinality'];
    final onDelete = json['onDelete'];
    if (id is! String ||
        !RegExp(_relationshipIdPattern).hasMatch(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 100 ||
        targetDocType is! String ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,79}$').hasMatch(targetDocType) ||
        !const {'oneToOne', 'oneToMany', 'manyToMany'}.contains(cardinality) ||
        !const {'restrict', 'cascade'}.contains(onDelete)) {
      throw const FormatException('Relationship declaration is invalid.');
    }
    return LocalRelationshipDefinition(
      id: id,
      name: name.trim(),
      targetDocType: targetDocType,
      cardinality: cardinality as String,
      onDelete: onDelete as String,
    );
  }
}
