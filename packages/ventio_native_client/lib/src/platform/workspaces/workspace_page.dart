import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

import '../../database/app_database.dart';
import '../localization/app_localization.dart';
import '../../synchronization/command_id.dart';
import '../../application_manager/local_extension_store.dart';
import '../../application_manager/host_extension_packages.dart';
import '../../database/workspace_store.dart';
import '../../administration/platform_administration_page.dart';
import 'document_activity_page.dart';
import '../../host/host_operations_page.dart';
import '../../application_builder/extension_studio_page.dart'
    show DynamicRecordFormPage;
import '../../database/local_command_queue.dart';
import '../navigation/unified_workspace_shell.dart';
import '../appearance/ventio_theme.dart';

part 'parts/workspace_home.part.dart';
part 'parts/workspace_views.part.dart';
part 'parts/metadata_customization.part.dart';
part 'parts/data_import.part.dart';

/// Native workspace. Only definitions/preferences are available offline here;
/// business records and reports always come from an authorized Host request.
