import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, FrameTiming;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../database/app_database.dart';
import '../localization/app_localization.dart';

/// Local presentation preference only; it is never authorization state.
abstract interface class VentioSidebarPreferences {
  Future<bool> load(String scope);
  Future<void> save(String scope, bool pinned);
}

class _FileSidebarPreferences implements VentioSidebarPreferences {
  const _FileSidebarPreferences();

  Future<File> _file(String scope) async {
    final directory = await ventioApplicationSupportDirectory();
    final digest = sha256.convert(utf8.encode(scope));
    return File(p.join(directory.path, 'sidebar-$digest.txt'));
  }

  @override
  Future<bool> load(String scope) async {
    final file = await _file(scope);
    return await file.exists() &&
        (await file.readAsString()).trim() == 'pinned';
  }

  @override
  Future<void> save(String scope, bool pinned) async {
    final file = await _file(scope);
    await file.parent.create(recursive: true);
    await file.writeAsString(pinned ? 'pinned' : 'auto', flush: true);
  }
}

/// Navigation sections are supplied by the authenticated workspace. Shortcuts
/// call existing guarded operations; neither the shell nor a menu grants access.
class VentioWorkspaceSection {
  const VentioWorkspaceSection({
    required this.id,
    required this.label,
    required this.icon,
    required this.builder,
    this.parentId,
    this.onOpen,
  });

  final String id;
  final String label;
  final IconData icon;
  final WidgetBuilder builder;
  final String? parentId;
  final VoidCallback? onOpen;
}

/// Optional route-specific leave policy. Unknown routes retain the generic
/// confirmation; security-required route removal never waits for consent.
class WorkspaceRouteLeaveGuard {
  static final _guards = Expando<Future<bool> Function()>();

  static void register(Route<dynamic> route, Future<bool> Function() guard) {
    _guards[route] = guard;
  }

  static void unregister(Route<dynamic> route) {
    _guards[route] = null;
  }

  static Future<bool> Function()? forRoute(Route<dynamic> route) =>
      _guards[route];
}

/// Section-level leave policy for a root page that is replaced in place.
/// Unlike a route guard, it must never pop the root route.
class WorkspaceSectionLeaveGuard {
  static final _guards = Expando<Future<bool> Function()>();

  static void register(Route<dynamic> route, Future<bool> Function() guard) {
    _guards[route] = guard;
  }

  static void unregister(Route<dynamic> route) {
    _guards[route] = null;
  }

  static Future<bool> Function()? forRoute(Route<dynamic> route) =>
      _guards[route];
}

class VentioWorkspaceShell extends StatefulWidget {
  const VentioWorkspaceShell({
    required this.sections,
    required this.authorizeSection,
    required this.connectionLabel,
    required this.connectionIcon,
    required this.onRefresh,
    this.onSignOut,
    this.navigatorKey,
    this.accountLabel,
    this.authorizationRevision,
    this.navigationRevision,
    this.shouldResetAfterAuthorizationFailure,
    this.authorizeResumedSection,
    this.tryAuthorizeUnchangedResume,
    this.onResumeRecheckFinished,
    this.sidebarPreferenceScope,
    this.sidebarPreferences = const _FileSidebarPreferences(),
    super.key,
  }) : assert(sections.length > 0);

  final List<VentioWorkspaceSection> sections;
  final Future<void> Function(String sectionId) authorizeSection;
  final String connectionLabel;
  final IconData connectionIcon;
  final VoidCallback onRefresh;
  final VoidCallback? onSignOut;
  final GlobalKey<NavigatorState>? navigatorKey;
  final String? accountLabel;
  final String? authorizationRevision;
  final String? navigationRevision;
  final bool Function(Object error)? shouldResetAfterAuthorizationFailure;
  final Future<void> Function(String sectionId)? authorizeResumedSection;
  final bool Function(String sectionId)? tryAuthorizeUnchangedResume;
  final VoidCallback? onResumeRecheckFinished;
  final String? sidebarPreferenceScope;
  final VentioSidebarPreferences sidebarPreferences;

  static void selectSection(BuildContext context, String id) {
    context.findAncestorStateOfType<_VentioWorkspaceShellState>()?._select(id);
  }

  @override
  State<VentioWorkspaceShell> createState() => _VentioWorkspaceShellState();
}

class _VentioWorkspaceShellState extends State<VentioWorkspaceShell>
    with WidgetsBindingObserver {
  String _selected = 'home';
  String? _openedSectionId;
  int _navigationGeneration = 0;
  static const double _headerHeight = 60;
  static const double _sidebarWidth = 244;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _workspaceFocus = FocusNode(debugLabel: 'Workspace shell');
  final _navigationFocus = FocusNode(debugLabel: 'Workspace navigation');
  final _menuFocus = FocusNode(debugLabel: 'Open navigation');
  bool _pinned = false;
  final ValueNotifier<bool> _sidebarVisibility = ValueNotifier(false);
  bool get _sidebarOpen => _sidebarVisibility.value;
  int _preferenceGeneration = 0;
  Future<void> _preferenceWrites = Future<void>.value();
  bool _appExitRequestInProgress = false;
  bool _authorizationBlocked = false;
  bool _authorizationCheckRunning = false;
  int _authorizationCheckGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    assert(() {
      WidgetsBinding.instance.addTimingsCallback(_debugFrameTimings);
      return true;
    }());
    _loadSidebarPreference();
  }

  // Debug only: report bounded batches of slow frames, without data or IDs.
  void _debugFrameTimings(List<FrameTiming> timings) {
    if (!mounted) return;
    final slow = timings.where((frame) =>
        frame.buildDuration.inMicroseconds > 16667 ||
        frame.rasterDuration.inMicroseconds > 16667 ||
        frame.totalSpan.inMicroseconds > 33000).toList();
    if (slow.isEmpty) return;
    slow.sort((a, b) => b.totalSpan.compareTo(a.totalSpan));
    for (final frame in slow.take(3)) {
      debugPrint('[VENTIO-PERF] frame buildMs=${frame.buildDuration.inMilliseconds} '
          'rasterMs=${frame.rasterDuration.inMilliseconds} '
          'totalMs=${frame.totalSpan.inMilliseconds} '
          'slowFrames=${slow.length}/${timings.length}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    assert(() {
      debugPrint('[VENTIO-FOCUS] shell lifecycle=$state');
      return true;
    }());
    if (state == AppLifecycleState.resumed) {
      // A synchronous positive proof of unchanged session and database
      // state can preserve the already-authorized frame. Never unmask a
      // blocked workspace or skip a pending authorization check.
      var unchanged = false;
      if (!_authorizationBlocked && !_authorizationCheckRunning && !_switching) {
        try {
          unchanged = widget.tryAuthorizeUnchangedResume?.call(
            _authorizationTarget,
          ) ?? false;
        } on Object {
          unchanged = false;
        }
      }
      if (unchanged) {
        assert(() {
          debugPrint('[VENTIO-FOCUS] synchronous resume accepted; no cover');
          return true;
        }());
        widget.onResumeRecheckFinished?.call();
        return;
      }
      unawaited(_recheckCurrentSection(fromResume: true));
    }
  }

  String get _authorizationTarget {
    if (_navigatorKey.currentState?.canPop() == true &&
        _openedSectionId != null) {
      return _openedSectionId!;
    }
    return _current.id;
  }

  Future<void> _recheckCurrentSection({bool fromResume = false}) async {
    final stopwatch = Stopwatch()..start();
    assert(() {
      debugPrint('[VENTIO-FOCUS] shell recheck start');
      return true;
    }());
    final sectionId = _authorizationTarget;
    final generation = _navigationGeneration;
    final checkGeneration = ++_authorizationCheckGeneration;
    _scaffoldKey.currentState?.closeDrawer();
    if (mounted) {
      setState(() {
        _authorizationBlocked = true;
        _authorizationCheckRunning = true;
      });
    }
    try {
      final authorize = fromResume
          ? widget.authorizeResumedSection ?? widget.authorizeSection
          : widget.authorizeSection;
      await authorize(sectionId);
      assert(() {
        debugPrint(
          '[VENTIO-FOCUS] shell authorization accepted '
          'elapsedMs=${stopwatch.elapsedMilliseconds}',
        );
        return true;
      }());
    } on Object catch (error) {
      assert(() {
        debugPrint('[VENTIO-FOCUS] shell authorization failed type=${error.runtimeType}');
        return true;
      }());
      if (!mounted || checkGeneration != _authorizationCheckGeneration) return;
      if (generation != _navigationGeneration) return;
      if (sectionId != _authorizationTarget) {
        setState(() {
          _authorizationBlocked = false;
          _authorizationCheckRunning = false;
        });
        unawaited(_recheckCurrentSection(fromResume: fromResume));
        return;
      }
      if (_shouldResetAfterAuthorizationFailure(error)) {
        _clearNavigationState();
      } else {
        setState(() {
          _authorizationBlocked = true;
          _authorizationCheckRunning = false;
        });
      }
      _finishResumeRecheck(fromResume);
      return;
    }
    if (!mounted ||
        checkGeneration != _authorizationCheckGeneration ||
        generation != _navigationGeneration) {
      return;
    }
    if (sectionId != _authorizationTarget) {
      setState(() {
        _authorizationBlocked = false;
        _authorizationCheckRunning = false;
      });
      unawaited(_recheckCurrentSection(fromResume: fromResume));
      return;
    }
    if (mounted) {
      setState(() {
        _authorizationBlocked = false;
        _authorizationCheckRunning = false;
      });
      _finishResumeRecheck(fromResume);
    }
  }

  void _finishResumeRecheck(bool fromResume) {
    if (!fromResume || !mounted) return;
    final generation = _authorizationCheckGeneration;
    // Paint the result of the live access check before starting optional
    // workspace refresh and housekeeping, which can contend for local I/O.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          generation == _authorizationCheckGeneration &&
          !_authorizationCheckRunning &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        widget.onResumeRecheckFinished?.call();
      }
    });
  }

  Future<void> _refreshWorkspace() async {
    final sectionId = _authorizationTarget;
    final generation = _navigationGeneration;
    final checkGeneration = ++_authorizationCheckGeneration;
    _scaffoldKey.currentState?.closeDrawer();
    if (mounted) {
      setState(() {
        _authorizationBlocked = true;
        _authorizationCheckRunning = true;
      });
    }
    try {
      await widget.authorizeSection(sectionId);
    } on Object catch (error) {
      if (!mounted || checkGeneration != _authorizationCheckGeneration) return;
      if (generation != _navigationGeneration) return;
      if (sectionId != _authorizationTarget) {
        setState(() {
          _authorizationBlocked = false;
          _authorizationCheckRunning = false;
        });
        unawaited(_recheckCurrentSection());
        return;
      }
      if (_shouldResetAfterAuthorizationFailure(error)) {
        _clearNavigationState();
      } else {
        setState(() {
          _authorizationBlocked = true;
          _authorizationCheckRunning = false;
        });
      }
      return;
    }
    if (!mounted ||
        generation != _navigationGeneration ||
        checkGeneration != _authorizationCheckGeneration) {
      return;
    }
    if (sectionId != _authorizationTarget) {
      setState(() {
        _authorizationBlocked = false;
        _authorizationCheckRunning = false;
      });
      unawaited(_recheckCurrentSection());
      return;
    }
    if (mounted) {
      setState(() {
        _authorizationBlocked = false;
        _authorizationCheckRunning = false;
      });
      widget.onRefresh();
    }
  }

  bool _shouldResetAfterAuthorizationFailure(Object error) =>
      widget.shouldResetAfterAuthorizationFailure?.call(error) ?? true;

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    if (!Platform.isWindows) return AppExitResponse.exit;
    if (!mounted) return AppExitResponse.exit;
    if (_appExitRequestInProgress || _switching) {
      return AppExitResponse.cancel;
    }
    _appExitRequestInProgress = true;
    final generation = _navigationGeneration;
    try {
      final navigator = _navigatorKey.currentState;
      final rootNavigator = Navigator.of(context, rootNavigator: true);
      if (!identical(rootNavigator, navigator) && rootNavigator.canPop()) {
        // Routes above the workspace on the root Navigator have their own
        // lifecycle. Do not close behind an unreviewed modal or editor.
        return AppExitResponse.cancel;
      }
      while (navigator != null && mounted) {
        while (navigator.canPop() && mounted) {
          final route = _currentRoute(navigator);
          if (route == null) return AppExitResponse.cancel;
          final guard = WorkspaceRouteLeaveGuard.forRoute(route);
          if (guard == null && route is PopupRoute<dynamic>) {
            return AppExitResponse.cancel;
          }
          // An unknown page is not necessarily read-only. Match the sidebar
          // fallback rather than silently destroying possible unsaved work.
          final leave = guard != null
              ? await guard()
              : await showDialog<bool>(
                      context: navigator.context,
                      useRootNavigator: false,
                      builder: (dialogContext) => AlertDialog(
                        title: const VentioText(
                          'native.ui.navigation_leave_page_title',
                        ),
                        content: const VentioText(
                          'native.ui.navigation_leave_page_warning',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            child: const VentioText(
                              'native.ui.navigation_stay',
                            ),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const VentioText(
                              'native.ui.navigation_leave_page',
                            ),
                          ),
                        ],
                      ),
                    ) ==
                    true;
          if (!mounted || generation != _navigationGeneration) {
            // A security-required navigation reset must never be held open by
            // a user-facing confirmation.
            return AppExitResponse.exit;
          }
          if (!leave) return AppExitResponse.cancel;
          if (identical(_currentRoute(navigator), route) &&
              navigator.canPop()) {
            navigator.pop();
          }
        }
        final rootRoute = _currentRoute(navigator);
        final sectionGuard = rootRoute == null
            ? null
            : WorkspaceSectionLeaveGuard.forRoute(rootRoute);
        if (sectionGuard == null) break;
        final leave = await sectionGuard();
        if (!mounted || generation != _navigationGeneration) {
          return AppExitResponse.exit;
        }
        if (!leave) return AppExitResponse.cancel;
        if (identical(_currentRoute(navigator), rootRoute) &&
            !navigator.canPop()) {
          break;
        }
        // A section policy may remove its route. Re-run the stack walk so no
        // newly exposed draft bypasses its own route policy.
      }
      return AppExitResponse.exit;
    } on Object {
      // A failed prompt or save must keep Windows from discarding a draft.
      // A generation change indicates an immediate security/navigation reset.
      return generation == _navigationGeneration
          ? AppExitResponse.cancel
          : AppExitResponse.exit;
    } finally {
      _appExitRequestInProgress = false;
    }
  }

  void _clearNavigationState() {
    if (!mounted) return;
    final generation = ++_navigationGeneration;
    _authorizationCheckGeneration++;
    setState(() {
      _openedSectionId = null;
      _selected = widget.sections.first.id;
      _authorizationBlocked = false;
      _authorizationCheckRunning = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _navigationGeneration) return;
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    });
  }

  Future<void> _loadSidebarPreference() async {
    final generation = ++_preferenceGeneration;
    final scope = widget.sidebarPreferenceScope;
    if (scope == null) return;
    try {
      final pinned = await widget.sidebarPreferences.load(scope);
      if (!mounted || generation != _preferenceGeneration) return;
      setState(() {
        _pinned = pinned;
      });
    } catch (_) {
      // An unreadable optional preference must not block workspace access.
    }
  }

  void _setPinned(bool value) {
    ++_preferenceGeneration;
    setState(() {
      _pinned = value;
      _sidebarVisibility.value = false;
    });
    if (!value && (_navigationFocus.hasFocus || _menuFocus.hasFocus)) {
      _workspaceFocus.requestFocus();
    }
    final scope = widget.sidebarPreferenceScope;
    if (scope == null) return;
    final store = widget.sidebarPreferences;
    // Serialize rapid pin/unpin actions so the last choice wins on disk.
    _preferenceWrites = _preferenceWrites.then((_) async {
      try {
        await store.save(scope, value);
      } catch (_) {
        if (mounted && widget.sidebarPreferenceScope == scope) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: VentioText('native.ui.sidebar_preference_save_failed'),
            ),
          );
        }
      }
    });
  }

  void _openSidebar() {
    if (!mounted || _authorizationBlocked) return;
    _sidebarVisibility.value = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sidebarOpen && !_authorizationBlocked) {
        _navigationFocus.requestFocus();
      }
    });
  }

  void _closeSidebar() {
    if (!mounted || !_sidebarOpen) return;
    _sidebarVisibility.value = false;
    if (_navigationFocus.hasFocus || _menuFocus.hasFocus) {
      // Return keyboard focus to the shell rather than leave the menu
      // button visually highlighted after dismissal. Tab and Ctrl+B
      // remain available; a focused record control is left untouched.
      _workspaceFocus.requestFocus();
    }
  }

  void _toggleNavigation(bool drawer, bool pinned) {
    if (_authorizationBlocked) return;
    if (drawer) {
      final scaffold = _scaffoldKey.currentState;
      if (scaffold?.isDrawerOpen == true) {
        scaffold?.closeDrawer();
      } else {
        scaffold?.openDrawer();
      }
    } else if (pinned) {
      _navigationFocus.requestFocus();
    } else if (_sidebarOpen) {
      _closeSidebar();
    } else {
      _openSidebar();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    assert(() {
      WidgetsBinding.instance.removeTimingsCallback(_debugFrameTimings);
      return true;
    }());
    _sidebarVisibility.dispose();
    _workspaceFocus.dispose();
    _navigationFocus.dispose();
    _menuFocus.dispose();
    super.dispose();
  }

  bool _switching = false;
  final _expanded = <String>{'applications', 'workspaces'};
  final _localNavigatorKey = GlobalKey<NavigatorState>();
  GlobalKey<NavigatorState> get _navigatorKey =>
      widget.navigatorKey ?? _localNavigatorKey;

  VentioWorkspaceSection? _section(String id) {
    for (final section in widget.sections) {
      if (section.id == id) return section;
    }
    return null;
  }

  VentioWorkspaceSection get _current =>
      _section(_selected) ?? widget.sections.first;

  Route<dynamic>? _currentRoute(NavigatorState navigator) {
    Route<dynamic>? current;
    navigator.popUntil((route) {
      current = route;
      return true;
    });
    return current;
  }

  Future<void> _select(String id, {bool drawer = false}) async {
    if (_switching || _authorizationBlocked) return;
    if (drawer) _scaffoldKey.currentState?.closeDrawer();
    final requested = _section(id);
    if (requested == null) return;
    final destination = requested.onOpen == null
        ? requested.id
        : requested.parentId;
    if (destination == null || _section(destination) == null) {
      return;
    }
    _switching = true;
    final generation = _navigationGeneration;
    Stopwatch? navigationClock;
    var authorizationMs = 0;
    var authorizationCalls = 0;
    var dispatched = false;
    assert(() {
      navigationClock = Stopwatch()..start();
      return true;
    }());
    Future<void> authorize() async {
      final clock = navigationClock;
      if (clock == null) {
        await widget.authorizeSection(id);
        return;
      }
      final started = clock.elapsedMicroseconds;
      authorizationCalls++;
      try {
        await widget.authorizeSection(id);
      } finally {
        authorizationMs += clock.elapsedMicroseconds - started;
      }
    }
    try {
      final initialNavigator = _navigatorKey.currentState;
      final initialRoot = initialNavigator == null
          ? null
          : _currentRoute(initialNavigator);
      // A direct root switch has no asynchronous leave confirmation or
      // route removal before the final authorization. Avoid an identical
      // preliminary check in that case; the final check remains mandatory.
      final directSwitch = destination != _current.id &&
          initialNavigator != null &&
          !initialNavigator.canPop() &&
          initialRoot != null &&
          WorkspaceSectionLeaveGuard.forRoute(initialRoot) == null;
      if (!directSwitch) {
        try {
          await authorize();
        } on Object {
          await _recheckCurrentSection();
          return;
        }
      }
      if (!mounted || generation != _navigationGeneration) return;
      if (destination == _current.id && requested.onOpen == null) {
        _closeSidebar();
        return;
      }
      final navigator = _navigatorKey.currentState;
      Route<dynamic>? rootRouteAfterUnwind;
      if (navigator != null) {
        while (navigator.canPop() &&
            mounted &&
            generation == _navigationGeneration) {
          final current = _currentRoute(navigator);
          if (current == null) break;
          final guard = WorkspaceRouteLeaveGuard.forRoute(current);
          if (guard != null) {
            final leave = await guard();
            if (!leave || !mounted || generation != _navigationGeneration) {
              return;
            }
            if (!identical(_currentRoute(navigator), current)) continue;
          } else {
            final leave = await showDialog<bool>(
              context: context,
              useRootNavigator: false,
              builder: (context) => AlertDialog(
                title: const VentioText(
                  'native.ui.navigation_leave_page_title',
                ),
                content: const VentioText(
                  'native.ui.navigation_leave_page_warning',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const VentioText('native.ui.navigation_stay'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const VentioText('native.ui.navigation_leave_page'),
                  ),
                ],
              ),
            );
            if (leave != true ||
                !mounted ||
                generation != _navigationGeneration) {
              return;
            }
            if (!identical(_currentRoute(navigator), current)) continue;
          }
          // Recheck destination access before each route is removed.
          try {
            await authorize();
          } on Object {
            if (mounted && generation == _navigationGeneration) {
              await _recheckCurrentSection();
            }
            return;
          }
          if (!mounted || generation != _navigationGeneration) return;
          if (identical(_currentRoute(navigator), current) &&
              navigator.canPop()) {
            navigator.pop();
          }
        }
        final rootRoute = _currentRoute(navigator);
        rootRouteAfterUnwind = rootRoute;
        final sectionGuard = rootRoute == null
            ? null
            : WorkspaceSectionLeaveGuard.forRoute(rootRoute);
        if (sectionGuard != null) {
          final leave = await sectionGuard();
          if (!leave || !mounted || generation != _navigationGeneration) {
            return;
          }
        }
        if (!identical(_currentRoute(navigator), rootRoute)) return;
      }
      // Resolve again after the confirmation: permissions may have changed.
      final currentRequest = _section(id);
      if (!mounted ||
          generation != _navigationGeneration ||
          currentRequest == null ||
          _section(destination) == null) {
        return;
      }
      try {
        await authorize();
      } on Object {
        if (mounted && generation == _navigationGeneration) {
          await _recheckCurrentSection();
        }
        return;
      }
      if (!mounted ||
          generation != _navigationGeneration ||
          (navigator != null &&
              !identical(_currentRoute(navigator), rootRouteAfterUnwind))) {
        return;
      }
      _authorizationCheckGeneration++;
      _navigationGeneration++;
      setState(() {
        _selected = destination;
        _openedSectionId = currentRequest.onOpen == null
            ? null
            : currentRequest.id;
        _authorizationBlocked = false;
        _authorizationCheckRunning = false;
        if (currentRequest.parentId != null) {
          _expanded.add(currentRequest.parentId!);
        }
        if (widget.sections.any((item) => item.parentId == destination)) {
          _expanded.add(destination);
        }
      });
      _closeSidebar();
      currentRequest.onOpen?.call();
      dispatched = true;
      assert(() {
        final clock = navigationClock!;
        final dispatchedGeneration = _navigationGeneration;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || dispatchedGeneration != _navigationGeneration) return;
          debugPrint('[VENTIO-PERF] navigation firstFrameMs=${clock.elapsedMilliseconds} '
              'authorizationMs=${authorizationMs / 1000} '
              'authorizationCalls=$authorizationCalls');
        });
        return true;
      }());
    } finally {
      assert(() {
        debugPrint('[VENTIO-PERF] navigation dispatched=$dispatched '
            'dispatchMs=${navigationClock!.elapsedMilliseconds} '
            'authorizationMs=${authorizationMs / 1000} '
            'authorizationCalls=$authorizationCalls');
        return true;
      }());
      _switching = false;
    }
  }

  @override
  void didUpdateWidget(covariant VentioWorkspaceShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sidebarPreferenceScope != widget.sidebarPreferenceScope) {
      _pinned = false;
      _sidebarVisibility.value = false;
      _loadSidebarPreference();
    }
    final removed =
        _section(_selected) == null ||
        (_openedSectionId != null &&
            _navigatorKey.currentState?.canPop() == true &&
            _section(_openedSectionId!) == null);
    final authorizationChanged =
        oldWidget.authorizationRevision != widget.authorizationRevision;
    if (removed || authorizationChanged) {
      final generation = ++_navigationGeneration;
      _authorizationCheckGeneration++;
      _selected = widget.sections.first.id;
      _openedSectionId = null;
      _authorizationBlocked = false;
      _authorizationCheckRunning = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _navigationGeneration) return;
        _navigatorKey.currentState?.popUntil((route) => route.isFirst);
      });
    } else if (oldWidget.navigationRevision != widget.navigationRevision) {
      // Catalog and preference updates are not session revocation. Reauthorize
      // the current target without discarding its route on a successful check.
      final generation = _navigationGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _navigationGeneration) {
          unawaited(_recheckCurrentSection());
        }
      });
    }
  }

  Widget _navItem(
    BuildContext context,
    VentioWorkspaceSection section, {
    required bool drawer,
  }) {
    final colors = Theme.of(context).colorScheme;
    final selected = _current.id == section.id;
    final hasChildren = widget.sections.any(
      (item) => item.parentId == section.id,
    );
    final item = Material(
      key: ValueKey('workspace-item-${section.id}'),
      color: selected ? colors.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: [
          Expanded(
            child: ListTile(
              key: ValueKey('workspace-nav-${section.id}'),
              dense: true,
              visualDensity: VisualDensity.compact,
              minLeadingWidth: 20,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              selected: selected,
              selectedColor: colors.onPrimaryContainer,
              leading: Icon(section.icon, size: 20),
              title: Text(
                section.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              onTap: () => _select(section.id, drawer: drawer),
            ),
          ),
          if (hasChildren)
            IconButton(
              key: ValueKey('workspace-group-${section.id}'),
              tooltip: _expanded.contains(section.id)
                  ? 'Collapse ${section.label}'
                  : 'Expand ${section.label}',
              iconSize: 17,
              onPressed: () => setState(() {
                if (!_expanded.remove(section.id)) _expanded.add(section.id);
              }),
              icon: Icon(
                _expanded.contains(section.id)
                    ? Icons.expand_more
                    : Icons.chevron_right,
              ),
            ),
        ],
      ),
    );
    // ListTile supplies its own button semantics. Do not layer another
    // selected/button semantics node around a changing navigation subtree.
    return Padding(
      key: ValueKey('workspace-nav-slot-${section.id}'),
      padding: EdgeInsets.only(
        bottom: 3,
        left: section.parentId != null ? 12 : 0,
      ),
      child: item,
    );
  }

  Widget _navigation(
    BuildContext context, {
    required bool drawer,
    required bool canPin,
  }) {
    final colors = Theme.of(context).colorScheme;
    final visibleSections = widget.sections.where((section) =>
        section.parentId == null || _expanded.contains(section.parentId)).toList();
    return Material(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            key: const ValueKey('workspace-sidebar-header'),
            height: _headerHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Image.asset(
                    'assets/branding/ventio_symbol.png',
                    width: 30,
                    height: 30,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.view_in_ar_outlined,
                      color: colors.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: VentioText(
                      'native.ui.product_name',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (canPin)
                    IconButton(
                      key: const ValueKey('workspace-pin-sidebar'),
                      tooltip: _pinned
                          ? 'Unpin sidebar (auto-hide)'
                          : 'Pin sidebar',
                      color: _pinned ? colors.primary : colors.onSurfaceVariant,
                      icon: Icon(
                        _pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        size: 20,
                      ),
                      onPressed: () => _setPinned(!_pinned),
                    ),
                  if (drawer)
                    IconButton(
                      tooltip: context.ventioText('native.ui.close_navigation'),
                      onPressed: () => _scaffoldKey.currentState?.closeDrawer(),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
            child: Text(
              context.ventioText('native.ui.workspace_section_title'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                letterSpacing: 1.2,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: const PageStorageKey('ventio-sidebar'),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: visibleSections.length,
              itemBuilder: (context, index) =>
                  _navItem(context, visibleSections[index], drawer: drawer),
              findChildIndexCallback: (key) {
                final index = visibleSections.indexWhere((section) =>
                    key == ValueKey('workspace-nav-slot-${section.id}'));
                return index < 0 ? null : index;
              },
            ),
          ),
          if (!drawer && !(_pinned && canPin)) ...[
            const Divider(height: 1),
            IconButton(
              key: const ValueKey('workspace-hide-navigation'),
              tooltip: context.ventioText('native.ui.hide_navigation'),
              onPressed: _closeSidebar,
              icon: const Icon(Icons.keyboard_double_arrow_left),
            ),
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _header(
    BuildContext context, {
    required bool drawer,
    required bool pinned,
    required bool showStatus,
  }) {
    final colors = Theme.of(context).colorScheme;
    final parent = _current.parentId == null
        ? null
        : _section(_current.parentId!);
    final online = widget.connectionLabel.startsWith('Online');
    final account = widget.accountLabel;
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    return Material(
      color: colors.surface,
      child: SizedBox(
        key: const ValueKey('workspace-page-header'),
        height: _headerHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              if (!pinned)
                IconButton(
                  key: const ValueKey('workspace-open-navigation'),
                  focusNode: _menuFocus,
                  tooltip: context.ventioText(
                    'native.ui.open_navigation_keyboard_shortcut',
                  ),
                  onPressed: () => _toggleNavigation(drawer, pinned),
                  icon: const Icon(Icons.menu),
                ),
              Expanded(
                child: Row(
                  children: [
                    if (parent != null && wide) ...[
                      Flexible(
                        child: TextButton(
                          onPressed: () => _select(parent.id),
                          child: Text(
                            parent.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                    Flexible(
                      child: Text(
                        _current.label,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: widget.connectionLabel,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: online
                        ? colors.tertiaryContainer
                        : colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.connectionIcon,
                        color: online
                            ? colors.onTertiaryContainer
                            : colors.onSurfaceVariant,
                        size: 18,
                      ),
                      if (showStatus) ...[
                        const SizedBox(width: 5),
                        Text(
                          widget.connectionLabel,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: context.ventioText('native.ui.refresh_workspace'),
                onPressed: _refreshWorkspace,
                icon: const Icon(Icons.refresh, size: 21),
              ),
              if (widget.onSignOut != null || _section('account') != null)
                PopupMenuButton<String>(
                  key: const ValueKey('workspace-account-menu'),
                  tooltip: context.ventioText('native.ui.account_menu'),
                  onSelected: (value) {
                    if (value == 'account') _select('account');
                    if (value == 'sign-out') widget.onSignOut?.call();
                  },
                  itemBuilder: (_) => [
                    if (_section('account') != null)
                      const PopupMenuItem(
                        value: 'account',
                        child: VentioText('native.ui.account_and_sign_in'),
                      ),
                    if (widget.onSignOut != null)
                      const PopupMenuItem(
                        value: 'sign-out',
                        child: VentioText('native.ui.sign_out'),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 15,
                          backgroundColor: colors.primaryContainer,
                          foregroundColor: colors.onPrimaryContainer,
                          child: const Icon(Icons.person_outline, size: 18),
                        ),
                        if (wide && account != null) ...[
                          const SizedBox(width: 7),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: Text(
                              account,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 17),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final drawer = constraints.maxWidth < 720;
      final canPin = constraints.maxWidth >= 960;
      final pinned = canPin && _pinned;
      final colors = Theme.of(context).colorScheme;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
              _toggleNavigation(drawer, pinned),
        },
        child: Focus(
          focusNode: _workspaceFocus,
          autofocus: true,
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape &&
                !drawer &&
                !pinned &&
                _sidebarOpen &&
                !_authorizationBlocked) {
              _closeSidebar();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            key: _scaffoldKey,
            drawer: drawer
                ? ExcludeFocus(
                    excluding: _authorizationBlocked,
                    child: IgnorePointer(
                      ignoring: _authorizationBlocked,
                      child: ExcludeSemantics(
                        excluding: _authorizationBlocked,
                        child: Drawer(
                          child: SafeArea(
                            child: _navigation(
                              context,
                              drawer: true,
                              canPin: false,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : null,
            body: SafeArea(
              child: Stack(
                children: [
                  ExcludeFocus(
                    excluding: _authorizationBlocked,
                    child: IgnorePointer(
                      ignoring: _authorizationBlocked,
                      child: ExcludeSemantics(
                        excluding: _authorizationBlocked,
                        child: Row(
                          children: [
                            SizedBox(width: pinned ? _sidebarWidth : 0),
                            Expanded(
                              key: const ValueKey('ventio-workspace-main'),
                              child: Column(
                                children: [
                                  _header(
                                    context,
                                    drawer: drawer,
                                    pinned: pinned,
                                    showStatus:
                                        constraints.maxWidth -
                                            (pinned ? _sidebarWidth : 0) >=
                                        740,
                                  ),
                                  const Divider(height: 1, thickness: 1),
                                  Expanded(
                                    child: _WorkspaceSectionScope(
                                      section: _current,
                                      child: Navigator(
                                        key: _navigatorKey,
                                        onGenerateRoute: (settings) =>
                                            MaterialPageRoute<void>(
                                              settings: settings,
                                              builder: (_) =>
                                                  const _WorkspaceRoot(),
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Visibility changes are local to the sidebar subtree.
                  // Dismissal must not rebuild the record Navigator above.
                  Positioned.fill(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _sidebarVisibility,
                      builder: (context, open, _) {
                        final visible = !drawer && (pinned || open);
                        return Stack(
                          children: [
                            if (visible && !pinned)
                              Positioned.fill(
                                child: ModalBarrier(
                                  color: Colors.transparent,
                                  dismissible: true,
                                  semanticsLabel: 'Close navigation',
                                  onDismiss: _closeSidebar,
                                ),
                              ),
                            Positioned(
                              left: 0,
                              top: 0,
                              bottom: 0,
                              width: _sidebarWidth,
                              child: Offstage(
                                offstage: !visible,
                                child: IgnorePointer(
                                  ignoring: !visible,
                                  child: ExcludeSemantics(
                                    excluding: !visible,
                                    child: ExcludeFocus(
                                      excluding: !visible,
                                      child: Focus(
                                        focusNode: _navigationFocus,
                                        child: Material(
                                          elevation: pinned ? 0 : 8,
                                          color: colors.surface,
                                          child: DecoratedBox(
                                            position: DecorationPosition.foreground,
                                            decoration: BoxDecoration(
                                              border: Border(
                                                right: BorderSide(
                                                  color: colors.outlineVariant,
                                                ),
                                              ),
                                            ),
                                            child: _navigation(
                                              context,
                                              drawer: false,
                                              canPin: canPin,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (_authorizationBlocked)
                    Positioned.fill(
                      child: ColoredBox(
                        color: colors.surface,
                        // Keep the security cover opaque until the live
                        // check completes, but show a failure and Retry
                        // only when authorization actually fails.
                        child: _authorizationCheckRunning
                            ? const Center(
                                child: SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const VentioText(
                                        'native.ui.navigation_recheck_failed',
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 16),
                                      FilledButton.icon(
                                        key: const ValueKey(
                                          'workspace-retry-authorization',
                                        ),
                                        onPressed: _refreshWorkspace,
                                        icon: const Icon(Icons.refresh),
                                        label: const VentioText(
                                          'native.ui.retry',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _WorkspaceSectionScope extends InheritedWidget {
  const _WorkspaceSectionScope({required this.section, required super.child});
  final VentioWorkspaceSection section;
  @override
  bool updateShouldNotify(_WorkspaceSectionScope oldWidget) =>
      oldWidget.section != section;
}

class _WorkspaceRoot extends StatelessWidget {
  const _WorkspaceRoot();
  @override
  Widget build(BuildContext context) {
    final section = context
        .dependOnInheritedWidgetOfExactType<_WorkspaceSectionScope>()!
        .section;
    Stopwatch? clock;
    assert(() {
      clock = Stopwatch()..start();
      return true;
    }());
    Widget child = section.builder(context);
    assert(() {
      if (clock!.elapsedMicroseconds >= 8000) {
        debugPrint('[VENTIO-PERF] rootBuilderMs=${clock!.elapsedMilliseconds}');
      }
      child = _DebugWorkspaceLayoutProbe(child: child);
      return true;
    }());
    return KeyedSubtree(
      key: ValueKey(section.id),
      child: child,
    );
  }
}

// Debug-only wrapper: measures layout of the root section, not raster or
// widget inflation. No additional layout passes or state changes.
class _DebugWorkspaceLayoutProbe extends SingleChildRenderObjectWidget {
  const _DebugWorkspaceLayoutProbe({required super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _DebugWorkspaceLayoutRenderBox();
}

class _DebugWorkspaceLayoutRenderBox extends RenderProxyBox {
  @override
  void performLayout() {
    final clock = Stopwatch()..start();
    super.performLayout();
    if (clock.elapsedMicroseconds >= 16000) {
      debugPrint('[VENTIO-PERF] workspaceLayoutMs=${clock.elapsedMilliseconds}');
    }
  }
}

class VentioWorkspaceAction extends StatelessWidget {
  const VentioWorkspaceAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.description,
    super.key,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        enabled: onPressed != null,
        onTap: onPressed,
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 20, color: colors.onPrimaryContainer),
        ),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
        subtitle: description == null ? null : Text(description!),
        trailing: Icon(
          Icons.chevron_right,
          size: 20,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Responsive wrap keeps cards natural-height instead of clipping long labels.
class VentioWorkspaceGrid extends StatelessWidget {
  const VentioWorkspaceGrid({
    required this.children,
    this.minCardWidth = 310,
    super.key,
  });
  final List<Widget> children;
  final double minCardWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final columns = ((constraints.maxWidth + gap) / (minCardWidth + gap))
          .floor()
          .clamp(1, 3);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children)
            SizedBox(key: child.key, width: width, child: child),
        ],
      );
    },
  );
}
