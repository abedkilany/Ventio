import 'package:ventio_core/ventio_core.dart';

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
  const LocalTrustedPageRouteContext._({
    required LocalExtensionStore store,
    required LocalApplicationNavigationTarget target,
    required RecordScope scope,
  }) : _store = store,
       moduleId = target.moduleId,
       docTypeName = target.docTypeName,
       scope = scope;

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
    await _authorizePageNavigation();
    final extensions = await _store.listExtensions();
    final targets = <LocalApplicationNavigationTarget>[];
    for (final extension in extensions) {
      if (!extension.isInstalled || extension.state != ExtensionState.active) {
        continue;
      }
      final bundle = await _store.readInstalledBundle(extension.moduleId);
      if (bundle.moduleId != extension.moduleId ||
          bundle.version != extension.version) {
        // The store validates this identity too; keep the navigation boundary
        // explicit so a package/version mismatch never produces a target.
        continue;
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
