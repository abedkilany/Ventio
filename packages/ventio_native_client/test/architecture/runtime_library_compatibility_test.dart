import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart'
    as studio;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_conflict_page.dart'
    as runtime_conflict;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart'
    as runtime_details;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart'
    as runtime_form;

void main() {
  test('Studio compatibility exports the standalone runtime page classes', () {
    expect(
      studio.DynamicRecordFormPage,
      same(runtime_form.DynamicRecordFormPage),
    );
    expect(
      studio.DynamicRecordDetailsPage,
      same(runtime_details.DynamicRecordDetailsPage),
    );
    expect(
      studio.DynamicRecordConflictPage,
      same(runtime_conflict.DynamicRecordConflictPage),
    );
  });
}
