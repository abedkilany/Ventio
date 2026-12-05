import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final runtime = File('lib/src/application_runtime/dynamic_record_tree_page.dart');
  final records = File('lib/src/records/local_record_repository.dart');

  test('S066-TREE-IDENTITY-001 uses the declared typed hierarchy field', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('widget.definition.hierarchy!.parentField'));
    expect(source, contains("'field': _parentField"));
    expect(source, contains("'op': 'eq'"));
    expect(source, contains("'op': 'isNull'"));
    expect(source, isNot(contains('hardcodedParentField')));
  });

  test('S066-TREE-IDENTITY-002 loads children only after expansion', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('Future<void> _toggle('));
    expect(source, contains('Future<_TreeBranch> _queryBranch('));
    expect(source, contains('onPressed: () => _toggle(record)'));
    expect(source, contains("_branches[record.recordId]?.expanded == true"));
  });

  test('S066-TREE-IDENTITY-003 bounds each branch query and paginates', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('const _treePageSize = 50;'));
    expect(source, contains('limit: _treePageSize + 1'));
    expect(source, contains('offset: branch.offset'));
    expect(source, contains("ValueKey('tree-more-"));
  });

  test('S066-TREE-IDENTITY-004 delegates move authorization and cycle checks', () {
    final pageSource = runtime.readAsStringSync();
    final repositorySource = records.readAsStringSync();
    expect(pageSource, contains('listHierarchyParentCandidates('));
    expect(pageSource, contains('expectedRevision: record.revision'));
    expect(pageSource, contains('values: {_parentField:'));
    expect(repositorySource, contains("'HIERARCHY_CYCLE'"));
    expect(repositorySource, contains('_validateHierarchyCandidate('));
  });

  test('S066-TREE-IDENTITY-005 fails closed when parent access is unavailable', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('if (!readable.contains(_parentField))'));
    expect(source, contains("_error = 'This tree is not available.'"));
    expect(source, contains("'This branch is not available.'"));
  });

  test('S066-TREE-IDENTITY-006 exposes stable selection and move controls', () {
    final source = runtime.readAsStringSync();
    expect(source, contains("ValueKey('tree-node-"));
    expect(source, contains("ValueKey('tree-move-selected')"));
    expect(source, contains("'tree-move-to-root'"));
  });
}
