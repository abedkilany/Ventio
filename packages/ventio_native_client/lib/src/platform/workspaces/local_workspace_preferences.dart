import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';
import '../../applications/local_application_navigation_catalog.dart';
import '../../database/workspace_store.dart';
import '../applications/local_application_service.dart';
import '../localization/app_localization.dart';
import '../navigation/unified_workspace_shell.dart';

const localWorkspacePreferencesId = 'personal-workspace';
const localWorkspaceShortcutLimit = 32;
const localWorkspaceSavedViewLimit = 32;
const localWorkspaceDashboardSlotLimit = 8;

class LocalWorkspaceSavedView {
  const LocalWorkspaceSavedView({
    required this.id,
    required this.title,
    required this.routeId,
    this.search = '',
  });

  final String id;
  final String title;
  final String routeId;
  final String search;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'routeId': routeId,
    'search': search,
  };
}

class LocalWorkspacePreferences {
  LocalWorkspacePreferences({
    required this.title,
    required Iterable<String> shortcutRouteIds,
    required Iterable<LocalWorkspaceSavedView> savedViews,
    required Iterable<String> dashboardRouteIds,
  }) : shortcutRouteIds = List.unmodifiable(shortcutRouteIds),
       savedViews = List.unmodifiable(savedViews),
       dashboardRouteIds = List.unmodifiable(dashboardRouteIds);

  final String title;
  final List<String> shortcutRouteIds;
  final List<LocalWorkspaceSavedView> savedViews;
  final List<String> dashboardRouteIds;

  Map<String, dynamic> toJson() => {
    'contractVersion': 1,
    'title': title,
    'shortcutRouteIds': shortcutRouteIds,
    'savedViews': [for (final view in savedViews) view.toJson()],
    'dashboardRouteIds': dashboardRouteIds,
  };

  static LocalWorkspacePreferences empty(Iterable<String> routeIds) =>
      LocalWorkspacePreferences(
        title: 'My workspace',
        shortcutRouteIds: routeIds.take(4),
        savedViews: const [],
        dashboardRouteIds: const [],
      );
}

/// Per-user preferences only. Current local permissions and the active
/// installed-page catalog are checked for every read, save and route action.
class LocalWorkspacePreferencesService {
  const LocalWorkspacePreferencesService({
    required this.localStore,
    required this.workspaceStore,
  });

  final LocalExtensionStore localStore;
  final WorkspaceStore workspaceStore;

  Future<LocalWorkspacePreferences> read({
    required Iterable<LocalApplicationNavigationTarget> targets,
  }) async {
    await _authorize();
    final session = localStore.authenticatedLocalSession!;
    final allowed = {for (final target in targets) target.routeId};
    try {
      final body = await workspaceStore.readLocalWorkspacePreferences(
        workspaceId: session.workspaceId,
        userId: session.userId,
      );
      if (body == null) return LocalWorkspacePreferences.empty(allowed);
      final parsed = _parse(body);
      return LocalWorkspacePreferences(
        title: parsed.title,
        shortcutRouteIds: parsed.shortcutRouteIds.where(allowed.contains),
        savedViews: parsed.savedViews.where(
          (view) => allowed.contains(view.routeId),
        ),
        dashboardRouteIds: parsed.dashboardRouteIds.where(allowed.contains),
      );
    } on Object {
      return LocalWorkspacePreferences.empty(allowed);
    }
  }

  Future<LocalWorkspacePreferences> save({
    required LocalWorkspacePreferences preferences,
    required Iterable<LocalApplicationNavigationTarget> targets,
  }) async {
    await _authorize();
    final session = localStore.authenticatedLocalSession!;
    final allowed = {for (final target in targets) target.routeId};
    final normalized = _validate(preferences, allowed);
    await workspaceStore.saveLocalWorkspacePreferences(
      workspaceId: session.workspaceId,
      userId: session.userId,
      body: normalized.toJson(),
    );
    return normalized;
  }

  Future<void> authorizeRoute(String routeId) async {
    await _authorize();
    final current = await LocalApplicationNavigationCatalog(
      localStore,
    ).resolveTarget(routeId);
    if (current == null) throw _unavailable();
  }

  Future<void> _authorize() async {
    await localStore.requireLocalPermission('platform.extensions.read');
    await localStore.requireLocalPermission('platform.records.read');
    if (localStore.authenticatedLocalSession == null) throw _unavailable();
  }

  LocalWorkspacePreferences _validate(
    LocalWorkspacePreferences preferences,
    Set<String> allowed,
  ) {
    if (canonicalJson(preferences.toJson()).length > 32768 ||
        preferences.title.trim().isEmpty ||
        preferences.title.trim().length > 120 ||
        preferences.shortcutRouteIds.length > localWorkspaceShortcutLimit ||
        preferences.savedViews.length > localWorkspaceSavedViewLimit ||
        preferences.dashboardRouteIds.length >
            localWorkspaceDashboardSlotLimit ||
        preferences.shortcutRouteIds.toSet().length !=
            preferences.shortcutRouteIds.length ||
        preferences.dashboardRouteIds.toSet().length !=
            preferences.dashboardRouteIds.length ||
        preferences.shortcutRouteIds.any((route) => !allowed.contains(route)) ||
        preferences.dashboardRouteIds.any(
          (route) => !allowed.contains(route),
        ) ||
        preferences.savedViews.any(
          (view) =>
              view.id.isEmpty ||
              view.id.length > 64 ||
              view.title.trim().isEmpty ||
              view.title.trim().length > 120 ||
              view.search.length > 256 ||
              view.search.contains(RegExp(r'[\u0000-\u001f\u007f]')) ||
              !allowed.contains(view.routeId),
        ) ||
        preferences.savedViews.map((view) => view.id).toSet().length !=
            preferences.savedViews.length) {
      throw _unavailable();
    }
    return LocalWorkspacePreferences(
      title: preferences.title.trim(),
      shortcutRouteIds: preferences.shortcutRouteIds,
      savedViews: preferences.savedViews
          .map(
            (view) => LocalWorkspaceSavedView(
              id: view.id,
              title: view.title.trim(),
              routeId: view.routeId,
              search: view.search,
            ),
          )
          .toList(),
      dashboardRouteIds: preferences.dashboardRouteIds,
    );
  }

  LocalWorkspacePreferences _parse(Map<String, dynamic> body) {
    const keys = {
      'contractVersion',
      'title',
      'shortcutRouteIds',
      'savedViews',
      'dashboardRouteIds',
    };
    if (canonicalJson(body).length > 32768 ||
        body.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(body.keys.toSet()).isNotEmpty ||
        body['contractVersion'] != 1) {
      throw _unavailable();
    }
    final title = requireString(body, 'title');
    final shortcuts = strings(
      requireList(body, 'shortcutRouteIds'),
      'shortcutRouteIds',
    );
    final dashboards = strings(
      requireList(body, 'dashboardRouteIds'),
      'dashboardRouteIds',
    );
    final rawViews = requireList(body, 'savedViews');
    final views = <LocalWorkspaceSavedView>[];
    for (final raw in rawViews) {
      final json = requireMap(raw, 'savedView');
      const viewKeys = {'id', 'title', 'routeId', 'search'};
      if (json.keys.toSet().difference(viewKeys).isNotEmpty ||
          viewKeys.difference(json.keys.toSet()).isNotEmpty) {
        throw _unavailable();
      }
      views.add(
        LocalWorkspaceSavedView(
          id: requireString(json, 'id'),
          title: requireString(json, 'title'),
          routeId: requireString(json, 'routeId'),
          search: requireString(json, 'search', nonEmpty: false),
        ),
      );
    }
    return _validate(
      LocalWorkspacePreferences(
        title: title,
        shortcutRouteIds: shortcuts,
        savedViews: views,
        dashboardRouteIds: dashboards,
      ),
      {...shortcuts, ...dashboards, for (final view in views) view.routeId},
    );
  }

  ExtensionStoreException _unavailable() => const ExtensionStoreException(
    'LOCAL_WORKSPACE_PREFERENCE_UNAVAILABLE',
    'This workspace preference is unavailable under the current policy.',
  );
}

class LocalWorkspaceBuilderPage extends StatefulWidget {
  const LocalWorkspaceBuilderPage({
    required this.initial,
    required this.targets,
    required this.onSave,
    super.key,
  });

  final LocalWorkspacePreferences initial;
  final List<LocalApplicationNavigationTarget> targets;
  final Future<LocalWorkspacePreferences> Function(
    LocalWorkspacePreferences preferences,
  )
  onSave;

  @override
  State<LocalWorkspaceBuilderPage> createState() =>
      _LocalWorkspaceBuilderPageState();
}

class _LocalWorkspaceBuilderPageState extends State<LocalWorkspaceBuilderPage> {
  late final TextEditingController _title = TextEditingController(
    text: widget.initial.title,
  );
  late final List<String> _shortcuts = List.of(widget.initial.shortcutRouteIds);
  late final List<LocalWorkspaceSavedView> _views = List.of(
    widget.initial.savedViews,
  );
  late final List<String> _dashboard = List.of(
    widget.initial.dashboardRouteIds,
  );
  bool _saving = false;
  String? _error;
  Route<dynamic>? _leaveRoute;
  bool _leaveDialogOpen = false;
  late String _savedDraftFingerprint;

  @override
  void initState() {
    super.initState();
    _savedDraftFingerprint = _draftFingerprint;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveRoute)) return;
    if (_leaveRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveRoute!);
      WorkspaceSectionLeaveGuard.unregister(_leaveRoute!);
    }
    _leaveRoute = route;
    if (route != null) {
      WorkspaceRouteLeaveGuard.register(route, _requestLeave);
      WorkspaceSectionLeaveGuard.register(route, _requestLeave);
    }
  }

  LocalWorkspacePreferences get _draftSnapshot => LocalWorkspacePreferences(
    title: _title.text,
    shortcutRouteIds: _shortcuts,
    savedViews: _views,
    dashboardRouteIds: _dashboard,
  );

  String _fingerprint(LocalWorkspacePreferences snapshot) =>
      canonicalJson(snapshot.toJson());

  String get _draftFingerprint => _fingerprint(_draftSnapshot);

  bool get _hasDraftChanges => _draftFingerprint != _savedDraftFingerprint;

  Future<bool> _requestLeave() async {
    if (_saving || _leaveDialogOpen) return false;
    if (!_hasDraftChanges) return true;
    final route = ModalRoute.of(context);
    _leaveDialogOpen = true;
    String? choice;
    try {
      choice = await showDialog<String>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => AlertDialog(
          title: const VentioText('native.ui.grid_leave_dirty_title'),
          content: const VentioText(
            'native.ui.workspace_preferences_unsaved_body',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'stay'),
              child: const VentioText('native.ui.navigation_stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
              child: const VentioText('native.ui.discard_changes'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              child: const VentioText('native.ui.save_changes'),
            ),
          ],
        ),
      );
    } finally {
      _leaveDialogOpen = false;
    }
    if (!mounted || route?.isCurrent != true) return false;
    if (choice == 'discard') return true;
    if (choice == 'save') {
      await _save();
      return mounted && !_hasDraftChanges;
    }
    return false;
  }

  Future<void> _handleSystemBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (!await _requestLeave() || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      await Navigator.of(context, rootNavigator: true).maybePop();
    }
  }

  LocalApplicationNavigationTarget? _target(String routeId) {
    for (final target in widget.targets) {
      if (target.routeId == routeId) return target;
    }
    return null;
  }

  Future<void> _save() async {
    final submitted = _draftSnapshot;
    final submittedFingerprint = _fingerprint(submitted);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(submitted);
      _savedDraftFingerprint = submittedFingerprint;
    } on Object {
      if (mounted) {
        setState(() => _error = 'Workspace settings could not be saved.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_handleSystemBack());
    },
    child: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Configure workspace',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('s059-workspace-title'),
          controller: _title,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Workspace name'),
        ),
        Text('Page shortcuts', style: Theme.of(context).textTheme.titleMedium),
        for (var index = 0; index < _shortcuts.length; index++)
          ListTile(
            key: ValueKey('s059-shortcut-${_shortcuts[index]}'),
            title: Text(
              _target(_shortcuts[index])?.pageTitle ?? 'Unavailable page',
            ),
            leading: const Icon(Icons.link),
            trailing: Wrap(
              children: [
                IconButton(
                  key: ValueKey('s059-shortcut-up-$index'),
                  onPressed: index == 0
                      ? null
                      : () => setState(() {
                          final item = _shortcuts.removeAt(index);
                          _shortcuts.insert(index - 1, item);
                        }),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  key: ValueKey('s059-shortcut-down-$index'),
                  onPressed: index == _shortcuts.length - 1
                      ? null
                      : () => setState(() {
                          final item = _shortcuts.removeAt(index);
                          _shortcuts.insert(index + 1, item);
                        }),
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  key: ValueKey('s059-shortcut-remove-$index'),
                  onPressed: () => setState(() => _shortcuts.removeAt(index)),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
              ],
            ),
          ),
        DropdownButtonFormField<String>(
          key: const ValueKey('s059-shortcut-add-route'),
          decoration: const InputDecoration(labelText: 'Add page shortcut'),
          items: [
            for (final target in widget.targets.where(
              (item) => !_shortcuts.contains(item.routeId),
            ))
              DropdownMenuItem(
                value: target.routeId,
                child: Text(target.pageTitle),
              ),
          ],
          onChanged: (routeId) {
            if (routeId != null) setState(() => _shortcuts.add(routeId));
          },
        ),
        const Divider(height: 32),
        Text('Saved views', style: Theme.of(context).textTheme.titleMedium),
        for (final view in _views)
          ListTile(
            key: ValueKey('s059-saved-view-${view.id}'),
            title: Text(view.title),
            subtitle: Text(
              _target(view.routeId)?.pageTitle ?? 'Unavailable page',
            ),
            trailing: IconButton(
              onPressed: () => setState(() => _views.remove(view)),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        if (widget.targets.isNotEmpty)
          OutlinedButton.icon(
            key: const ValueKey('s059-saved-view-add'),
            onPressed: _views.length >= localWorkspaceSavedViewLimit
                ? null
                : () => _addSavedView(),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('Add saved view'),
          ),
        const Divider(height: 32),
        Text('Dashboard slots', style: Theme.of(context).textTheme.titleMedium),
        const Text('Analytics cards are planned for Stage 088.'),
        for (var index = 0; index < _dashboard.length; index++)
          ListTile(
            key: ValueKey('s059-dashboard-slot-$index'),
            title: Text(
              _target(_dashboard[index])?.pageTitle ?? 'Unavailable page',
            ),
            trailing: IconButton(
              onPressed: () => setState(() => _dashboard.removeAt(index)),
              icon: const Icon(Icons.remove_circle_outline),
            ),
          ),
        DropdownButtonFormField<String>(
          key: const ValueKey('s059-dashboard-add-route'),
          decoration: const InputDecoration(labelText: 'Add page slot'),
          items: [
            for (final target in widget.targets.where(
              (item) => !_dashboard.contains(item.routeId),
            ))
              DropdownMenuItem(
                value: target.routeId,
                child: Text(target.pageTitle),
              ),
          ],
          onChanged: (routeId) {
            if (routeId != null &&
                _dashboard.length < localWorkspaceDashboardSlotLimit) {
              setState(() => _dashboard.add(routeId));
            }
          },
        ),
        if (_error != null)
          Text(_error!, key: const ValueKey('s059-save-error')),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey('s059-workspace-save'),
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(_saving ? 'Saving' : 'Save workspace'),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    if (_leaveRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveRoute!);
      WorkspaceSectionLeaveGuard.unregister(_leaveRoute!);
    }
    _title.dispose();
    super.dispose();
  }

  Future<void> _addSavedView() async {
    final view = await showDialog<LocalWorkspaceSavedView>(
      context: context,
      builder: (context) {
        String? selected;
        final title = TextEditingController();
        final search = TextEditingController();
        return AlertDialog(
          title: const Text('Create saved view'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('s059-saved-view-title'),
                controller: title,
                decoration: const InputDecoration(labelText: 'View name'),
              ),
              TextField(
                key: const ValueKey('s059-saved-view-search'),
                controller: search,
                maxLength: 256,
                decoration: const InputDecoration(labelText: 'Search text'),
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('s059-saved-view-route'),
                decoration: const InputDecoration(labelText: 'Page'),
                items: [
                  for (final target in widget.targets)
                    DropdownMenuItem(
                      value: target.routeId,
                      child: Text(target.pageTitle),
                    ),
                ],
                onChanged: (value) => selected = value,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('s059-saved-view-create'),
              onPressed: () => Navigator.pop(
                context,
                LocalWorkspaceSavedView(
                  id: 'view-${DateTime.now().microsecondsSinceEpoch}',
                  title: title.text.trim(),
                  routeId: selected ?? '',
                  search: search.text,
                ),
              ),
              child: const Text('Create view'),
            ),
          ],
        );
      },
    );
    if (view == null || view.title.isEmpty || view.routeId.isEmpty) return;
    setState(() => _views.add(view));
  }
}

class LocalWorkspaceSavedViewPage extends StatefulWidget {
  const LocalWorkspaceSavedViewPage({
    required this.store,
    required this.applicationService,
    required this.scope,
    required this.view,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService applicationService;
  final RecordScope scope;
  final LocalWorkspaceSavedView view;

  @override
  State<LocalWorkspaceSavedViewPage> createState() =>
      _LocalWorkspaceSavedViewPageState();
}

class _LocalWorkspaceSavedViewPageState
    extends State<LocalWorkspaceSavedViewPage>
    with WidgetsBindingObserver {
  static const _resultLimit = 50;
  List<LocalExtensionRecord> _records = const [];
  List<String> _columns = const [];
  bool _loading = true;
  bool _overflow = false;
  String? _pageTitle;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final catalog = LocalApplicationNavigationCatalog(widget.store);
      final target = await catalog.resolveTarget(widget.view.routeId);
      if (target == null) throw StateError('Unavailable saved view.');
      final extension = await widget.store.getExtension(target.moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw StateError('Unavailable saved view.');
      }
      final bundle = await widget.store.readInstalledBundle(target.moduleId);
      final matches = bundle.docTypes.where(
        (item) => item.name == target.docTypeName,
      );
      if (matches.length != 1 || !matches.single.operations.contains('read')) {
        throw StateError('Unavailable saved view.');
      }
      final definition = matches.single;
      final readable = await widget.applicationService.listReadableLocalFields(
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
      );
      final columns = definition.listColumns
          .where(
            (name) =>
                readable.contains(name) &&
                definition.fields.any((field) => field.name == name),
          )
          .toList(growable: false);
      final records = await widget.applicationService.listRecords(
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        scope: widget.scope,
        search: widget.view.search,
        limit: _resultLimit,
        readableFields: readable,
      );
      final overflow = records.length == _resultLimit
          ? (await widget.applicationService.listRecords(
              moduleId: target.moduleId,
              docTypeName: target.docTypeName,
              scope: widget.scope,
              search: widget.view.search,
              offset: _resultLimit,
              limit: 1,
              readableFields: readable,
            )).isNotEmpty
          : false;
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = records;
        _columns = columns;
        _pageTitle = definition.pageTitle;
        _overflow = overflow;
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = const [];
        _columns = const [];
        _loading = false;
        _error = 'This saved view is unavailable under the current policy.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.view.title)),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text(_error!))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                _pageTitle ?? '',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (widget.view.search.isNotEmpty)
                Text('Search: ${widget.view.search}'),
              if (_records.isEmpty) const Text('No matching records.'),
              for (final record in _records)
                Card(
                  child: ListTile(
                    title: Text(
                      _columns
                          .map(
                            (field) => record.values[field]?.toString() ?? '',
                          )
                          .where((value) => value.isNotEmpty)
                          .join(' · '),
                    ),
                  ),
                ),
              if (_overflow)
                const Text('Showing the first 50 authorized records.'),
            ],
          ),
  );
}
