import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_builder/builder_studio_shell.dart'
    as studio_shell;
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart'
    as doctype_builder;
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart'
    as application_details;
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart'
    as legacy_studio;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_conflict_page.dart'
    as runtime_conflict;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart'
    as runtime_details;
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart'
    as runtime_form;

void main() {
  test('Builder screens remain available from the Studio import path', () {
    expect(legacy_studio.ExtensionStudioPage, studio_shell.ExtensionStudioPage);
    expect(legacy_studio.LocalSandboxPage, studio_shell.LocalSandboxPage);
    expect(
      legacy_studio.DocTypeBuilderPage,
      doctype_builder.DocTypeBuilderPage,
    );
    expect(
      legacy_studio.DynamicDocTypePage,
      doctype_builder.DynamicDocTypePage,
    );
    expect(
      legacy_studio.ExtensionDetailsPage,
      application_details.ExtensionDetailsPage,
    );
    expect(
      legacy_studio.LocalApplicationPreviewPage,
      application_details.LocalApplicationPreviewPage,
    );
  });

  test('Studio keeps the existing runtime page re-exports', () {
    expect(
      legacy_studio.DynamicRecordFormPage,
      runtime_form.DynamicRecordFormPage,
    );
    expect(
      legacy_studio.DynamicRecordDetailsPage,
      runtime_details.DynamicRecordDetailsPage,
    );
    expect(
      legacy_studio.DynamicRecordConflictPage,
      runtime_conflict.DynamicRecordConflictPage,
    );
  });
}
