import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../database/local_command_queue.dart';
import '../platform/localization/app_localization.dart';
import '../application_runtime/dynamic_record_command_support.dart'
    show queueDynamicRecordCommand;

const Map<String, IconData> builderGeneratedPageIcons = {
  'list': Icons.view_list_outlined,
  'folder': Icons.folder_outlined,
  'article': Icons.article_outlined,
  'location': Icons.place_outlined,
  'business': Icons.business_outlined,
  'tag': Icons.sell_outlined,
  'event': Icons.event_outlined,
  'checklist': Icons.checklist,
  'grid': Icons.grid_view_outlined,
  'inventory': Icons.inventory_2_outlined,
  'cart': Icons.shopping_cart_outlined,
  'payments': Icons.payments_outlined,
  'people': Icons.people_outline,
  'person': Icons.person_outline,
  'warehouse': Icons.warehouse_outlined,
  'truck': Icons.local_shipping_outlined,
  'chart': Icons.bar_chart,
  'analytics': Icons.analytics_outlined,
  'receipt': Icons.receipt_long_outlined,
  'restaurant': Icons.restaurant_menu,
  'health': Icons.health_and_safety_outlined,
  'school': Icons.school_outlined,
  'construction': Icons.construction,
  'settings': Icons.settings_outlined,
  'calendar': Icons.calendar_month_outlined,
  'clock': Icons.schedule,
  'support': Icons.support_agent,
  'store': Icons.storefront_outlined,
  'star': Icons.star_outline,
  'favorite': Icons.favorite_border,
  'mail': Icons.mail_outline,
  'phone': Icons.phone_outlined,
  'camera': Icons.photo_camera_outlined,
  'gift': Icons.card_giftcard,
  'work': Icons.work_outline,
  'bank': Icons.account_balance_outlined,
  'home': Icons.home_outlined,
  'lock': Icons.lock_outline,
  'devices': Icons.devices,
  'document': Icons.description_outlined,
  'qr': Icons.qr_code,
  'tools': Icons.build_outlined,
  'globe': Icons.language,
  'leaf': Icons.eco_outlined,
  'box': Icons.inbox_outlined,
};

IconData builderGeneratedPageIcon(String? id) =>
    builderGeneratedPageIcons[id] ?? builderGeneratedPageIcons['list']!;

String builderExtensionMessageKey(String moduleId, String message) {
  final namespace = moduleId.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    '_',
  );
  return 'extension.$namespace.module.$message';
}

String builderLocalDiagnosticsLabel(BuildContext context) => context
    .extensionMetadataText('native.ui.local_diagnostics', 'Local diagnostics');

Future<void> queueBuilderDynamicRecordCommand({
  required LocalCommandQueue? queue,
  required LocalExtensionStore store,
  required HostConnectionProfile? profile,
  required LocalExtensionRecord record,
  required String? moduleVersion,
  required DocTypeDefinition definition,
  required Map<String, dynamic> values,
}) => queueDynamicRecordCommand(
  queue: queue,
  store: store,
  profile: profile,
  record: record,
  moduleVersion: moduleVersion,
  definition: definition,
  values: values,
);
