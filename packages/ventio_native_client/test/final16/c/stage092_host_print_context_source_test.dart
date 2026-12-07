import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final pageSource =
      File('lib/src/application_runtime/dynamic_record_details_page.dart');

  test('S092 host print pins DocType across asynchronous authorization', () {
    final source = pageSource.readAsStringSync();
    final captureStart = source.indexOf('Future<void> _printRecord(');
    final callbackStart = source.indexOf(
      'Future<void> reauthorizeHostPrint() async {',
      captureStart,
    );
    final callbackEnd = source.indexOf(
      '// Recheck after rendering',
      callbackStart,
    );
    expect(captureStart, greaterThanOrEqualTo(0));
    expect(callbackStart, greaterThan(captureStart));
    expect(callbackEnd, greaterThan(callbackStart));

    final printFlow = source.substring(captureStart, callbackEnd);
    final callback = source.substring(callbackStart, callbackEnd);
    expect(printFlow, contains('final docType = widget.definition;'));
    expect(printFlow, contains('final docTypeName = docType.name;'));
    expect(callback, contains('widget.definition.name != docTypeName'));
    expect(callback, contains('canonicalJson(widget.definition.toJson()) !='));
    expect(callback, contains('_record.docTypeName != docTypeName'));
    expect(callback, contains('docType: docTypeName,'));
    expect(callback, isNot(contains('docType: widget.definition.name')));
  });
}
