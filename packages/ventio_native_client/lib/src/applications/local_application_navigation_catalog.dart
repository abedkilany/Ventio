import 'package:ventio_core/ventio_core.dart' show ExtensionBundle;

import '../application_manager/local_extension_store.dart';

/// A validated navigation target derived from an installed local package.
///
/// The route identity is stable across package versions and is never resolved
/// from caller supplied widget or executable metadata.
class LocalApplicationNavigationTarget {
  const LocalApplicationNavigationTarget({
    required this.moduleId,
    required this.moduleVersion,
    required this.moduleName,
    required this.docTypeName,
    required this.pageTitle,
    required this.pageTitleKey,
    required this.pageOrder,
    required this.pageIcon,
  });

  final String moduleId;
  final String moduleVersion;
  final String moduleName;
  final String docTypeName;
  final String pageTitle;
  final String pageTitleKey;
  final int pageOrder;
  final String pageIcon;

  String get routeId => routeIdFor(moduleId, docTypeName);

  static String routeIdFor(String moduleId, String docTypeName) =>
      '$moduleId::$docTypeName';
}

/// Unexported capability that binds a validated active navigation target to
/// the workspace scope supplied by the trusted application shell.
///
/// The private constructor prevents record callers from choosing a source
/// module, page, or scope when they create an operation service.
class LocalTrustedPageRouteContext {
  LocalTrustedPageRouteContext._({
    required this._store,
    required LocalApplicationNavigationTarget target,
    required this.scope,
  }) : moduleId = target.moduleId,
       docTypeName = target.docTypeName;

  final LocalExtensionStore _store;
  final String moduleId;
  final String docTypeName;
  final RecordScope scope;

  bool belongsTo(LocalExtensionStore store) => identical(_store, store);
}

/// Resolves the bounded package entry points against the current local store.
/// Each read derives its results from the current session and verifies the
/// installed package snapshot through [LocalExtensionStore.readInstalledBundle].
class LocalApplicationNavigationCatalog {
  const LocalApplicationNavigationCatalog(this._store);

  final LocalExtensionStore _store;

  Future<List<LocalApplicationNavigationTarget>> loadEntries() async {
    for (var attempt = 0; attempt < 2; attempt++) {
      await _authorizePageNavigation();
      final extensions = await _store.listExtensions();
      final targets = <LocalApplicationNavigationTarget>[];
      var changedDuringRead = false;
      for (final extension in extensions) {
        if (!extension.isInstalled ||
            extension.state != ExtensionState.active) {
          continue;
        }
        late final ExtensionBundle bundle;
        try {
          bundle = await _store.readInstalledBundle(extension.moduleId);
        } on ExtensionStoreException catch (error) {
          if (error.code != 'UNKNOWN_MODULE' &&
              error.code != 'LOCAL_NAVIGATION_TARGET_UNAVAILABLE') {
            rethrow;
          }
          final currentExtensions = await _store.listExtensions();
          final current = currentExtensions
              .where((item) => item.moduleId == extension.moduleId)
              .firstOrNull;
          if (current == null ||
              !current.isInstalled ||
              current.state != ExtensionState.active ||
              current.version != extension.version ||
              current.displayName != extension.displayName) {
            changedDuringRead = true;
            break;
          }
          rethrow;
        }
        if (bundle.moduleId != extension.moduleId ||
            bundle.version != extension.version) {
          // Retry the whole catalog once when the extension list and package
          // changed between reads. Publishing this partial snapshot would
          // spuriously revoke an otherwise current route.
          changedDuringRead = true;
          break;
        }
        final docTypes = {
          for (final docType in bundle.docTypes) docType.name: docType,
        };
        for (final entryPoint in bundle.manifest.entryPoints) {
          final docType = docTypes[entryPoint];
          if (docType == null || docType.moduleId != extension.moduleId) {
            continue;
          }
          targets.add(
            LocalApplicationNavigationTarget(
              moduleId: extension.moduleId,
              moduleVersion: bundle.version,
              moduleName: extension.displayName,
              docTypeName: docType.name,
              pageTitle: docType.pageTitle,
              pageTitleKey: docType.pageTitleKey,
              pageOrder: docType.pageOrder,
              pageIcon: docType.pageIcon,
            ),
          );
        }
      }
      if (changedDuringRead) continue;
      targets.sort((left, right) {
        final byName = left.moduleName.toLowerCase().compareTo(
          right.moduleName.toLowerCase(),
        );
        if (byName != 0) return byName;
        final byModule = left.moduleId.compareTo(right.moduleId);
        if (byModule != 0) return byModule;
        final byOrder = left.pageOrder.compareTo(right.pageOrder);
        if (byOrder != 0) return byOrder;
        return left.docTypeName.compareTo(right.docTypeName);
      });
      return List.unmodifiable(targets);
    }
    throw const ExtensionStoreException(
      'LOCAL_NAVIGATION_CATALOG_CHANGED',
      'The application catalog changed while it was being read.',
    );
  }

  Future<LocalApplicationNavigationTarget?> resolveTarget(
    String routeId,
  ) async {
    final entries = await loadEntries();
    for (final entry in entries) {
      if (entry.routeId == routeId) return entry;
    }
    return null;
  }

  /// Mints the internal page capability only after resolving the current
  /// active navigation target from the authenticated local catalog.
  Future<LocalTrustedPageRouteContext?> resolveTrustedPageRouteContext(
    String routeId, {
    required RecordScope scope,
  }) async {
    final target = await resolveTarget(routeId);
    if (target == null) return null;
    return LocalTrustedPageRouteContext._(
      store: _store,
      target: target,
      scope: scope,
    );
  }

  Future<void> _authorizePageNavigation() async {
    await _store.requireLocalPermission('platform.extensions.read');
    await _store.requireLocalPermission('platform.records.read');
  }
}
