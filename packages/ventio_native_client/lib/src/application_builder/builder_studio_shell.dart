import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

import '../platform/localization/app_localization.dart';
import '../synchronization/client_pairing_page.dart';
import '../administration/diagnostics_center_page.dart';
import '../administration/device_management_page.dart';
import '../application_manager/local_extension_store.dart';
import '../application_manager/local_application_templates.dart';
import '../applications/local_application_navigation_catalog.dart';
import '../platform/applications/local_application_service.dart';
import '../application_runtime/local_global_search_page.dart';
import '../application_runtime/stage079_schedule_management_page.dart';
import '../jobs/stage079_local_schedule.dart';
import '../host/host_credentials.dart';
import '../host/host_diagnostics.dart';
import '../host/host_device_management.dart';
import '../application_manager/host_extension_packages.dart';
import '../application_manager/host_extension_review_page.dart';
import '../host/host_overview_page.dart';
import '../host/host_readiness.dart';
import '../host/host_setup.dart';
import '../host/host_setup_page.dart';
import '../host/host_settings_page.dart';
import '../host/host_user_management.dart';
import '../synchronization/host_sync_service.dart';
import '../host/host_transport.dart';
import '../database/local_command_queue.dart';
import '../diagnostics/local_diagnostics.dart';
import '../administration/maintenance_request_page.dart';

import '../database/queued_record_reconciliation.dart';
import '../administration/role_administration_page.dart';
import '../synchronization/synchronization_page.dart';
import '../testing/transport_fixture.dart';
import '../administration/users_permissions_page.dart';
import '../host/host_setup_windows.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import '../database/app_database.dart';
import '../platform/system_settings/system_settings_page.dart';
import '../platform/attachments/local_record_attachment_service.dart';
import '../platform/workspaces/local_sandbox_service.dart';
import '../platform/workspaces/workspace_page.dart';
import '../platform/workspaces/local_workspace_preferences.dart';
import '../database/workspace_store.dart';

import 'builder_host_support.dart';
import 'builder_support.dart';
import 'builder_reports_and_widgets.dart'
    show
        BuilderExtensionCard,
        BuilderExtensionFormDialog,
        BuilderExtensionFormValues,
        BuilderLocalOnlyNotice,
        BuilderStateCard,
        suggestApplicationModuleId;
import 'extension_details_page.dart' show ExtensionDetailsPage;
import 'local_password_policy_page.dart';

part 'parts/host_dialogs.part.dart';
part 'parts/local_sandbox.part.dart';

class ExtensionStudioPage extends StatefulWidget {
  const ExtensionStudioPage({
    required this.store,
    required this.queue,
    this.standaloneMode = false,
    this.sandboxMode = false,
    this.applicationService,
    this.credentialVault,
    this.onSignOut,
    this.onAccountSettings,
    this.accountSettingsBuilder,
    this.workspacePollInterval,
    this.hostPackageClientFactory,
    this.diagnosticEventSource,
    this.recoverPendingAttachmentDeletions,
    this.scope = const RecordScope(
      organizationId: 'local-organization',
      companyId: 'local-company',
      branchId: 'local-branch',
    ),
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue queue;
  final bool standaloneMode;
  final bool sandboxMode;
  final LocalApplicationService? applicationService;
  final HostCredentialVault? credentialVault;
  final VoidCallback? onSignOut;
  final VoidCallback? onAccountSettings;
  final WidgetBuilder? accountSettingsBuilder;
  final Duration? workspacePollInterval;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final DiagnosticEventSource? diagnosticEventSource;
  final Future<int> Function(LocalExtensionStore store)?
  recoverPendingAttachmentDeletions;
  final RecordScope scope;

  @override
  State<ExtensionStudioPage> createState() => _ExtensionStudioPageState();
}

class _ExtensionStudioPageState extends State<ExtensionStudioPage>
    with WidgetsBindingObserver {
  LocalApplicationService get _applications =>
      widget.applicationService ??
      LocalApplicationService(
        widget.store,
        diagnosticEventSource: widget.diagnosticEventSource,
      );

  bool _loading = true;
  List<LocalExtension> _extensions = const [];
  List<LocalApplicationNavigationTarget> _applicationNavigationEntries =
      const [];
  WorkspaceStore? _localWorkspaceStore;
  String? _localWorkspaceOwnerKey;
  LocalWorkspacePreferencesService? _localWorkspacePreferencesService;
  LocalWorkspacePreferences? _localWorkspacePreferences;
  String _applicationNavigationRevision = '[]';
  int _catalogSecurityRevision = 0;
  ({
    LocalExtensionStore store,
    LocalWorkspaceSession session,
    (int, int, int) stamp,
    (int, int)? windowsVersion,
    List<LocalApplicationNavigationTarget> entries,
  })? _validatedResumeCatalog;
  bool _resumeRequiresFullRefresh = true;
  // Direct application routes (including Home shortcuts and saved views)
  // keep their owning module until the route and its nested pages leave.
  final Map<Object, String> _openCatalogModules = {};
  int _workspaceLoadGeneration = 0;
  Future<void> _workspacePreferencesLoad = Future<void>.value();
  final Map<String, DateTime> _navigationFailuresLogged = {};

  // Invalidate affected open application routes, not unrelated drafts.
  // Untracked nested routes retain conservative invalidation; the shell
  // separately handles removal of the selected section and session changes.
  void _recordCatalogSecurityChange(
    List<LocalApplicationNavigationTarget> next,
  ) {
    final nextIdentities = {
      for (final entry in next)
        (entry.moduleId, entry.routeId, entry.moduleVersion),
    };
    final hasUntrackedNestedRoute =
        _openCatalogModules.isEmpty &&
        (_workspaceNavigator.currentState?.canPop() ?? false);
    if (_applicationNavigationEntries.any(
      (entry) =>
          (hasUntrackedNestedRoute ||
              _openCatalogModules.containsValue(entry.moduleId)) &&
          !nextIdentities.contains((
            entry.moduleId,
            entry.routeId,
            entry.moduleVersion,
          )),
    )) {
      _catalogSecurityRevision++;
    }
  }

  HostConnectionProfile? _hostProfile;
  HostSessionIdentity? _hostIdentity;
  String _localAuthorizationRevision = 'uninitialized';
  String? _loadError;
  String? _queueRecoveryWarning;
  String? _attachmentCleanupWarning;
  final _workspaceNavigator = GlobalKey<NavigatorState>();
  Timer? _workspaceTimer;
  Timer? _scheduleDispatchTimer;
  bool _scheduleDispatchRunning = false;
  String? _scheduleDispatchWarning;
  int _identityRequest = 0;
  bool _identityChecking = false;
  bool _backupBusy = false;
  String _connectionState = 'Checking connection';
  List<QueueEntry>? _workspaceQueueEntries;
  bool _queueReading = false;
  String? _accountLabel;
  Future<bool>? _hostSetupCapability;

  NavigatorState get _pageNavigator =>
      _workspaceNavigator.currentState ?? Navigator.of(context);

  LocalApplicationNavigationCatalog get _navigationCatalog =>
      LocalApplicationNavigationCatalog(widget.store);

  static const _applicationGroupPrefix = 'local-application:';
  static const _applicationPagePrefix = 'local-application-page:';

  String _applicationGroupId(String moduleId) =>
      '$_applicationGroupPrefix$moduleId';

  String _applicationPageId(String routeId) =>
      '$_applicationPagePrefix$routeId';

  String _workspaceShortcutId(String routeId) => 'workspace-shortcut:$routeId';
  String _workspaceViewId(String viewId) => 'workspace-view:$viewId';

  String _navigationRevisionFor(
    List<LocalApplicationNavigationTarget> entries,
  ) => jsonEncode([
    for (final entry in entries)
      [
        entry.moduleId,
        entry.moduleVersion,
        entry.moduleName,
        entry.routeId,
        entry.pageTitle,
        entry.pageTitleKey,
        entry.pageOrder,
        entry.pageIcon,
      ],
  ]);

  void _setApplicationNavigationEntries(
    List<LocalApplicationNavigationTarget> entries,
  ) {
    final revision = _navigationRevisionFor(entries);
    if (revision == _applicationNavigationRevision) return;
    if (!mounted) return;
    setState(() {
      _recordCatalogSecurityChange(entries);
      _applicationNavigationEntries = entries;
      _applicationNavigationRevision = revision;
    });
  }

  Future<List<LocalApplicationNavigationTarget>>
  _loadNavigationEntriesForDisplay() => _readNavigationCatalog(
    forDisplay: true,
  );

  Future<List<LocalApplicationNavigationTarget>> _readNavigationCatalog({
    bool forDisplay = false,
    bool allowCached = false,
  }) async {
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    final before = await store.readLocalNavigationChangeStamp();
    final cached = _validatedResumeCatalog;
    if (allowCached &&
        session != null &&
        before != null &&
        cached != null &&
        identical(cached.store, store) &&
        identical(cached.session, session) &&
        identical(store.authenticatedLocalSession, session) &&
        before == cached.stamp) {
      assert(() {
        debugPrint('[VENTIO-FOCUS] navigation snapshot unchanged');
        return true;
      }());
      return cached.entries;
    }

    if (allowCached) _resumeRequiresFullRefresh = true;
    _validatedResumeCatalog = null;
    final windowsBefore = store.readWindowsNavigationVersion(initialize: true);
    try {
      // Only a complete, successfully authorized live catalog can seed the
      // fast path. Permission-denied display fallbacks are never cached.
      final entries = await LocalApplicationNavigationCatalog(store)
          .loadEntries();
      final after = await store.readLocalNavigationChangeStamp();
      final windowsAfter = store.readWindowsNavigationVersion();
      if (mounted &&
          identical(widget.store, store) &&
          session != null &&
          identical(store.authenticatedLocalSession, session) &&
          before != null &&
          before == after) {
        _validatedResumeCatalog = (
          store: store,
          session: session,
          stamp: before,
          windowsVersion: windowsBefore == windowsAfter ? windowsBefore : null,
          entries: entries,
        );
      }
      return entries;
    } on ExtensionStoreException catch (error) {
      if (forDisplay && error.code == 'LOCAL_PERMISSION_DENIED') {
        return const [];
      }
      rethrow;
    }
  }

  bool _tryAuthorizeUnchangedWindowsResume(String sectionId) {
    // Only routes whose existing resume authorization consists of the
    // validated local catalog may use this synchronous shortcut. Other
    // routes keep their individual live permission checks.
    if (!widget.standaloneMode || !Platform.isWindows) return false;
    final cached = _validatedResumeCatalog;
    final store = widget.store;
    if (cached == null ||
        cached.windowsVersion == null ||
        !identical(cached.store, store) ||
        !identical(cached.session, store.authenticatedLocalSession) ||
        _localSessionFingerprint(cached.session) != _localAuthorizationRevision ||
        _navigationRevisionFor(cached.entries) != _applicationNavigationRevision) {
      return false;
    }
    final bool targetAllowed;
    if (sectionId.startsWith(_applicationPagePrefix)) {
      final routeId = sectionId.substring(_applicationPagePrefix.length);
      targetAllowed = cached.entries.any((entry) => entry.routeId == routeId);
    } else if (sectionId.startsWith(_applicationGroupPrefix)) {
      final moduleId = sectionId.substring(_applicationGroupPrefix.length);
      targetAllowed = cached.entries.any((entry) => entry.moduleId == moduleId);
    } else if ((sectionId == 'home' || sectionId == 'applications') &&
        _openCatalogModules.isNotEmpty) {
      // The standalone Applications section can host nested record routes.
      // The cached catalog already required both extension and record read
      // permissions; retain the same session/version/module proof as Home.
      targetAllowed = _openCatalogModules.values.every(
        (moduleId) => cached.entries.any((entry) => entry.moduleId == moduleId),
      );
    } else {
      return false;
    }
    if (!targetAllowed ||
        store.readWindowsNavigationVersion() != cached.windowsVersion ||
        !identical(cached.session, store.authenticatedLocalSession)) {
      return false;
    }
    _resumeRequiresFullRefresh = false;
    return true;
  }

  void _resumeForegroundWork() {
    if (_resumeRequiresFullRefresh) {
      unawaited(_load());
      return;
    }
    assert(() {
      debugPrint('[VENTIO-FOCUS] unchanged workspace; full refresh skipped');
      return true;
    }());
    _startForegroundScheduleDispatch();
  }

  Widget _localApplicationGroupPage(
    BuildContext context,
    LocalApplicationNavigationTarget target,
  ) => _workspaceContent(
    context,
    id: _applicationGroupId(target.moduleId),
    title: target.moduleName,
    description: 'Choose a page from this installed local application.',
    children: const [],
  );

  Widget _localApplicationTargetPage(
    BuildContext context,
    LocalApplicationNavigationTarget target,
  ) => _workspaceContent(
    context,
    id: _applicationPageId(target.routeId),
    title: context.extensionMetadataText(target.pageTitleKey, target.pageTitle),
    description: target.moduleName,
    children: const [],
  );

  List<VentioWorkspaceSection> _localApplicationSections(BuildContext context) {
    if (!widget.standaloneMode) return const [];
    final grouped = <String, List<LocalApplicationNavigationTarget>>{};
    for (final entry in _applicationNavigationEntries) {
      grouped.putIfAbsent(entry.moduleId, () => []).add(entry);
    }
    final sections = <VentioWorkspaceSection>[];
    for (final entries in grouped.values) {
      final first = entries.first;
      final groupId = _applicationGroupId(first.moduleId);
      sections.add(
        VentioWorkspaceSection(
          id: groupId,
          label: first.moduleName,
          icon: Icons.apps_outlined,
          parentId: 'applications',
          builder: (context) => _localApplicationGroupPage(context, first),
          onOpen: () => unawaited(_openLocalApplicationEntry(first.routeId)),
        ),
      );
      for (final entry in entries) {
        sections.add(
          VentioWorkspaceSection(
            id: _applicationPageId(entry.routeId),
            label: context.extensionMetadataText(
              entry.pageTitleKey,
              entry.pageTitle,
            ),
            icon: builderGeneratedPageIcon(entry.pageIcon),
            parentId: groupId,
            builder: (context) => _localApplicationTargetPage(context, entry),
            onOpen: () => unawaited(_openLocalApplicationEntry(entry.routeId)),
          ),
        );
      }
    }
    return sections;
  }

  List<VentioWorkspaceSection> _configuredWorkspaceSections(
    BuildContext context,
  ) {
    final preferences = _localWorkspacePreferences;
    if (!widget.standaloneMode || preferences == null) return const [];
    LocalApplicationNavigationTarget? targetFor(String routeId) {
      for (final target in _applicationNavigationEntries) {
        if (target.routeId == routeId) return target;
      }
      return null;
    }

    void open(String routeId) {
      unawaited(() async {
        final service = _localWorkspacePreferencesService;
        if (service == null) return;
        try {
          await service.authorizeRoute(routeId);
          await _openLocalApplicationEntry(routeId);
        } on Object {
          await _load();
        }
      }());
    }

    return [
      for (final routeId in preferences.shortcutRouteIds)
        if (targetFor(routeId) case final target?)
          VentioWorkspaceSection(
            id: _workspaceShortcutId(routeId),
            label: target.pageTitle,
            icon: builderGeneratedPageIcon(target.pageIcon),
            parentId: 'workspaces',
            builder: (context) => _localApplicationTargetPage(context, target),
            onOpen: () => open(routeId),
          ),
      for (final view in preferences.savedViews)
        if (targetFor(view.routeId) != null)
          VentioWorkspaceSection(
            id: _workspaceViewId(view.id),
            label: view.title,
            icon: Icons.bookmark_outline,
            parentId: 'workspaces',
            builder: (_) => LocalWorkspaceSavedViewPage(
              store: widget.store,
              applicationService: _applications,
              scope: widget.scope,
              view: view,
            ),
            onOpen: () => unawaited(_openLocalSavedView(view)),
          ),
    ];
  }

  Future<void> _openLocalSavedView(LocalWorkspaceSavedView view) async {
    try {
      final service = _localWorkspacePreferencesService;
      if (service == null) throw _unavailableApplicationTarget();
      await service.authorizeRoute(view.routeId);
      final target = await _navigationCatalog.resolveTarget(view.routeId);
      if (target == null || !mounted) throw _unavailableApplicationTarget();
      final routeToken = Object();
      _openCatalogModules[routeToken] = target.moduleId;
      try {
        await _pageNavigator.push<void>(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: 'saved-view:${view.id}'),
            builder: (_) => LocalWorkspaceSavedViewPage(
              store: widget.store,
              applicationService: _applications,
              scope: widget.scope,
              view: view,
            ),
          ),
        );
      } finally {
        _openCatalogModules.remove(routeToken);
      }
    } on Object {
      await _load();
      if (mounted) {
        _message('This saved view is unavailable under current permissions.');
      }
    }
  }

  Widget _localWorkspaceBuilder(BuildContext context) {
    final preferences = _localWorkspacePreferences;
    if (preferences == null) {
      return const Center(
        child: Text(
          'Workspace configuration is unavailable under current permissions.',
        ),
      );
    }
    return LocalWorkspaceBuilderPage(
      key: ValueKey(
        'local-workspace-builder:${_localWorkspaceOwnerKey ?? 'none'}',
      ),
      initial: preferences,
      targets: List.unmodifiable(_applicationNavigationEntries),
      onSave: _saveLocalWorkspacePreferences,
    );
  }

  Widget _localWorkspaceDashboard(BuildContext context) {
    final preferences = _localWorkspacePreferences;
    if (preferences == null) {
      return const Center(child: Text('Dashboard is unavailable.'));
    }
    final targets = {
      for (final target in _applicationNavigationEntries)
        target.routeId: target,
    };
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          preferences.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (preferences.dashboardRouteIds.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Configure page slots in Workspace Builder.'),
          ),
        for (final routeId in preferences.dashboardRouteIds)
          if (targets[routeId] case final target?)
            Card(
              key: ValueKey('s059-dashboard-card:$routeId'),
              child: ListTile(
                leading: Icon(builderGeneratedPageIcon(target.pageIcon)),
                title: Text(target.pageTitle),
                subtitle: Text(target.moduleName),
                trailing: const Icon(Icons.open_in_new),
                onTap: () async {
                  final service = _localWorkspacePreferencesService;
                  if (service == null) return;
                  try {
                    await service.authorizeRoute(routeId);
                    await _openLocalApplicationEntry(routeId);
                  } on Object {
                    await _load();
                  }
                },
              ),
            ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Analytics cards are planned for Stage 088.'),
        ),
      ],
    );
  }

  Future<void> _refreshWorkspaceQueue() async {
    if (widget.standaloneMode || _queueReading || !mounted) return;
    _queueReading = true;
    try {
      final entries = await widget.queue.list(limit: 1000);
      final previous = _workspaceQueueEntries;
      if (mounted &&
          (previous == null ||
              previous.length != entries.length ||
              Iterable<int>.generate(entries.length).any(
                (index) =>
                    previous[index].envelope.commandId !=
                        entries[index].envelope.commandId ||
                    previous[index].hostStatus != entries[index].hostStatus,
              ))) {
        setState(() => _workspaceQueueEntries = entries);
      }
    } catch (_) {
      if (mounted && _workspaceQueueEntries != null) {
        setState(() => _workspaceQueueEntries = null);
      }
    } finally {
      _queueReading = false;
    }
  }

  Future<void> _readAccountLabel(HostConnectionProfile? profile) async {
    String? label;
    try {
      if (profile != null) {
        final cache = await widget.credentialVault?.readOfflineAccount(
          Uri.parse(profile.endpoint),
        );
        if (cache != null &&
            cache['tenantId'] == profile.tenantId &&
            cache['actorId'] == profile.actorId &&
            cache['deviceId'] == profile.deviceId &&
            cache['username'] is String) {
          label = cache['username'] as String;
        }
      }
    } catch (_) {
      /* optional presentation only */
    }
    if (!mounted) return;
    if (profile != null &&
        (!_sameHostProfile(_hostProfile, profile) ||
            _hostProfile?.deviceId != profile.deviceId)) {
      return;
    }
    if (profile == null && _hostProfile != null) return;
    if (_accountLabel != label) setState(() => _accountLabel = label);
  }

  Future<void> _openAccountSettings() async {
    final builder = widget.accountSettingsBuilder;
    if (builder != null) {
      await _pageNavigator.push<void>(
        MaterialPageRoute<void>(builder: builder),
      );
    } else {
      widget.onAccountSettings?.call();
    }
  }

  Future<void> _openSystemSettings() async {
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            SystemSettingsPage(factory: databaseFactoryForCurrentPlatform()),
      ),
    );
  }

  Future<void> _openSandbox() async {
    if (!widget.standaloneMode || widget.sandboxMode) return;
    final support = await ventioApplicationSupportDirectory();
    if (!mounted) return;
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'disposable-sandbox'),
        builder: (_) => LocalSandboxPage(
          service: LocalSandboxService(
            factory: databaseFactoryForCurrentPlatform(),
            root: Directory(p.join(support.path, 'sandboxes')),
          ),
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    if (widget.standaloneMode &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _startForegroundScheduleDispatch();
    }
    final interval = widget.workspacePollInterval;
    if (interval != null && !widget.standaloneMode) {
      _workspaceTimer = Timer.periodic(interval, (_) {
        if (!mounted) return;
        if (!_identityChecking) unawaited(_refreshHostIdentity());
        unawaited(_refreshWorkspaceQueue());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _workspaceTimer?.cancel();
    _scheduleDispatchTimer?.cancel();
    _identityRequest++;
    _localWorkspaceStore?.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The child workspace shell owns the live resume authorization gate.
    // Start the full local refresh only after that gate has finished.
    if (state != AppLifecycleState.resumed) {
      _scheduleDispatchTimer?.cancel();
      _scheduleDispatchTimer = null;
    }
  }

  void _startForegroundScheduleDispatch() {
    if (!mounted ||
        !widget.standaloneMode ||
        widget.sandboxMode ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    // The start gate is also service activity: read the session inside the
    // same private zone as dispatch so resume/retry polling cannot refresh the
    // human-idle timestamp.
    unawaited(
      widget.store.runScheduledWorkWithoutHumanActivity(() async {
        if (widget.store.authenticatedLocalSession == null ||
            !mounted ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        unawaited(_dispatchSchedulesIfIdle());
        _scheduleDispatchTimer ??= Timer.periodic(
          const Duration(seconds: 15),
          (_) => unawaited(_dispatchSchedulesIfIdle()),
        );
      }),
    );
  }

  Future<void> _dispatchSchedulesIfIdle() async {
    await widget.store.runScheduledWorkWithoutHumanActivity(() async {
      final session = widget.store.authenticatedLocalSession;
      if (!mounted ||
          _scheduleDispatchRunning ||
          session == null ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      _scheduleDispatchRunning = true;
      try {
        await widget.store.dispatchDueLocalSchedulesForeground(
          maxSchedules: 100,
          maxJobs: 5,
          canContinue: () =>
              mounted &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed,
        );
        if (!identical(session, widget.store.authenticatedLocalSession)) {
          throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
        }
      } on Object {
        // Global identity/storage failures stop polling until explicit refresh
        // or app resume. Per-schedule failures are quarantined by LocalScheduleService.
        _scheduleDispatchTimer?.cancel();
        _scheduleDispatchTimer = null;
        if (mounted) {
          setState(() {
            _scheduleDispatchWarning =
                'Scheduled work paused after an authorization or storage issue. Refresh to retry.';
          });
        }
      } finally {
        _scheduleDispatchRunning = false;
      }
    });
  }

  void _retryScheduleDispatch() {
    if (!mounted) return;
    setState(() => _scheduleDispatchWarning = null);
    _startForegroundScheduleDispatch();
  }

  Future<void> _load() async {
    final generation = ++_workspaceLoadGeneration;
    bool isCurrent() => mounted && generation == _workspaceLoadGeneration;
    _hostSetupCapability = null;
    try {
      final localSession = widget.store.authenticatedLocalSession;
      final localSessionRevision = _localSessionFingerprint(localSession);
      _localAuthorizationRevision = localSessionRevision;
      if (widget.standaloneMode && localSession != null) {
        _scheduleDispatchWarning = null;
        _startForegroundScheduleDispatch();
      } else if (localSession == null) {
        _scheduleDispatchTimer?.cancel();
        _scheduleDispatchTimer = null;
      }
      if (widget.standaloneMode) {
        String? attachmentCleanupWarning;
        if (localSession != null) {
          try {
            await _recoverAttachmentDeletions();
          } on Object {
            attachmentCleanupWarning =
                'Some deleted-record attachments still need cleanup. Retry below.';
          }
        }
        if (!isCurrent()) return;
        final extensions = await _applications.listExtensions();
        if (!isCurrent()) return;
        final navigationEntries = await _loadNavigationEntriesForDisplay();
        if (!isCurrent()) return;
        _workspacePreferencesLoad = _workspacePreferencesLoad.then((_) async {
          if (isCurrent()) {
            await _loadLocalWorkspacePreferences(
              navigationEntries,
              isCurrent: isCurrent,
            );
          }
        });
        await _workspacePreferencesLoad;
        if (!isCurrent()) return;
        if (_localSessionFingerprint(widget.store.authenticatedLocalSession) !=
            localSessionRevision) {
          unawaited(_load());
          return;
        }
        _recordCatalogSecurityChange(navigationEntries);
        _applicationNavigationEntries = navigationEntries;
        _applicationNavigationRevision = _navigationRevisionFor(
          navigationEntries,
        );
        setState(() {
          _extensions = extensions;
          _hostProfile = null;
          _hostIdentity = null;
          _accountLabel = null;
          _connectionState = 'Local workspace';
          _loading = false;
          _loadError = null;
          _queueRecoveryWarning = null;
          _attachmentCleanupWarning = attachmentCleanupWarning;
        });
        return;
      }
      final values = await Future.wait<Object?>([
        widget.store.listExtensions(),
        widget.store.getHostProfile(),
      ]);
      if (!isCurrent()) return;
      setState(() {
        _extensions = values[0] as List<LocalExtension>;
        final nextProfile = values[1] as HostConnectionProfile?;
        if (nextProfile == null ||
            !_sameHostProfile(_hostProfile, nextProfile) ||
            _hostProfile?.deviceId != nextProfile.deviceId) {
          _hostIdentity = null;
          _accountLabel = null;
          _connectionState = 'Checking connection';
          _hostSetupCapability = null;
        }
        _hostProfile = nextProfile;
        _loading = false;
        _loadError = null;
        _queueRecoveryWarning = null;
      });
      unawaited(_refreshHostIdentity());
      await reconcileQueuedRecords(widget.store, widget.queue);
      await _enqueueOrphanedHostRecords();
      if (mounted) {
        unawaited(_refreshWorkspaceQueue());
        unawaited(_readAccountLabel(_hostProfile));
      }
    } on Object catch (error, stackTrace) {
      if (!isCurrent()) return;
      if (widget.standaloneMode) {
        _recordNavigationFailure(error, stackTrace);
      }
      setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  Future<void> _loadLocalWorkspacePreferences(
    List<LocalApplicationNavigationTarget> targets, {
    required bool Function() isCurrent,
  }) async {
    try {
      final session = widget.store.authenticatedLocalSession;
      final sessionRevision = _localSessionFingerprint(session);
      bool isCurrentSession() =>
          isCurrent() &&
          _localSessionFingerprint(widget.store.authenticatedLocalSession) ==
              sessionRevision;
      if (!isCurrentSession()) return;
      if (session == null ||
          !session.permissions.contains('platform.extensions.read') ||
          !session.permissions.contains('platform.records.read')) {
        _localWorkspacePreferencesService = null;
        _localWorkspacePreferences = null;
        final oldStore = _localWorkspaceStore;
        _localWorkspaceStore = null;
        _localWorkspaceOwnerKey = null;
        await oldStore?.close();
        return;
      }
      final ownerKey = jsonEncode([session.workspaceId, session.userId]);
      if (_localWorkspaceOwnerKey != ownerKey || _localWorkspaceStore == null) {
        final oldStore = _localWorkspaceStore;
        _localWorkspacePreferencesService = null;
        _localWorkspacePreferences = null;
        _localWorkspaceStore = null;
        _localWorkspaceOwnerKey = null;
        await oldStore?.close();
        if (!isCurrentSession()) return;
        final directory = await ventioApplicationSupportDirectory();
        if (!isCurrentSession()) return;
        final store = await WorkspaceStore.openLocal(
          factory: databaseFactoryForCurrentPlatform(),
          path: p.join(directory.path, 'ventio_workspace.sqlite3'),
          workspaceId: session.workspaceId,
          userId: session.userId,
        );
        if (!isCurrentSession()) {
          await store.close();
          return;
        }
        _localWorkspaceStore = store;
        _localWorkspaceOwnerKey = ownerKey;
        _localWorkspacePreferencesService = LocalWorkspacePreferencesService(
          localStore: widget.store,
          workspaceStore: store,
        );
      }
      final service = _localWorkspacePreferencesService;
      final preferences = service == null
          ? null
          : await service.read(targets: targets);
      if (!isCurrentSession()) return;
      _localWorkspacePreferences = preferences;
    } on Object catch (error, stackTrace) {
      if (!isCurrent()) return;
      final session = widget.store.authenticatedLocalSession;
      final accessChanged =
          session == null ||
          (error is ExtensionStoreException &&
              const {
                'LOCAL_AUTH_REQUIRED',
                'LOCAL_PERMISSION_DENIED',
                'LOCAL_SESSION_CHANGED',
              }.contains(error.code));
      if (!accessChanged) {
        _recordNavigationFailure(
          error,
          stackTrace,
          operation: LocalDiagnosticOperation.workspaceRead,
        );
        // Keep the last authorized configuration snapshot and its editor
        // mounted so a transient local read failure cannot discard its draft.
        return;
      }
      _localWorkspacePreferencesService = null;
      _localWorkspacePreferences = null;
      final oldStore = _localWorkspaceStore;
      _localWorkspaceStore = null;
      _localWorkspaceOwnerKey = null;
      await oldStore?.close();
    }
  }

  Future<LocalWorkspacePreferences> _saveLocalWorkspacePreferences(
    LocalWorkspacePreferences preferences,
  ) async {
    final service = _localWorkspacePreferencesService;
    if (service == null) throw _unavailableApplicationTarget();
    final currentTargets = await _loadNavigationEntriesForDisplay();
    final saved = await service.save(
      preferences: preferences,
      targets: currentTargets,
    );
    if (mounted) {
      setState(() {
        _recordCatalogSecurityChange(currentTargets);
        _applicationNavigationEntries = currentTargets;
        _localWorkspacePreferences = saved;
        _applicationNavigationRevision = _navigationRevisionFor(currentTargets);
      });
    }
    return saved;
  }

  String _localSessionFingerprint(LocalWorkspaceSession? session) {
    if (session == null) return 'no-current-local-session';
    final permissions = session.permissions.toList()..sort();
    return jsonEncode([session.workspaceId, session.userId, permissions]);
  }

  bool _isNavigationSecurityFailure(Object error) => switch (error) {
    ExtensionStoreException(:final code) => const {
      'LOCAL_AUTH_REQUIRED',
      'LOCAL_PERMISSION_DENIED',
      'LOCAL_SESSION_CHANGED',
      'LOCAL_NAVIGATION_TARGET_UNAVAILABLE',
      'LOCAL_PACKAGE_INTEGRITY_FAILED',
    }.contains(code),
    _ => false,
  };

  void _recordNavigationFailure(
    Object error,
    StackTrace stackTrace, {
    LocalDiagnosticOperation operation =
        LocalDiagnosticOperation.applicationRead,
  }) {
    if (!widget.standaloneMode) return;
    final rawCode = switch (error) {
      ExtensionStoreException(:final code) => code,
      ContractError(:final code) => code,
      _ => 'LOCAL_NAVIGATION_RECHECK_FAILED',
    };
    final code = RegExp(r'^[A-Z][A-Z0-9_]{0,79}$').hasMatch(rawCode)
        ? rawCode
        : 'LOCAL_NAVIGATION_RECHECK_FAILED';
    final now = DateTime.now().toUtc();
    final last = _navigationFailuresLogged[code];
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    if (_navigationFailuresLogged.length >= 16) {
      final oldest = _navigationFailuresLogged.entries.reduce(
        (left, right) => left.value.isBefore(right.value) ? left : right,
      );
      _navigationFailuresLogged.remove(oldest.key);
    }
    _navigationFailuresLogged[code] = now;
    unawaited(
      recordLocalDiagnosticFailure(
        source: widget.diagnosticEventSource,
        operation: operation,
        failure: error,
        stackTrace: stackTrace,
      ),
    );
  }

  Future<void> _authorizeSection(
    String sectionId, {
    bool fromResume = false,
  }) async {
    if (fromResume) _resumeRequiresFullRefresh = false;
    var catalogChecked = false;
    Future<List<LocalApplicationNavigationTarget>> readCatalog({
      bool forDisplay = false,
    }) async {
      final entries = await _readNavigationCatalog(
        forDisplay: forDisplay,
        allowCached: fromResume,
      );
      catalogChecked = true;
      return entries;
    }

    try {
      if (sectionId.startsWith(_applicationPagePrefix)) {
        final routeId = sectionId.substring(_applicationPagePrefix.length);
        final entries = await readCatalog();
        _setApplicationNavigationEntries(entries);
        LocalApplicationNavigationTarget? target;
        for (final entry in entries) {
          if (entry.routeId == routeId) {
            target = entry;
            break;
          }
        }
        if (target == null) throw _unavailableApplicationTarget();
      } else if (sectionId.startsWith(_applicationGroupPrefix)) {
        final moduleId = sectionId.substring(_applicationGroupPrefix.length);
        final entries = await readCatalog();
        _setApplicationNavigationEntries(entries);
        if (!entries.any((entry) => entry.moduleId == moduleId)) {
          throw _unavailableApplicationTarget();
        }
      } else if (sectionId == 'workspaces' && widget.standaloneMode) {
        final service = _localWorkspacePreferencesService;
        if (service == null) throw _unavailableApplicationTarget();
        await widget.store.requireLocalPermission('platform.extensions.read');
        await widget.store.requireLocalPermission('platform.records.read');
        final entries = await readCatalog();
        _setApplicationNavigationEntries(entries);
        final preferences = await service.read(targets: entries);
        if (mounted) setState(() => _localWorkspacePreferences = preferences);
      } else if (sectionId == 'workspace-dashboard' && widget.standaloneMode) {
        final service = _localWorkspacePreferencesService;
        if (service == null) throw _unavailableApplicationTarget();
        await widget.store.requireLocalPermission('platform.extensions.read');
        await widget.store.requireLocalPermission('platform.records.read');
        final entries = await readCatalog();
        _setApplicationNavigationEntries(entries);
        final preferences = await service.read(targets: entries);
        if (mounted) setState(() => _localWorkspacePreferences = preferences);
      } else if (sectionId == 'scheduled-work' &&
          widget.standaloneMode &&
          !widget.sandboxMode) {
        await widget.store.requireLocalPermission('platform.records.update');
      } else if ((sectionId == 'security' || sectionId == 'password-policy') &&
          widget.standaloneMode &&
          !widget.sandboxMode) {
        await widget.store.requireLocalOwnerAuthority();
      } else if (sectionId.startsWith('workspace-shortcut:') &&
          widget.standaloneMode) {
        final routeId = sectionId.substring('workspace-shortcut:'.length);
        final service = _localWorkspacePreferencesService;
        if (service == null) throw _unavailableApplicationTarget();
        await service.authorizeRoute(routeId);
      } else if (sectionId.startsWith('workspace-view:') &&
          widget.standaloneMode) {
        final viewId = sectionId.substring('workspace-view:'.length);
        final view = _localWorkspacePreferences?.savedViews
            .where((item) => item.id == viewId)
            .firstOrNull;
        final service = _localWorkspacePreferencesService;
        if (view == null || service == null) {
          throw _unavailableApplicationTarget();
        }
        await service.authorizeRoute(view.routeId);
      } else if (sectionId == 'studio' ||
          (widget.standaloneMode && sectionId == 'applications')) {
        await widget.store.requireLocalPermission('platform.extensions.read');
        if (widget.standaloneMode) {
          _setApplicationNavigationEntries(
            await readCatalog(forDisplay: true),
          );
        }
      } else if (widget.standaloneMode && sectionId == 'global-search') {
        await widget.store.requireLocalPermission('platform.extensions.read');
        await widget.store.requireLocalPermission('platform.records.read');
        _setApplicationNavigationEntries(
          await readCatalog(forDisplay: true),
        );
      }
      // Home and other non-application sections can have application routes
      // nested above them. Validate their live catalog before uncovering
      // those routes, even when the selected section itself needs no catalog.
      if (fromResume && widget.standaloneMode && !catalogChecked) {
        _setApplicationNavigationEntries(await readCatalog(forDisplay: true));
      }
    } on Object catch (error, stackTrace) {
      if (fromResume) _resumeRequiresFullRefresh = true;
      _recordNavigationFailure(error, stackTrace);
      if (_isNavigationSecurityFailure(error) &&
          (error is! ExtensionStoreException ||
              error.code != 'LOCAL_NAVIGATION_TARGET_UNAVAILABLE')) {
        _setApplicationNavigationEntries(const []);
      }
      rethrow;
    } finally {
      final revision = _localSessionFingerprint(
        widget.store.authenticatedLocalSession,
      );
      if (revision != _localAuthorizationRevision) {
        if (fromResume) _resumeRequiresFullRefresh = true;
        _localAuthorizationRevision = revision;
        if (mounted) setState(() {});
      }
    }
  }

  ExtensionStoreException _unavailableApplicationTarget() =>
      const ExtensionStoreException(
        'LOCAL_NAVIGATION_TARGET_UNAVAILABLE',
        'The application page is unavailable under the current policy.',
      );

  void _signOutWorkspace() {
    _workspaceNavigator.currentState?.popUntil((route) => route.isFirst);
    widget.onSignOut?.call();
  }

  Future<int> _recoverAttachmentDeletions() async {
    final injected = widget.recoverPendingAttachmentDeletions;
    if (injected != null) return injected(widget.store);
    final attachments = await LocalRecordAttachmentService.openDefault(
      records: widget.store,
    );
    try {
      return await attachments.recoverPendingRecordDeletions();
    } finally {
      await attachments.close();
    }
  }

  Future<void> _retryAttachmentCleanup() async {
    try {
      await _recoverAttachmentDeletions();
      if (mounted) setState(() => _attachmentCleanupWarning = null);
    } on Object {
      if (mounted) {
        setState(
          () => _attachmentCleanupWarning =
              'Some deleted-record attachments still need cleanup. Retry below.',
        );
      }
    }
  }

  Future<void> _refreshHostIdentity() async {
    if (!mounted) return;
    final request = ++_identityRequest;
    final profile = _hostProfile;
    final vault = widget.credentialVault;
    _identityChecking = true;
    bool current() =>
        mounted &&
        request == _identityRequest &&
        (profile == null
            ? _hostProfile == null
            : _sameHostProfile(_hostProfile, profile) &&
                  _hostProfile?.deviceId == profile.deviceId);
    try {
      if (profile == null || vault == null) {
        if (current()) {
          setState(() {
            _hostIdentity = null;
            _connectionState = profile == null
                ? 'Local device'
                : 'Not verified';
            _hostSetupCapability = null;
          });
        }
        return;
      }
      final identity = await _hostPackageClient(
        endpoint: Uri.parse(profile.endpoint),
        vault: vault,
      ).session();
      final verifiedProfile = bindHostProfileToIdentity(
        profile: profile,
        identity: identity,
      );
      if (!current()) return;
      final persistedProfile = await widget.store.getHostProfile();
      if (!current()) return;
      if (!_sameHostProfile(persistedProfile, profile) ||
          (persistedProfile?.deviceId != null &&
              persistedProfile!.deviceId != identity.deviceId)) {
        setState(() {
          _hostIdentity = null;
          _connectionState = 'Not verified';
          _hostSetupCapability = null;
        });
        return;
      }
      if (persistedProfile!.deviceId == null) {
        await widget.store.saveHostProfile(verifiedProfile);
      }
      if (!current()) return;
      if (_connectionState == 'Online · last check' &&
          _hostProfile?.deviceId == verifiedProfile.deviceId &&
          _identityFingerprint(_hostIdentity) ==
              _identityFingerprint(identity)) {
        unawaited(_readAccountLabel(verifiedProfile));
        return;
      }
      setState(() {
        _hostProfile = verifiedProfile;
        final previouslyAllowed = _canReadHostStatus;
        _hostIdentity = identity;
        if (previouslyAllowed != _canReadHostStatus) {
          _hostSetupCapability = null;
        }
        _connectionState = 'Online · last check';
      });
      unawaited(_readAccountLabel(verifiedProfile));
    } catch (error) {
      if (current()) {
        setState(() {
          _hostIdentity = null;
          _hostSetupCapability = null;
          _connectionState =
              error is HostPackageTransportException &&
                  error.statusCode == null &&
                  const {
                    'HOST_UNREACHABLE',
                    'HOST_REQUEST_TIMEOUT',
                  }.contains(error.code)
              ? 'Offline'
              : 'Not verified';
        });
      }
    } finally {
      if (request == _identityRequest) _identityChecking = false;
    }
  }

  String _identityFingerprint(HostSessionIdentity? identity) {
    if (identity == null) return '';
    final scopes = identity.scopes.map((scope) {
      final permissions = scope.permissions.toList()..sort();
      return jsonEncode([scope.companyId, scope.branchId, permissions]);
    }).toList()..sort();
    return jsonEncode([
      identity.tenantId,
      identity.actorId,
      identity.deviceId,
      identity.persistent,
      identity.roleAdministrationAvailable,
      scopes,
    ]);
  }

  bool _sameHostProfile(
    HostConnectionProfile? current,
    HostConnectionProfile expected,
  ) =>
      current != null &&
      current.endpoint == expected.endpoint &&
      current.tenantId == expected.tenantId &&
      current.companyId == expected.companyId &&
      current.branchId == expected.branchId &&
      current.actorId == expected.actorId;

  bool get _canManageRoles {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null ||
        identity == null ||
        !identity.roleAdministrationAvailable) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains(identityRolesManagePermission),
    );
  }

  bool get _canManageUsers {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null || identity == null || !identity.persistent) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains(identityUsersManagePermission),
    );
  }

  bool get _canManageDevices {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null || identity == null || !identity.persistent) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains(manageHostDevicesPermission),
    );
  }

  bool get _canManagePairings {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null || identity == null || !identity.persistent) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains(manageHostPairingPermission),
    );
  }

  bool get _canReviewExtensions {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null || identity == null || !identity.persistent) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains('extension.package.review'),
    );
  }

  Future<void> _openExtensionReview() async {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    final vault = widget.credentialVault;
    if (!_canReviewExtensions ||
        profile == null ||
        identity == null ||
        vault == null) {
      return;
    }
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'extension-review'),
        builder: (context) => HostExtensionReviewPage(
          client: _hostPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            vault: vault,
          ),
          companyId: profile.companyId,
          branchId: profile.branchId,
          actorId: identity.actorId,
          isOwner: identity.scopes.any((s) => s.permissions.contains('*')),
        ),
      ),
    );
    await _refreshHostIdentity();
  }

  Future<void> _openDeviceManagement() async {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    final vault = widget.credentialVault;
    if ((!_canManageDevices && !_canManagePairings) ||
        profile == null ||
        identity == null ||
        vault == null) {
      return;
    }
    DiagnosticEventSource? diagnosticSource = widget.diagnosticEventSource;
    LocalDiagnosticsStore? ownedDiagnosticsStore;
    if (diagnosticSource == null) {
      try {
        ownedDiagnosticsStore = await openDefaultLocalDiagnosticsStore();
        diagnosticSource = ownedDiagnosticsStore;
      } catch (_) {
        // Device administration remains available if local diagnostics cannot
        // be opened; unknown operations still stay safe within this session.
      }
    }
    if (!mounted ||
        (!_canManageDevices && !_canManagePairings) ||
        !_sameHostProfile(_hostProfile, profile) ||
        _hostIdentity?.deviceId != identity.deviceId) {
      await ownedDiagnosticsStore?.close();
      return;
    }
    try {
      await _pageNavigator.push<void>(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'pairing-code'),
          builder: (context) => DeviceManagementPage(
            client: HostDeviceManagementClient(
              endpoint: Uri.parse(profile.endpoint),
              credentials: vault,
              verifiedIdentity: identity,
              companyId: profile.companyId,
              branchId: profile.branchId,
            ),
            diagnosticEventSource: diagnosticSource,
            userDirectory: _canManageUsers
                ? HostUserManagementClient(
                    endpoint: Uri.parse(profile.endpoint),
                    credentials: vault,
                    verifiedIdentity: identity,
                    companyId: profile.companyId,
                    branchId: profile.branchId,
                  )
                : null,
          ),
        ),
      );
    } finally {
      await ownedDiagnosticsStore?.close();
    }
    await _refreshHostIdentity();
  }

  bool get _canReadHostStatus {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null || identity == null || !identity.persistent) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains(hostStatusReadPermission),
    );
  }

  bool get _canReadHostDiagnostics {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    if (profile == null || identity == null || !identity.persistent) {
      return false;
    }
    return identity.scopes.any(
      (scope) =>
          scope.companyId == profile.companyId &&
          scope.branchId == profile.branchId &&
          scope.permissions.contains(hostDiagnosticsReadPermission),
    );
  }

  Future<void> _openUserManagement() async {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    final vault = widget.credentialVault;
    if (!_canManageUsers ||
        profile == null ||
        identity == null ||
        vault == null) {
      return;
    }
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (context) => UsersPermissionsPage(
          client: HostUserManagementClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
            verifiedIdentity: identity,
            companyId: profile.companyId,
            branchId: profile.branchId,
          ),
        ),
      ),
    );
    await _refreshHostIdentity();
  }

  Future<void> _openHostOverview() async {
    final profile = _hostProfile;
    final identity = _hostIdentity;
    final vault = widget.credentialVault;
    if (!_canReadHostStatus ||
        profile == null ||
        identity == null ||
        vault == null) {
      return;
    }
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (context) => HostOverviewPage(
          client: HostReadinessClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
            verifiedIdentity: identity,
            companyId: profile.companyId,
            branchId: profile.branchId,
          ),
        ),
      ),
    );
  }

  Future<void> _openHostSettings() async {
    await _refreshHostIdentity();
    if (!mounted) return;
    final profile = _hostProfile;
    final vault = widget.credentialVault;
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'host-settings'),
        builder: (context) => HostSettingsPage(
          profile: profile,
          identity: _hostIdentity,
          onRefreshHostCertificate: profile == null || vault == null
              ? null
              : (fingerprint) async {
                  final endpoint = Uri.parse(profile.endpoint);
                  final certificate = await vault.verifyAndFetchCertificate(
                    endpoint,
                    fingerprint,
                  );
                  await vault.saveTrustedCertificate(endpoint, certificate);
                },
          onConfigure: () {
            Navigator.of(context).pop();
            unawaited(_configureHost());
          },
        ),
      ),
    );
    await _refreshHostIdentity();
  }

  Future<void> _openHostSetup() async {
    final vault = widget.credentialVault;
    if (vault == null) {
      _message('Secure Host credential storage is unavailable on this build.');
      return;
    }
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: 'host-setup'),
        builder: (context) => HostSetupPage(
          credentialStore: LocalHostSetupCredentialStore(
            credentials: vault,
            store: widget.store,
          ),
        ),
      ),
    );
    if (completed == true) await _load();
  }

  Future<void> _openClientPairing() async {
    final vault = widget.credentialVault;
    if (vault == null) {
      _message('Secure Host credential storage is unavailable on this build.');
      return;
    }
    final enrolled = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: 'client-pairing'),
        builder: (context) => ClientPairingPage(
          store: widget.store,
          credentials: vault,
          initialEndpoint: _hostProfile?.endpoint,
          diagnosticEventSource: widget.diagnosticEventSource,
        ),
      ),
    );
    if (enrolled == true) await _load();
  }

  Future<void> _openLocalDiagnostics() async {
    DiagnosticEventSource? source = widget.diagnosticEventSource;
    LocalDiagnosticsStore? ownedStore;
    try {
      if (source == null) {
        ownedStore = await openDefaultLocalDiagnosticsStore();
        source = ownedStore;
      }
      if (!mounted) return;
      final profile = _hostProfile;
      final identity = _hostIdentity;
      final vault = widget.credentialVault;
      final HostDiagnosticsClient? hostClient;
      if (_canReadHostDiagnostics &&
          profile != null &&
          identity != null &&
          vault != null) {
        hostClient = HostDiagnosticsClient(
          HostReadinessClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
            verifiedIdentity: identity,
            companyId: profile.companyId,
            branchId: profile.branchId,
          ),
        );
      } else {
        hostClient = null;
      }
      await _pageNavigator.push<void>(
        MaterialPageRoute<void>(
          builder: (context) =>
              DiagnosticsCenterPage(store: source!, hostClient: hostClient),
        ),
      );
    } catch (_) {
      if (mounted) {
        _message('Local diagnostics are unavailable on this device.');
      }
    } finally {
      try {
        await ownedStore?.close();
      } catch (_) {
        // Do not replace a completed UI flow with a raw local-storage error.
      }
    }
  }

  Future<void> _openRoleAdministration() async {
    final profile = _hostProfile;
    final vault = widget.credentialVault;
    if (!_canManageRoles || profile == null || vault == null) return;
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (context) => RoleAdministrationPage(
          client: _hostPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            vault: vault,
          ),
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
        ),
      ),
    );
    await _refreshHostIdentity();
  }

  Future<void> _enqueueOrphanedHostRecords() async {
    final profile = _hostProfile;
    if (profile == null ||
        profile.actorId == null ||
        profile.deviceId == null) {
      return;
    }
    final scope = RecordScope(
      organizationId: profile.tenantId,
      companyId: profile.companyId,
      branchId: profile.branchId,
    );
    final records = await widget.store.listUnqueuedRecords(scope: scope);
    for (final record in records) {
      final extension = await widget.store.getExtension(record.moduleId);
      if (extension?.state != ExtensionState.active) continue;
      final metadata = await widget.store.listDocTypes(record.moduleId);
      final matching = metadata.where(
        (definition) => definition['name'] == record.docTypeName,
      );
      if (matching.length != 1) continue;
      final definition = DocTypeDefinition.fromJson(matching.single);
      final operation = record.hostRevision == null ? 'create' : 'update';
      if (!definition.operations.contains(operation)) continue;
      try {
        await queueBuilderDynamicRecordCommand(
          queue: widget.queue,
          store: widget.store,
          profile: profile,
          record: record,
          moduleVersion: extension!.version,
          definition: definition,
          values: record.values,
        );
      } catch (error) {
        if (mounted) {
          setState(() => _queueRecoveryWarning = error.toString());
        }
      }
    }
  }

  Future<void> _createExtension() async {
    final values = await showDialog<BuilderExtensionFormValues>(
      context: context,
      builder: (context) =>
          BuilderExtensionFormDialog(availableExtensions: _extensions),
    );
    if (values == null) return;
    try {
      await _applications.createExtension(
        moduleId: values.moduleId,
        displayName: values.displayName,
        description: values.description,
        version: values.version,
        dependencies: values.dependencies,
      );
      await _load();
      if (!mounted) return;
      await _openExtension(values.moduleId);
    } catch (error) {
      _message(error.toString());
    }
  }

  Future<void> _createFromTemplate() async {
    final templates = LocalApplicationTemplateCatalog.templates;
    final displayName = TextEditingController(text: 'Product catalog');
    final moduleId = TextEditingController(
      text: suggestApplicationModuleId(
        displayName.text,
        usedIds: _extensions.map((extension) => extension.moduleId),
      ),
    );
    final formKey = GlobalKey<FormState>();
    var moduleIdCustomized = false;
    var selectedTemplate = 'product_catalog_starter';
    try {
      final values = await showDialog<Map<String, String>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const VentioText(
              'native.ui.local_create_from_application_templa',
            ),
            content: SizedBox(
              width: 560,
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedTemplate,
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.local_template',
                        ),
                      ),
                      items: [
                        for (final template in templates)
                          DropdownMenuItem(
                            value: template.templateId,
                            child: Text(template.name),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => selectedTemplate = value!),
                    ),
                    TextFormField(
                      controller: displayName,
                      onChanged: (value) {
                        if (!moduleIdCustomized) {
                          moduleId.text = suggestApplicationModuleId(
                            value,
                            usedIds: _extensions.map(
                              (extension) => extension.moduleId,
                            ),
                          );
                        }
                      },
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.local_application_name',
                        ),
                      ),
                      validator: (value) =>
                          value?.trim().isNotEmpty == true &&
                              value!.trim().length <= 120
                          ? null
                          : context.ventioText(
                              'native.ui.application_name_limit',
                            ),
                    ),
                    TextFormField(
                      controller: moduleId,
                      onChanged: (_) => moduleIdCustomized = true,
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.local_new_application_id',
                        ),
                        helperText: context.ventioText(
                          'native.ui.local_must_be_unique_and',
                        ),
                      ),
                      validator: (value) {
                        final id = value?.trim() ?? '';
                        if (!isValidModuleId(id) || isReservedModuleId(id)) {
                          return context.ventioText(
                            'native.ui.enter_valid_application_id',
                          );
                        }
                        return _extensions.any(
                              (extension) =>
                                  extension.moduleId.toLowerCase() ==
                                  id.toLowerCase(),
                            )
                            ? context.ventioText('native.ui.module_id_in_use')
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      LocalApplicationTemplateCatalog.byId(
                        selectedTemplate,
                      ).description,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const VentioText('native.ui.cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(context, {
                    'templateId': selectedTemplate,
                    'moduleId': moduleId.text.trim(),
                    'displayName': displayName.text.trim(),
                  });
                },
                child: const VentioText(
                  'native.ui.local_create_editable_draft',
                ),
              ),
            ],
          ),
        ),
      );
      if (values == null) return;
      await _applications.instantiateTemplate(
        templateId: values['templateId']!,
        moduleId: values['moduleId']!,
        displayName: values['displayName']!,
      );
      await _load();
      if (mounted) await _openExtension(values['moduleId']!);
    } catch (error) {
      if (mounted) _message('Template was not created: $error');
    } finally {
      moduleId.dispose();
      displayName.dispose();
    }
  }

  Future<void> _installBundle() async {
    final source = await showDialog<String>(
      context: context,
      builder: (context) => const _ExtensionBundleImportDialog(),
    );
    if (!mounted || source == null || source.isEmpty) return;

    late final Map<String, dynamic> localPackage;
    late final ExtensionBundle bundle;
    var allowLegacyWithoutChecksum = false;
    try {
      if (source.length > ExtensionBundle.maxEncodedBytes) {
        throw const FormatException('Package JSON exceeds 1 MiB.');
      }
      final decoded = jsonDecode(source);
      if (decoded is! Map) {
        throw const FormatException('Package JSON must be an object.');
      }
      localPackage = Map<String, dynamic>.from(decoded);
      if (!localPackage.containsKey('packageSha256')) {
        final allowLegacy = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const VentioText('native.ui.local_legacy_package_has_no'),
            content: const VentioText('native.ui.local_this_older_package_has'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const VentioText('native.ui.cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const VentioText(
                  'native.ui.local_review_legacy_package',
                ),
              ),
            ],
          ),
        );
        if (allowLegacy != true || !mounted) return;
        allowLegacyWithoutChecksum = true;
      }
      bundle = _applications.parseLocalPackage(
        localPackage,
        allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
      );
    } catch (failure, stackTrace) {
      await recordLocalDiagnosticFailure(
        source:
            widget.diagnosticEventSource ??
            widget.applicationService?.diagnosticEventSource,
        operation: LocalDiagnosticOperation.packageWrite,
        failure: failure,
        stackTrace: stackTrace,
      );
      if (mounted) {
        _message(
          context.ventioText('native.ui.local_package_validation_failed'),
        );
      }
      return;
    }
    if (!mounted) return;
    try {
      final platformCompatible =
          compareSemver(
            currentPlatformApiVersion,
            bundle.manifest.minPlatformApi,
          ) >=
          0;
      final updatePreview = await _applications.previewLocalPackageUpdate(
        localPackage,
        allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
      );
      final dependencyPreview = updatePreview.dependencies;
      if (!mounted) return;
      final install = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText('native.ui.review_extension_package'),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.extensionMetadataText(
                    bundle.manifest.displayNameKey,
                    bundle.manifest.displayName,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText('${bundle.moduleId} · ${bundle.version}'),
                if (updatePreview.installedVersion case final installedVersion?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: VentioText(
                      'native.ui.local_installed_version',
                      params: {'value1': installedVersion},
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  context.ventioText(
                    'native.ui.platform_compatibility_requirement',
                    params: {
                      'required': bundle.manifest.minPlatformApi,
                      'detected': currentPlatformApiVersion,
                    },
                  ),
                ),
                if (!platformCompatible)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      context.ventioText(
                        'native.ui.platform_compatibility_blocked',
                      ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                for (final reason in updatePreview.blockingReasons)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      reason,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  context.ventioText(
                    'native.ui.doctypes_summary',
                    params: {
                      'names': bundle.docTypes
                          .map((type) => type.name)
                          .join(', '),
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.ventioText('native.ui.dependency_preview'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                if (dependencyPreview.canActivate)
                  SelectableText(dependencyPreview.activationOrder.join(' → '))
                else
                  for (final issue in dependencyPreview.issues)
                    Text('${issue.code}: ${issue.message}'),
                if (updatePreview.schemaChanges.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const VentioText('native.ui.local_migration_impact'),
                  for (final entry in updatePreview.schemaChanges.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: VentioText(
                        'native.ui.local_records_changed',
                        params: {
                          'value1': entry.key,
                          'value2': entry.value.currentVersion ?? 'new',
                          'value3': entry.value.nextVersion,
                          'value4': entry.value.recordCount,
                          'value5': entry.value.changedRecordCount,
                          'value6': [
                            ...entry.value.addedFields.map(
                              (field) => 'add $field',
                            ),
                            ...entry.value.renamedFields,
                            ...entry.value.removedFields.map(
                              (field) => 'remove $field',
                            ),
                            ...entry.value.typeChanges,
                            ...entry.value.constraintChanges,
                          ].join(', '),
                        },
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                BuilderLocalOnlyNotice(
                  title: context.ventioText(
                    'native.ui.local_installation_only',
                  ),
                  body: context.ventioText(
                    'native.ui.installing_this_package_saves_a_local_draft_on_this_device_it_does_not_a',
                  ),
                  icon: Icons.phonelink_lock_outlined,
                ),
              ],
            ),
          ),
          actions: [
            if (widget.onAccountSettings != null)
              IconButton(
                onPressed: widget.onAccountSettings,
                icon: const Icon(Icons.manage_accounts_outlined),
                tooltip: context.ventioText(
                  'native.ui.account_my_username_and_password',
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: updatePreview.canInstall && platformCompatible
                  ? () => Navigator.pop(context, true)
                  : null,
              child: const VentioText('native.ui.install_on_this_device'),
            ),
          ],
        ),
      );
      if (install != true) return;
      await _applications.installLocalPackage(
        localPackage,
        allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
      );
      await _load();
      if (!mounted) return;
      _message('Package installed locally as a draft.');
      await _openExtension(bundle.moduleId);
    } catch (_) {
      if (mounted) {
        _message(context.ventioText('native.ui.local_package_install_failed'));
      }
    }
  }

  Future<void> _configureHost() async {
    final vault = widget.credentialVault;
    if (vault == null) {
      _message('Secure Host credential storage is unavailable on this build.');
      return;
    }
    final values = await showDialog<_HostConnectionValues>(
      context: context,
      builder: (context) => _HostConnectionDialog(profile: _hostProfile),
    );
    if (values == null) return;
    try {
      final endpoint = HostCredentialVault.normalizeEndpoint(
        Uri.parse(values.endpoint.trim()),
      );
      final generation = vault.sessionGeneration;
      final oldEndpoint = _hostProfile?.endpoint;
      final previousToken = await vault.read(endpoint);
      final suppliedToken = values.token.trim();
      if (oldEndpoint != null &&
          (HostCredentialVault.normalizeEndpoint(Uri.parse(oldEndpoint)) !=
                  endpoint ||
              (suppliedToken.isNotEmpty && suppliedToken != previousToken))) {
        throw const HostPackageTransportException('CLIENT_PAIRING_REQUIRED');
      }
      final token = suppliedToken.isNotEmpty ? suppliedToken : previousToken;
      if (token == null) {
        throw const HostPackageTransportException('HOST_CREDENTIAL_MISSING');
      }
      final client = _hostPackageClient(endpoint: endpoint, vault: vault);
      final identity = await client.session(tokenOverride: token);
      if (!identity.persistent) {
        throw const HostPackageTransportException(
          'PERSISTENT_HOST_IDENTITY_REQUIRED',
        );
      }
      if (identity.scopes.isEmpty) {
        throw const HostPackageTransportException('HOST_SCOPE_UNAVAILABLE');
      }
      if (!mounted) return;
      final selected = await showDialog<HostScopeGrant>(
        context: context,
        builder: (context) => _HostScopeDialog(
          tenantId: identity.tenantId,
          scopes: identity.scopes,
          initialCompanyId: _hostProfile?.companyId,
          initialBranchId: _hostProfile?.branchId,
        ),
      );
      if (selected == null || !mounted) return;
      final profile = HostConnectionProfile(
        endpoint: endpoint.toString(),
        tenantId: identity.tenantId,
        companyId: selected.companyId,
        branchId: selected.branchId,
        actorId: identity.actorId,
        deviceId: identity.deviceId,
      );
      if (suppliedToken.isNotEmpty && suppliedToken != previousToken) {
        // Legacy first-time configuration: never promote an arbitrary bearer
        // to a device enrollment credential. Existing devices must re-pair.
        await vault.commitPairingEnrollment(
          endpoint: endpoint,
          token: token,
          expectedGeneration: generation,
          installEnrollment: false,
          saveProfile: () => widget.store.saveHostProfile(profile),
        );
      } else {
        await vault.runSessionMutation(() async {
          if (vault.sessionGeneration != generation ||
              await vault.isLogoutPending(endpoint) ||
              await vault.read(endpoint) != token ||
              (oldEndpoint != null && oldEndpoint != endpoint.toString())) {
            throw const HostPackageTransportException('SESSION_UNAVAILABLE');
          }
          await widget.store.saveHostProfile(profile);
        });
      }
      if (!mounted) return;
      await _load();
      if (mounted) _message('Authenticated Host scope saved for this device.');
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _disconnectHost() async {
    final profile = _hostProfile;
    if (profile == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.disconnect_this_device_from_host'),
        content: const VentioText(
          'native.ui.this_removes_the_saved_host_scope_and_this_endpoint_s_device_credential',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.disconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final vault = widget.credentialVault;
    if (vault != null) {
      final endpoint = Uri.parse(profile.endpoint);
      await vault.delete(endpoint);
      await vault.deleteTrustedCertificate(endpoint);
    }
    await widget.store.clearHostProfile();
    if (mounted) setState(() => _hostIdentity = null);
    await _load();
    _message('Host disconnected. Local work was preserved.');
  }

  Future<int> _syncPendingFromHost() async {
    final profile = _hostProfile;
    final vault = widget.credentialVault;
    if (profile == null || vault == null) {
      throw HostSyncFailureException(
        code: 'HOST_CREDENTIAL_MISSING',
        correlationId: newLocalCorrelationId(),
        retryable: false,
      );
    }
    try {
      final identity = await builderRequireHostSyncIdentity(
        _hostPackageClient(endpoint: Uri.parse(profile.endpoint), vault: vault),
        profile,
      );
      final resolved = await HostSyncService(
        queue: widget.queue,
        identity: identity,
        transport: HttpHostCommandTransport(
          endpoint: Uri.parse(profile.endpoint),
          credentials: vault,
        ),
      ).syncPending();
      await reconcileQueuedRecords(widget.store, widget.queue);
      await _load();
      return resolved;
    } catch (error) {
      try {
        await reconcileQueuedRecords(widget.store, widget.queue);
      } catch (_) {
        // Queue recovery remains visible through the dedicated recovery warning.
      }
      throw await builderRecordHostSyncFailure(
        error,
        source: widget.diagnosticEventSource,
      );
    }
  }

  Future<void> _installApprovedFromHost() async {
    final profile = _hostProfile;
    final vault = widget.credentialVault;
    if (profile == null || vault == null) {
      _message('Configure an authenticated Host connection first.');
      return;
    }
    final client = _hostPackageClient(
      endpoint: Uri.parse(profile.endpoint),
      vault: vault,
    );
    final requested = await showDialog<HostApprovedPackageSummary>(
      context: context,
      builder: (context) => _HostApprovedPackageDialog(
        client: client,
        companyId: profile.companyId,
        branchId: profile.branchId,
      ),
    );
    if (requested == null) return;
    try {
      final bundle = await client.readApproved(
        moduleId: requested.moduleId,
        version: requested.version,
        companyId: profile.companyId,
        branchId: profile.branchId,
        expectedPackageSha256: requested.packageSha256,
      );
      if (!mounted) return;
      final install = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const VentioText('native.ui.install_host_approved_extension'),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.extensionMetadataText(
                    bundle.manifest.displayNameKey,
                    bundle.manifest.displayName,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText('${bundle.moduleId} · ${bundle.version}'),
                const SizedBox(height: 12),
                Text(
                  context.ventioText(
                    'native.ui.doctypes_summary',
                    params: {
                      'names': bundle.docTypes
                          .map((type) => type.name)
                          .join(', '),
                    },
                  ),
                ),
                const SizedBox(height: 12),
                BuilderLocalOnlyNotice(
                  title: context.ventioText('native.ui.host_approved_package'),
                  body: context.ventioText(
                    'native.ui.the_host_approved_this_metadata_package_installing_saves_it_on_this_devi',
                  ),
                  icon: Icons.verified_user_outlined,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const VentioText('native.ui.cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const VentioText('native.ui.install_on_this_device'),
            ),
          ],
        ),
      );
      if (install != true) return;
      await _applications.installBundle(bundle);
      await _load();
      if (!mounted) return;
      _message('Host-approved extension installed as a local draft.');
      await _openExtension(bundle.moduleId);
    } catch (error) {
      _message(error.toString());
    }
  }

  Future<void> _openLocalApplicationEntry(String routeId) async {
    try {
      final pageContext = await _navigationCatalog
          .resolveTrustedPageRouteContext(routeId, scope: widget.scope);
      if (pageContext == null) throw _unavailableApplicationTarget();
      await _openExtension(
        pageContext.moduleId,
        initialDocTypeName: pageContext.docTypeName,
        routeId: routeId,
        trustedPageContext: pageContext,
      );
    } on Object {
      if (mounted) {
        _message(
          'The application page is unavailable under the current policy.',
        );
        await _load();
      }
    }
  }

  Future<void> _openExtension(
    String moduleId, {
    String? initialDocTypeName,
    String? routeId,
    LocalTrustedPageRouteContext? trustedPageContext,
  }) async {
    try {
      await widget.store.requireLocalPermission('platform.extensions.read');
      if (initialDocTypeName != null) {
        final target = await _navigationCatalog.resolveTarget(
          routeId ??
              LocalApplicationNavigationTarget.routeIdFor(
                moduleId,
                initialDocTypeName,
              ),
        );
        if (target == null ||
            target.moduleId != moduleId ||
            target.docTypeName != initialDocTypeName) {
          throw _unavailableApplicationTarget();
        }
        if (trustedPageContext == null ||
            trustedPageContext.moduleId != target.moduleId ||
            trustedPageContext.docTypeName != target.docTypeName) {
          throw _unavailableApplicationTarget();
        }
      }
      if (!mounted) return;
      final routeToken = Object();
      _openCatalogModules[routeToken] = moduleId;
      try {
        await _pageNavigator.push<void>(
          MaterialPageRoute<void>(
            settings: routeId == null ? null : RouteSettings(name: routeId),
            builder: (context) => ExtensionDetailsPage(
              store: widget.store,
              applicationService: _applications,
              trustedPageContext: trustedPageContext,
              queue: widget.queue,
              moduleId: moduleId,
              initialDocTypeName: initialDocTypeName,
              scope: widget.scope,
              hostProfile: _hostProfile,
              credentialVault: widget.credentialVault,
              hostPackageClientFactory: widget.hostPackageClientFactory,
            ),
          ),
        );
      } finally {
        _openCatalogModules.remove(routeToken);
      }
    } on Object {
      if (mounted) {
        _message('The extension is unavailable under the current policy.');
      }
    }
    await _load();
  }

  Future<void> _openMaintenanceProof() async {
    await _pageNavigator.push<void>(
      MaterialPageRoute<void>(
        builder: (context) => MaintenanceRequestPage(
          queue: widget.queue,
          transport: const DeterministicTransportFixture(),
        ),
      ),
    );
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  HostExtensionPackageClient _hostPackageClient({
    required Uri endpoint,
    required HostCredentialVault vault,
  }) =>
      widget.hostPackageClientFactory?.call(
        endpoint: endpoint,
        credentials: vault,
      ) ??
      HostExtensionPackageClient(endpoint: endpoint, credentials: vault);

  // Wave 4: presentation only. Existing route callbacks retain all Host checks.
  Widget _workspaceAction(
    BuildContext context,
    String key,
    IconData icon,
    VoidCallback? action, {
    String? description,
    Key? widgetKey,
  }) => VentioWorkspaceAction(
    key: widgetKey,
    label: context.ventioText('native.ui.$key'),
    icon: icon,
    onPressed: action,
    description: description,
  );

  bool get _workspaceAvailable =>
      _hostProfile?.actorId != null &&
      _hostProfile?.deviceId != null &&
      widget.credentialVault != null;

  Future<bool> _localHostSetupAvailable() async {
    if (widget.credentialVault == null) return false;
    final platform = createHostSetupPlatform();
    if (!platform.supportsHostSetup) return false;
    if (_hostProfile == null) return true;
    // The Host device capability is separate from the user's Host grant.
    // The existing setup wizard still requires Windows authorization.
    if (!_canReadHostStatus) return false;
    try {
      final service = await platform.serviceState('VentioHost');
      return service != HostWindowsServiceState.notInstalled &&
          service != HostWindowsServiceState.unknown;
    } catch (_) {
      return false;
    }
  }

  Widget _workspaceContent(
    BuildContext context, {
    required String id,
    required String title,
    required String description,
    required List<Widget> children,
  }) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      key: PageStorageKey('workspace-section-$id'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (id == 'home') ...[
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                ...children,
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _workspaceHeading(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 10),
    child: Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
  );

  Widget _workspaceQueue(BuildContext context) {
    final profile = _hostProfile;
    if (profile == null ||
        profile.actorId == null ||
        profile.deviceId == null) {
      return _workspaceAction(
        context,
        'synchronization',
        Icons.sync_alt_outlined,
        () => VentioWorkspaceShell.selectSection(context, 'synchronization'),
        description: 'View the durable queue on this device.',
      );
    }
    final entries = _workspaceQueueEntries;
    var description =
        'Queue status unavailable. Open synchronization to check.';
    if (entries != null) {
      final scoped = entries.where(
        (entry) =>
            entry.envelope.tenantId == profile.tenantId &&
            entry.envelope.companyId == profile.companyId &&
            entry.envelope.branchId == profile.branchId &&
            entry.envelope.actorId == profile.actorId &&
            entry.envelope.deviceId == profile.deviceId,
      );
      final pending = scoped.where((entry) => entry.isPending).length;
      final attention = scoped
          .where(
            (entry) =>
                entry.hostStatus == HostCommandStatus.conflict ||
                entry.hostStatus == HostCommandStatus.rejected,
          )
          .length;
      final suffix = entries.length == 1000
          ? ' (latest 1,000 device entries)'
          : '';
      description =
          '$pending pending or retryable · $attention need attention$suffix';
    }
    return _workspaceAction(
      context,
      'synchronization',
      Icons.sync_alt_outlined,
      () => VentioWorkspaceShell.selectSection(context, 'synchronization'),
      description: description,
    );
  }

  List<Widget> _workspaceExtensions(BuildContext context) => [
    if (_loading)
      const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      )
    else if (_loadError != null)
      BuilderStateCard(
        icon: Icons.error_outline,
        title: context.ventioText('native.ui.applications_could_not_be_loaded'),
        body: _loadError!,
        action: TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: const VentioText('native.ui.try_again'),
        ),
      )
    else if (_extensions.isEmpty)
      BuilderStateCard(
        icon: Icons.extension_outlined,
        title: context.ventioText('native.ui.start_with_an_application'),
        body: context.ventioText(
          'native.ui.create_a_local_application_draft_then_preview_its_pages',
        ),
        action: Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _createFromTemplate,
              icon: const Icon(Icons.dashboard_customize_outlined),
              label: const VentioText('native.ui.local_start_from_template'),
            ),
            OutlinedButton.icon(
              key: const ValueKey(
                'application-studio-create-first-application',
              ),
              onPressed: _createExtension,
              icon: const Icon(Icons.add),
              label: const VentioText(
                'native.ui.create_your_first_application',
              ),
            ),
          ],
        ),
      )
    else
      for (final extension in _extensions)
        BuilderExtensionCard(
          extension: extension,
          onTap: () => _openExtension(extension.moduleId),
        ),
  ];

  Widget _workspaceHome(BuildContext context) => _workspaceContent(
    context,
    id: 'home',
    title: 'Your workspace',
    description: widget.standaloneMode
        ? 'Create and use business applications stored on this computer.'
        : 'Open your applications, continue local work, or check synchronization.',
    children: [
      if (!widget.sandboxMode)
        VentioWorkspaceAction(
          label: 'System settings',
          icon: Icons.tune,
          onPressed: _openSystemSettings,
        ),
      if (widget.standaloneMode && !widget.sandboxMode)
        VentioWorkspaceAction(
          label: 'Open disposable sandbox',
          icon: Icons.science_outlined,
          description: 'Test local extensions in an empty isolated workspace.',
          onPressed: _openSandbox,
        ),
      if (widget.standaloneMode && !widget.sandboxMode) ...[
        VentioWorkspaceAction(
          label: _backupBusy ? 'Creating local backup…' : 'Create local backup',
          icon: Icons.backup_outlined,
          onPressed: _backupBusy ? null : _createLocalBackup,
        ),
        VentioWorkspaceAction(
          label: _backupBusy ? 'Checking backup…' : 'Restore local backup',
          icon: Icons.restore_outlined,
          description:
              'Requires closing Ventio and running a verified startup restore.',
          onPressed: _backupBusy ? null : _prepareLocalRestore,
        ),
      ],
      if (_attachmentCleanupWarning != null)
        BuilderStateCard(
          icon: Icons.warning_amber_outlined,
          title: 'Attachment cleanup needs attention',
          body: _attachmentCleanupWarning!,
          action: TextButton.icon(
            onPressed: _retryAttachmentCleanup,
            icon: const Icon(Icons.refresh),
            label: const VentioText('native.ui.local_retry_cleanup'),
          ),
        ),
      if (widget.standaloneMode && _scheduleDispatchWarning != null)
        BuilderStateCard(
          icon: Icons.warning_amber_outlined,
          title: 'Scheduled work needs attention',
          body: _scheduleDispatchWarning!,
          action: TextButton.icon(
            onPressed: _retryScheduleDispatch,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry scheduled work'),
          ),
        ),
      if (!widget.standaloneMode && _queueRecoveryWarning != null)
        BuilderStateCard(
          icon: Icons.warning_amber_outlined,
          title: context.ventioText(
            'native.ui.a_saved_record_could_not_enter_the_host_queue',
          ),
          body: _queueRecoveryWarning!,
          action: TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const VentioText('native.ui.retry_queue_recovery'),
          ),
        ),
      _workspaceHeading(context, 'Quick access'),
      VentioWorkspaceGrid(
        children: [
          VentioWorkspaceAction(
            label: 'Applications',
            icon: Icons.apps_outlined,
            description: widget.standaloneMode
                ? 'Create applications and manage local records.'
                : 'Open authorized modules and records.',
            onPressed: (_workspaceAvailable || widget.standaloneMode)
                ? () => VentioWorkspaceShell.selectSection(
                    context,
                    'applications',
                  )
                : null,
          ),
          if (_workspaceAvailable)
            VentioWorkspaceAction(
              label: 'Workspaces',
              icon: Icons.space_dashboard_outlined,
              description: 'Saved views, dashboards and jobs.',
              onPressed: () =>
                  VentioWorkspaceShell.selectSection(context, 'workspaces'),
            ),
          if (!widget.standaloneMode) _workspaceQueue(context),
        ],
      ),
    ],
  );

  Future<void> _createLocalBackup() async {
    final controller = TextEditingController();
    final destination = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const VentioText('native.ui.local_create_local_backup'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const VentioText('native.ui.local_choose_an_existing_local'),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: context.ventioText(
                    'native.ui.local_destination_folder_path',
                  ),
                  hintText: r'C:\Users\you\Documents',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const VentioText('native.ui.local_create_and_verify'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (destination == null || destination.trim().isEmpty || !mounted) return;
    setState(() => _backupBusy = true);
    try {
      final result = await _applications.createLocalBackup(
        destinationParent: Directory(destination.trim()),
      );
      if (mounted) {
        _message(
          'Backup created and verified: ${result.directory.path} (${result.packageCount} packages, ${result.fileCount} files).',
        );
      }
    } on Object catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _prepareLocalRestore() async {
    final controller = TextEditingController();
    final backupPath = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const VentioText('native.ui.local_restore_local_backup'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const VentioText(
                'native.ui.local_restoration_runs_before_worksp',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: context.ventioText(
                    'native.ui.local_backup_folder_path',
                  ),
                  hintText: r'C:\Users\you\Documents\VentioBackup_…',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const VentioText('native.ui.local_verify_backup'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (backupPath == null || backupPath.trim().isEmpty || !mounted) return;
    setState(() => _backupBusy = true);
    try {
      await _applications.preflightLocalRestore(
        backup: Directory(backupPath.trim()),
      );
      if (!mounted) return;
      final command =
          'ventio_native_client.exe --restore-local-backup "${backupPath.trim()}"';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const VentioText('native.ui.local_backup_verified'),
          content: SelectableText(
            context.ventioText(
              'native.ui.local_close_all_ventio_windows',
              params: {'value1': command},
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const VentioText('native.ui.done'),
            ),
          ],
        ),
      );
    } on Object catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Widget _workspaceStudio(BuildContext context) => _workspaceContent(
    context,
    id: 'studio',
    title: context.ventioText('native.ui.application_studio'),
    description: context.ventioText('native.ui.application_studio_description'),
    children: [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton.icon(
            key: const ValueKey('application-studio-new-application'),
            onPressed: _createExtension,
            icon: const Icon(Icons.add),
            label: const VentioText('native.ui.new_extension'),
          ),
          OutlinedButton.icon(
            onPressed: _createFromTemplate,
            icon: const Icon(Icons.dashboard_customize_outlined),
            label: const VentioText('native.ui.local_start_from_template'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('application-studio-import-application'),
            onPressed: _installBundle,
            icon: const Icon(Icons.file_download_outlined),
            label: const VentioText('native.ui.install_extension_package'),
          ),
          if (_hostProfile != null && widget.credentialVault != null)
            OutlinedButton.icon(
              onPressed: _installApprovedFromHost,
              icon: const Icon(Icons.cloud_download_outlined),
              label: const VentioText('native.ui.install_from_host'),
            ),
        ],
      ),
      _workspaceHeading(context, 'On this device'),
      ..._workspaceExtensions(context),
    ],
  );

  Widget _workspaceArea(BuildContext context, {required bool applications}) {
    if (widget.standaloneMode) {
      return applications
          ? _workspaceStudio(context)
          : _workspaceContent(
              context,
              id: 'workspaces',
              title: 'Workspaces',
              description:
                  'Additional local workspace views are planned for later stages.',
              children: const [],
            );
    }
    final profile = _hostProfile;
    final vault = widget.credentialVault;
    if (!_workspaceAvailable || profile == null || vault == null) {
      return _workspaceContent(
        context,
        id: applications ? 'applications' : 'workspaces',
        title: applications ? 'Applications' : 'Workspaces',
        description:
            'Connect an organization account to access authorized modules and workspaces.',
        children: [],
      );
    }
    return WorkspacePage(
      key: ValueKey(
        '${profile.endpoint}|${profile.tenantId}|${profile.companyId}|${profile.branchId}|${profile.actorId}|${profile.deviceId}|$applications',
      ),
      profile: profile,
      extensions: widget.store,
      queue: widget.queue,
      client: _hostPackageClient(
        endpoint: Uri.parse(profile.endpoint),
        vault: vault,
      ),
      initialTab: applications ? 0 : 1,
      embedded: true,
      visibleTabs: applications ? const [0] : const [1, 2, 3, 4],
    );
  }

  Widget _workspaceSynchronization(BuildContext context) => SynchronizationPage(
    queue: widget.queue,
    embedded: true,
    onRetryPending: _hostProfile != null && widget.credentialVault != null
        ? () async {
            await _syncPendingFromHost();
            await _refreshWorkspaceQueue();
          }
        : null,
  );

  Widget _workspaceAdministration(BuildContext context) => _workspaceContent(
    context,
    id: 'administration',
    title: 'Administration',
    description: 'Organization operations available to your verified account.',
    children: [
      if (_canManageUsers || _canManageRoles)
        _workspaceHeading(context, 'Identity and access'),
      if (_canManageUsers)
        _workspaceAction(
          context,
          'users_permissions',
          Icons.people_alt_outlined,
          _openUserManagement,
        ),
      if (_canManageRoles)
        _workspaceAction(
          context,
          'manage_roles_access',
          Icons.manage_accounts_outlined,
          _openRoleAdministration,
        ),
      if (_canManageDevices ||
          _canManagePairings ||
          _canReviewExtensions ||
          _canReadHostStatus)
        _workspaceHeading(context, 'Organization and operations'),
      if (_canManageDevices || _canManagePairings)
        _workspaceAction(
          context,
          'host_devices',
          Icons.devices_other_outlined,
          _openDeviceManagement,
        ),
      if (_canReviewExtensions)
        _workspaceAction(
          context,
          'review_extension_candidates',
          Icons.fact_check_outlined,
          _openExtensionReview,
        ),
      if (_canReadHostStatus)
        _workspaceAction(
          context,
          'host_overview',
          Icons.monitor_heart_outlined,
          _openHostOverview,
        ),
    ],
  );

  Widget _workspaceSettings(BuildContext context) => _workspaceContent(
    context,
    id: 'settings',
    title: 'Settings',
    description: 'Account, device connection and troubleshooting.',
    children: [
      if (widget.onAccountSettings != null ||
          widget.accountSettingsBuilder != null) ...[
        _workspaceHeading(context, 'Account'),
        VentioWorkspaceAction(
          label: 'Account and sign-in',
          icon: Icons.person_outline,
          onPressed: _openAccountSettings,
        ),
      ],
      _workspaceHeading(context, 'Device and connection'),
      _workspaceAction(
        context,
        'host_settings',
        Icons.settings_outlined,
        _openHostSettings,
      ),
      if (widget.credentialVault != null)
        _workspaceAction(
          context,
          'enroll_client',
          Icons.phonelink_setup_outlined,
          _openClientPairing,
          widgetKey: const ValueKey('client-pairing-open'),
        ),
      FutureBuilder<bool>(
        future: _hostSetupCapability ??= _localHostSetupAvailable(),
        builder: (context, snapshot) =>
            snapshot.connectionState == ConnectionState.done &&
                snapshot.data == true
            ? _workspaceAction(
                context,
                'host_setup_menu',
                Icons.settings_suggest_outlined,
                _openHostSetup,
              )
            : const SizedBox.shrink(),
      ),
      if (_hostProfile != null) ...[
        _workspaceHeading(context, 'Connection management'),
        _workspaceAction(
          context,
          'disconnect_host',
          Icons.link_off_outlined,
          _disconnectHost,
        ),
      ],
      _workspaceHeading(context, 'Support'),
      if (!widget.sandboxMode)
        VentioWorkspaceAction(
          label: builderLocalDiagnosticsLabel(context),
          icon: Icons.health_and_safety_outlined,
          onPressed: _openLocalDiagnostics,
        ),
      if (!widget.sandboxMode)
        _workspaceAction(
          context,
          'offline_queue_proof',
          Icons.cloud_off_outlined,
          () async {
            await _openMaintenanceProof();
            await _refreshWorkspaceQueue();
          },
        ),
    ],
  );

  Widget _workspaceSecurity(BuildContext context) => _workspaceContent(
    context,
    id: 'security',
    title: 'Security',
    description:
        'Local credential rules apply when an owner password is created or changed.',
    children: [
      VentioWorkspaceAction(
        label: context.ventioText('native.ui.password_policy_title'),
        icon: Icons.password_outlined,
        onPressed: () =>
            VentioWorkspaceShell.selectSection(context, 'password-policy'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final canAdminister =
        widget.credentialVault != null &&
        (_canManageUsers ||
            _canManageRoles ||
            _canManageDevices ||
            _canManagePairings ||
            _canReviewExtensions ||
            _canReadHostStatus);
    final connectionLabel = _hostProfile == null
        ? (widget.standaloneMode ? 'Local workspace' : 'Local device')
        : _connectionState;
    return VentioWorkspaceShell(
      navigatorKey: _workspaceNavigator,
      accountLabel: _accountLabel,
      sidebarPreferenceScope: _hostProfile?.actorId == null
          ? null
          : jsonEncode([_hostProfile!.tenantId, _hostProfile!.actorId]),
      authorizationRevision: jsonEncode([
        _identityFingerprint(_hostIdentity),
        _localAuthorizationRevision,
        _catalogSecurityRevision,
      ]),
      navigationRevision: jsonEncode([
        _applicationNavigationRevision,
        _localWorkspacePreferences?.toJson(),
      ]),
      shouldResetAfterAuthorizationFailure: widget.standaloneMode
          ? _isNavigationSecurityFailure
          : null,
      connectionLabel: connectionLabel,
      connectionIcon: _hostProfile == null
          ? Icons.devices_outlined
          : _hostIdentity == null
          ? Icons.cloud_off_outlined
          : Icons.cloud_done_outlined,
      onRefresh: _load,
      onSignOut: widget.onSignOut == null ? null : _signOutWorkspace,
      authorizeSection: _authorizeSection,
      authorizeResumedSection: widget.standaloneMode
          ? (sectionId) => _authorizeSection(sectionId, fromResume: true)
          : null,
      tryAuthorizeUnchangedResume: _tryAuthorizeUnchangedWindowsResume,
      onResumeRecheckFinished: widget.standaloneMode
          ? _resumeForegroundWork
          : null,
      sections: [
        VentioWorkspaceSection(
          id: 'home',
          label: 'Home',
          icon: Icons.home_outlined,
          builder: _workspaceHome,
        ),
        if (widget.standaloneMode && !widget.sandboxMode)
          VentioWorkspaceSection(
            id: 'workspaces',
            label: 'Workspace Builder',
            icon: Icons.space_dashboard_outlined,
            builder: _localWorkspaceBuilder,
          ),
        if (widget.standaloneMode &&
            !widget.sandboxMode &&
            widget.store.authenticatedLocalSession != null)
          VentioWorkspaceSection(
            id: 'scheduled-work',
            label: 'Scheduled work',
            icon: Icons.schedule_outlined,
            parentId: 'workspaces',
            builder: (_) => Stage079ScheduleManagementPage(store: widget.store),
          ),
        if (widget.standaloneMode && !widget.sandboxMode)
          ..._configuredWorkspaceSections(context),
        if (widget.standaloneMode &&
            !widget.sandboxMode &&
            _localWorkspacePreferences != null)
          VentioWorkspaceSection(
            id: 'workspace-dashboard',
            label: 'Dashboard',
            icon: Icons.dashboard_outlined,
            parentId: 'workspaces',
            builder: _localWorkspaceDashboard,
          ),
        if (widget.standaloneMode && !widget.sandboxMode)
          VentioWorkspaceSection(
            id: 'global-search',
            label: 'Global search',
            icon: Icons.search,
            builder: (_) => LocalGlobalSearchPage(
              store: widget.store,
              applicationService: _applications,
              scope: widget.scope,
            ),
          ),
        VentioWorkspaceSection(
          id: 'applications',
          label: 'Applications',
          icon: Icons.apps_outlined,
          builder: (context) => _workspaceArea(context, applications: true),
        ),
        VentioWorkspaceSection(
          id: 'studio',
          label: context.ventioText('native.ui.application_studio'),
          icon: Icons.extension_outlined,
          parentId: 'applications',
          builder: _workspaceStudio,
        ),
        ..._localApplicationSections(context),
        if (!widget.standaloneMode)
          VentioWorkspaceSection(
            id: 'workspaces',
            label: 'Workspaces',
            icon: Icons.space_dashboard_outlined,
            builder: (context) => _workspaceArea(context, applications: false),
          ),
        if (!widget.standaloneMode)
          VentioWorkspaceSection(
            id: 'synchronization',
            label: 'Synchronization',
            icon: Icons.sync_alt_outlined,
            parentId: 'workspaces',
            builder: _workspaceSynchronization,
          ),
        if (!widget.standaloneMode && canAdminister)
          VentioWorkspaceSection(
            id: 'administration',
            label: 'Administration',
            icon: Icons.admin_panel_settings_outlined,
            builder: _workspaceAdministration,
          ),
        if (canAdminister && _canManageUsers)
          VentioWorkspaceSection(
            id: 'users',
            label: 'Users & permissions',
            icon: Icons.people_alt_outlined,
            parentId: 'administration',
            builder: _workspaceAdministration,
            onOpen: _openUserManagement,
          ),
        if (canAdminister && _canManageRoles)
          VentioWorkspaceSection(
            id: 'roles',
            label: 'Roles & access',
            icon: Icons.manage_accounts_outlined,
            parentId: 'administration',
            builder: _workspaceAdministration,
            onOpen: _openRoleAdministration,
          ),
        if (canAdminister && (_canManageDevices || _canManagePairings))
          VentioWorkspaceSection(
            id: 'devices',
            label: 'Devices & pairing',
            icon: Icons.devices_other_outlined,
            parentId: 'administration',
            builder: _workspaceAdministration,
            onOpen: _openDeviceManagement,
          ),
        if (canAdminister && _canReviewExtensions)
          VentioWorkspaceSection(
            id: 'review',
            label: 'Extension review',
            icon: Icons.fact_check_outlined,
            parentId: 'administration',
            builder: _workspaceAdministration,
            onOpen: _openExtensionReview,
          ),
        if (canAdminister && _canReadHostStatus)
          VentioWorkspaceSection(
            id: 'host-overview',
            label: 'Host overview',
            icon: Icons.monitor_heart_outlined,
            parentId: 'administration',
            builder: _workspaceAdministration,
            onOpen: _openHostOverview,
          ),
        if (!widget.sandboxMode)
          VentioWorkspaceSection(
            id: 'settings',
            label: 'Settings',
            icon: Icons.settings_outlined,
            builder: _workspaceSettings,
          ),
        if (widget.onAccountSettings != null ||
            widget.accountSettingsBuilder != null)
          VentioWorkspaceSection(
            id: 'account',
            label: 'Account and sign-in',
            icon: Icons.person_outline,
            parentId: 'settings',
            builder: _workspaceSettings,
            onOpen: _openAccountSettings,
          ),
        if (!widget.sandboxMode) ...[
          if (widget.standaloneMode &&
              !widget.sandboxMode &&
              widget.store.authenticatedLocalSession?.permissions.contains(
                    '*',
                  ) ==
                  true) ...[
            VentioWorkspaceSection(
              id: 'security',
              label: 'Security',
              icon: Icons.security_outlined,
              parentId: 'settings',
              builder: _workspaceSecurity,
            ),
            VentioWorkspaceSection(
              id: 'password-policy',
              label: context.ventioText('native.ui.password_policy_title'),
              icon: Icons.password_outlined,
              parentId: 'security',
              builder: (_) => LocalPasswordPolicyPage(store: widget.store),
            ),
          ],
          VentioWorkspaceSection(
            id: 'connection',
            label: 'Host settings',
            icon: Icons.settings_outlined,
            parentId: 'settings',
            builder: _workspaceSettings,
            onOpen: _openHostSettings,
          ),
          VentioWorkspaceSection(
            id: 'diagnostics',
            label: 'Diagnostics',
            icon: Icons.health_and_safety_outlined,
            parentId: 'settings',
            builder: _workspaceSettings,
            onOpen: _openLocalDiagnostics,
          ),
        ],
      ],
    );
  }
}
