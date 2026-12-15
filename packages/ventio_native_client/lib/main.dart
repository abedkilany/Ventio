import 'dart:async';
import 'dart:io';
import 'src/application_manager/host_extension_packages.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import 'src/platform/localization/app_localization.dart';
import 'src/platform/appearance/ventio_theme.dart';
import 'src/platform/appearance/appearance_preferences.dart';
import 'src/platform/appearance/theme_mode_controller.dart';
import 'src/platform/system_settings/system_settings_store.dart';
import 'src/database/app_database.dart';
import 'src/diagnostics/local_diagnostics.dart';
import 'src/diagnostics/performance_probe.dart';
import 'src/application_manager/local_extension_store.dart';
import 'src/application_builder/extension_studio_page.dart';
import 'src/synchronization/client_pairing_page.dart';
import 'src/platform/onboarding/first_run_setup_page.dart';
import 'src/platform/onboarding/local_workspace_gate_page.dart';
import 'src/platform/workspaces/local_workspace_service.dart';
import 'src/platform/applications/local_application_service.dart';
import 'src/host/host_credentials.dart';
import 'host_credentials_flutter.dart';
import 'src/administration/account_sign_in.dart';
import 'src/host/host_setup_windows.dart';
import 'src/host/host_setup.dart';
import 'src/host/host_setup_page.dart';
import 'src/database/local_command_queue.dart';
import 'src/app/app_composition.dart';

Future<void> main(List<String> args) async {
  VentioPerformanceProbe.event('app.main.entered');
  WidgetsFlutterBinding.ensureInitialized();
  VentioPerformanceProbe.event('app.binding.ready');
  LocalDiagnosticsStore? localDiagnostics;
  try {
    localDiagnostics = await openDefaultLocalDiagnosticsStore();
  } catch (_) {
    // The native application continues to open if its diagnostics database is
    // unavailable; diagnostic persistence is best-effort.
  }
  _installFlutterUiFailureHandling(source: localDiagnostics);
  late final LocalApplicationRuntime runtime;
  try {
    runtime = await LocalApplicationComposition.compose(
      args,
      diagnosticEventSource: localDiagnostics,
    );
  } on WorkspaceLockDeniedException {
    await _exitAfterWorkspaceLockDenial(localDiagnostics);
    return;
  }
  runApp(
    VentioClientApp(
      queue: runtime.queue,
      extensionStore: runtime.extensionStore,
      credentialVault: runtime.credentialVault,
      diagnosticEventSource: runtime.diagnosticEventSource,
      forceHostSetup: runtime.forceHostSetup,
      standaloneMode: runtime.standaloneMode,
    ),
  );
  VentioPerformanceProbe.event('app.main_ui.ready');
}

Future<void> _exitAfterWorkspaceLockDenial(
  LocalDiagnosticsStore? diagnostics,
) async {
  try {
    stderr.writeln(WorkspaceLockDeniedException.diagnostic);
    await stderr.flush().timeout(const Duration(seconds: 2));
  } on Object {
    // Console diagnostics must not leave an unmounted Flutter process running.
  }
  try {
    await diagnostics?.close().timeout(const Duration(seconds: 2));
  } on Object {
    // Diagnostic cleanup is best-effort; exit remains bounded.
  }
  exit(1);
}

void _installFlutterUiFailureHandling({DiagnosticEventSource? source}) {
  final previousHandler = FlutterError.onError;
  FlutterError.onError = (details) {
    if (kDebugMode) {
      previousHandler?.call(details);
    }
    unawaited(
      _recordFlutterUiFailure(details.exception, details.stack, source: source),
    );
  };
  ErrorWidget.builder = (_) => const _UiRenderFailureFallback();
}

Future<void> _recordFlutterUiFailure(
  Object error,
  StackTrace? stack, {
  DiagnosticEventSource? source,
}) async {
  LocalDiagnosticsStore? store;
  try {
    if (source == null) store = await openDefaultLocalDiagnosticsStore();
    final eventSource = source ?? store!;
    final type = error.runtimeType.toString().replaceAll(
      RegExp(r'[^A-Za-z0-9_.]'),
      '',
    );
    final safeType = type.isEmpty
        ? 'Unknown'
        : type.substring(0, type.length > 80 ? 80 : type.length);
    final sourceFrames = _safeUiSourceFrames(stack);
    final frameSummary = sourceFrames.isEmpty
        ? ''
        : ' App frames: ${sourceFrames.join(', ')}.';
    await eventSource.record(
      LocalDiagnosticInput(
        code: 'UI_RENDER_FAILED',
        component: 'client.ui',
        category: ManagementDiagnosticCategory.apiExecution,
        severity: ManagementDiagnosticSeverity.error,
        retryable: true,
        messageKey: 'native.diagnostics.ui_render_failed',
        safeExplanation:
            'Ventio could not render a screen. '
            'Error type: $safeType.$frameSummary',
        recommendedAction:
            'Return to the workspace, open Local diagnostics, and share the sanitized export with its correlation reference.',
      ),
    );
  } catch (_) {
    // Diagnostics must never turn a UI failure into another app failure.
  } finally {
    try {
      await store?.close();
    } catch (_) {
      // A failed diagnostics close must not affect the workspace.
    }
  }
}

List<String> _safeUiSourceFrames(StackTrace? stack) {
  if (stack == null) return const [];
  final framePattern = RegExp(
    r'package:(ventio_native_client|ventio_core)/([A-Za-z0-9_./-]+\.dart):(\d+)(?::\d+)?',
  );
  final frames = <String>[];
  for (final line in stack.toString().split('\n')) {
    final match = framePattern.firstMatch(line);
    if (match == null) continue;
    final relativePath = match.group(2)!;
    if (relativePath.split('/').contains('..')) continue;
    final frame = '${match.group(1)}/$relativePath:${match.group(3)}';
    if (!frames.contains(frame)) frames.add(frame);
    if (frames.length == 3) break;
  }
  return List.unmodifiable(frames);
}

class _UiRenderFailureFallback extends StatelessWidget {
  const _UiRenderFailureFallback();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xfff4f8f7),
    child: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 40),
                  const SizedBox(height: 12),
                  const VentioText(
                    'native.ui.render_failure_title',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const VentioText(
                    'native.ui.render_failure_details',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back),
                    label: const VentioText('native.ui.return_to_workspace'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class VentioClientApp extends StatefulWidget {
  const VentioClientApp({
    required this.queue,
    required this.extensionStore,
    this.credentialVault,
    this.diagnosticEventSource,
    this.localizations,
    this.forceHostSetup = false,
    this.standaloneMode = false,
    super.key,
  });

  final LocalCommandQueue queue;
  final LocalExtensionStore extensionStore;
  final HostCredentialVault? credentialVault;
  final DiagnosticEventSource? diagnosticEventSource;
  final VentioLocalizationController? localizations;
  final bool forceHostSetup;
  final bool standaloneMode;

  @override
  State<VentioClientApp> createState() => _VentioClientAppState();
}

class _VentioClientAppState extends State<VentioClientApp> {
  final GlobalKey<NavigatorState> _accountNavigatorKey =
      GlobalKey<NavigatorState>();
  final NavigatorObserver _navigatorObserver = _ProbeNavigatorObserver();
  final VentioAppearanceController _appearance = VentioAppearanceController();
  final VentioThemeModeController _themeMode = VentioThemeModeController();
  late final VentioLocalizationController _localizations =
      widget.localizations ?? VentioLocalizationController();
  late bool _showHostSetup = widget.forceHostSetup;
  LocalWorkspaceSession? _localSession;
  late final HostCredentialBackend _localRememberStorage =
      PlatformHostCredentialBackend();
  bool get _supportsRememberedLocalOwner => Platform.isWindows;
  String _localRememberKey(String workspaceId) =>
      'ventio.local.owner.remember.v1.$workspaceId';
  bool _localSignOutPending = false;
  bool _showFirstRun = false;
  bool _startupReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAppearance());
    if (widget.standaloneMode) {
      if (_supportsRememberedLocalOwner) {
        unawaited(_restoreRememberedLocalOwner());
      } else {
        _startupReady = true;
      }
    } else {
      accountSessionInvalidated.addListener(_signOut);
      _enrollmentChanges = widget.credentialVault?.authorizationInvalidations
          .listen((_) => _signOut());
      _loadStartupState();
      _revocationTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(_retryPendingRevocations()),
      );
    }
  }

  Future<void> _loadAppearance() async {
    SystemSettingsRepository? settings;
    try {
      settings = await SystemSettingsStore.openDefault(
        factory: databaseFactoryForCurrentPlatform(),
      );
      await _themeMode.load(settings);
      await _appearance.load(settings);
    } on Object {
      // A damaged optional settings database must not block application start.
    } finally {
      try {
        await settings?.close();
      } on Object {
        // Optional settings cleanup must not prevent the root UI from opening.
      }
    }
  }

  Future<void> _restoreRememberedLocalOwner() async {
    LocalWorkspaceSession? restored;
    final store = widget.extensionStore;
    try {
      final workspace = await store.getLocalWorkspaceInfo();
      if (workspace != null) {
        final key = _localRememberKey(workspace.workspaceId);
        final token = await _localRememberStorage.read(key);
        if (token != null) {
          restored = await store.restoreRememberedOwnerGrant(token);
          if (restored == null) {
            try {
              await _localRememberStorage.delete(key);
            } on Object {
              // A rejected grant cannot authenticate, even if cleanup fails.
            }
          }
        }
      }
    } on Object {
      // Secure storage or grant restoration failure falls back to sign-in.
      restored = null;
    }
    if (!mounted) return;
    setState(() {
      _localSession = restored != null &&
              identical(restored, store.authenticatedLocalSession)
          ? restored
          : null;
      _startupReady = true;
    });
  }

  Future<bool> _forgetRememberedLocalOwner(String workspaceId) async {
    final key = _localRememberKey(workspaceId);
    final store = widget.extensionStore;
    var revoked = false;
    var removed = false;
    try {
      await store.forgetRememberedOwnerForCurrentSession();
      revoked = true;
    } on Object {
      try {
        final token = await _localRememberStorage.read(key);
        if (token != null) {
          await store.revokeRememberedOwnerGrant(token);
        }
        revoked = true;
      } on Object {
        // Still attempt removal from device storage.
      }
    }
    try {
      await _localRememberStorage.delete(key);
      removed = true;
    } on Object {
      // A successfully revoked database grant is no longer usable.
    }
    return revoked && removed;
  }

  Future<bool> _rememberLocalOwner(bool remember) async {
    final store = widget.extensionStore;
    final session = store.authenticatedLocalSession;
    if (!_supportsRememberedLocalOwner || session == null) return false;
    if (!remember) return _forgetRememberedLocalOwner(session.workspaceId);
    final key = _localRememberKey(session.workspaceId);
    String? token;
    try {
      token = await store.issueRememberedOwnerGrant();
      if (!identical(session, store.authenticatedLocalSession)) {
        await store.revokeRememberedOwnerGrant(token);
        return false;
      }
      await _localRememberStorage.write(key, token);
      if (!identical(session, store.authenticatedLocalSession)) {
        await store.revokeRememberedOwnerGrant(token);
        await _localRememberStorage.delete(key);
        return false;
      }
      return true;
    } on Object {
      if (token != null) {
        try {
          await store.revokeRememberedOwnerGrant(token);
        } on Object {
          // Never log the bearer credential.
        }
      }
      try {
        await _localRememberStorage.delete(key);
      } on Object {
        // Password authentication remains available.
      }
      return false;
    }
  }

  void _signedInLocally(LocalWorkspaceSession session) {
    if (!mounted ||
        !identical(session, widget.extensionStore.authenticatedLocalSession)) return;
    setState(() => _localSession = session);
  }

  void _signOutLocally() {
    if (_localSignOutPending) return;
    final workspaceId = _localSession?.workspaceId;
    // Start revocation while the authenticated owner is still available.
    final cleanup = _supportsRememberedLocalOwner && workspaceId != null
        ? _forgetRememberedLocalOwner(workspaceId)
        : Future<bool>.value(true);
    LocalWorkspaceService(widget.extensionStore).signOut();
    setState(() {
      _localSession = null;
      _localSignOutPending = true;
      _startupReady = false;
    });
    unawaited(() async {
      final success = await cleanup;
      if (!mounted) return;
      setState(() {
        _localSignOutPending = false;
        _startupReady = true;
      });
      if (!success) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final navigatorContext = _accountNavigatorKey.currentContext;
          if (navigatorContext != null) {
            ScaffoldMessenger.maybeOf(navigatorContext)?.showSnackBar(
              const SnackBar(content: VentioText('native.ui.local_remember_session_failed')),
            );
          }
        });
      }
    }());
  }

  Future<void> _loadStartupState() async {
    VentioPerformanceProbe.event('startup.first_screen.load.begin');
    var showFirstRun = false;
    if (!widget.forceHostSetup) {
      try {
        final pendingSetup = await widget.extensionStore.getHostSetupDraft();

        _accountProfile = await widget.extensionStore.getHostProfile();

        _showHostSetup = pendingSetup != null;

        showFirstRun = !_showHostSetup && _accountProfile == null;
      } on Object {
        showFirstRun = true;
      }
    }
    final profile = _accountProfile;
    final vault = widget.credentialVault;

    if (profile != null && vault != null) {
      try {
        final endpoint = Uri.parse(profile.endpoint);

        if (await vault.isLogoutPending(endpoint)) {
          await AccountSignIn(credentials: vault, profile: profile).logout();
        }

        _sessionCleanupFailed = false;
        if (!_showHostSetup && !widget.forceHostSetup) {
          final generation = vault.sessionGeneration;
          final restored = await AccountSignIn(
            credentials: vault,
            profile: profile,
          ).restoreRememberedSession();
          if (restored != null &&
              mounted &&
              !_signingOut &&
              vault.sessionGeneration == generation) {
            _signedIn(restored);
          }
        }
      } catch (_) {
        _sessionCleanupFailed = true;
      }
    }

    if (!mounted) return;
    setState(() {
      _showFirstRun = showFirstRun;
      _startupReady = true;
    });
    VentioPerformanceProbe.event('startup.first_screen.ready');
  }

  void _beginHostSetup() => setState(() {
    _showFirstRun = false;
    _showHostSetup = true;
  });

  void _finishHostSetup() {
    setState(() {
      _showHostSetup = false;
      _showFirstRun = false;
    });
    _loadStartupState();
  }

  HostConnectionProfile? _accountProfile;
  StreamSubscription<void>? _enrollmentChanges;
  DateTime? _signedInUntil;
  Timer? _leaseTimer;
  Timer? _revocationTimer;
  bool _revocationBusy = false;
  DateTime? _lastLeaseClock;

  bool _leaseBusy = false;
  bool _signingOut = false;
  bool _sessionCleanupFailed = false;
  Future<void>? _leaseOperation;
  DateTime? _lastRefreshAttempt;

  void _signedIn(DateTime expiry) {
    _leaseTimer?.cancel();
    _lastLeaseClock = DateTime.now().toUtc();
    _lastRefreshAttempt = null;
    setState(() => _signedInUntil = expiry);

    _leaseTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || _signingOut) return;

      final expiry = _signedInUntil;
      final now = DateTime.now().toUtc();

      if (expiry == null) return;

      if (!now.isBefore(expiry) ||
          (_lastLeaseClock != null && now.isBefore(_lastLeaseClock!))) {
        unawaited(_signOut());
        return;
      }

      if (_leaseBusy) return;
      _leaseOperation = _maintainSession();
    });
  }

  Future<void> _retryPendingRevocations() async {
    if (!mounted ||
        !_startupReady ||
        _signingOut ||
        _sessionCleanupFailed ||
        _revocationBusy) {
      return;
    }

    final profile = _accountProfile;
    final vault = widget.credentialVault;
    if (profile == null || vault == null) return;

    _revocationBusy = true;

    try {
      await AccountSignIn(
        credentials: vault,
        profile: profile,
      ).flushPendingSessionRevocations();
    } catch (_) {
      // Preserve pending revocations for the next attempt.
    } finally {
      _revocationBusy = false;
    }
  }

  Future<void> _maintainSession() async {
    _leaseBusy = true;
    try {
      final expiry = _signedInUntil;
      final now = DateTime.now().toUtc();

      if (expiry == null || _signingOut) return;

      if (!now.isBefore(expiry) ||
          (_lastLeaseClock != null && now.isBefore(_lastLeaseClock!))) {
        unawaited(_signOut());
        return;
      }

      _lastLeaseClock = now;
      final profile = _accountProfile;
      final vault = widget.credentialVault;
      if (profile == null || vault == null) return;

      final endpoint = Uri.parse(profile.endpoint);

      if (_lastRefreshAttempt == null ||
          now.difference(_lastRefreshAttempt!) >= const Duration(minutes: 5)) {
        _lastRefreshAttempt = now;

        try {
          final renewed = await AccountSignIn(
            credentials: vault,
            profile: profile,
          ).refreshSession();

          if (!mounted || _signingOut) return;
          setState(() => _signedInUntil = renewed);
        } on HostPackageTransportException catch (error) {
          if (error.statusCode != null ||
              !const {
                'HOST_UNREACHABLE',
                'HOST_REQUEST_TIMEOUT',
              }.contains(error.code)) {
            unawaited(_signOut());
            return;
          }
        }
      }

      if (_signingOut || !mounted) return;

      await vault.runSessionMutation(() async {
        if (!mounted || _signingOut || await vault.isLogoutPending(endpoint)) {
          return;
        }

        final cache = await vault.readOfflineAccount(endpoint);

        if (cache == null || _signingOut || !mounted) return;

        cache['lastSeen'] = DateTime.now().toUtc().toIso8601String();

        await vault.writeOfflineAccount(endpoint, cache);
      });
    } catch (_) {
      unawaited(_signOut());
    } finally {
      _leaseBusy = false;
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;

    _leaseTimer?.cancel();
    if (!mounted) return;

    setState(() {
      _signingOut = true;
      _sessionCleanupFailed = false;
      _signedInUntil = null;
    });

    _navigatorObserver.navigator?.popUntil((route) => route.isFirst);

    final profile = _accountProfile;
    final vault = widget.credentialVault;
    var cleanupFailed = false;

    try {
      if (profile != null && vault != null) {
        await AccountSignIn(credentials: vault, profile: profile).logout();
      }
      await _leaseOperation;
    } catch (_) {
      cleanupFailed = true;
    } finally {
      if (mounted) {
        setState(() {
          _signingOut = false;
          _sessionCleanupFailed = cleanupFailed;
          _signedInUntil = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _appearance.dispose();
    _themeMode.dispose();
    _leaseTimer?.cancel();
    _revocationTimer?.cancel();
    _enrollmentChanges?.cancel();
    if (!widget.standaloneMode) {
      accountSessionInvalidated.removeListener(_signOut);
    }
    super.dispose();
  }

  Future<void> _connectClient(BuildContext context) async {
    final vault = widget.credentialVault;
    if (vault == null) return;
    final enrolled = await _accountNavigatorKey.currentState!.push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) =>
            ClientPairingPage(store: widget.extensionStore, credentials: vault),
      ),
    );
    if (enrolled == true && mounted) {
      setState(() {
        _showFirstRun = false;
        _signedInUntil = null;
      });
      await _loadStartupState();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_localizations, _appearance, _themeMode]),
      builder: (context, child) => MaterialApp(
        navigatorKey: _accountNavigatorKey,
        navigatorObservers: [_navigatorObserver],
        title: _localizations.text('native.app.title'),
        locale: _localizations.locale,
        supportedLocales: const [
          Locale('en'),
          Locale('en', 'XA'),
          Locale('ar', 'XB'),
        ],
        debugShowCheckedModeBanner: false,
        theme: VentioTheme.fromPreferences(_appearance.preferences),
        darkTheme: VentioTheme.fromPreferences(
          _appearance.preferences,
          brightness: Brightness.dark,
        ),
        themeMode: _themeMode.mode,
        builder: (context, child) => VentioThemeModeScope(
          controller: _themeMode,
          child: VentioAppearanceScope(
            controller: _appearance,
            child: VentioLocalizationScope(
              controller: _localizations,
              child: Directionality(
                textDirection: _localizations.textDirection,
                child: child!,
              ),
            ),
          ),
        ),
        home: widget.standaloneMode
            ? !_startupReady
                  ? const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    )
                  : _localSession == null
                  ? LocalWorkspaceGatePage(
                      service: LocalWorkspaceService(
                        widget.extensionStore,
                        diagnosticEventSource: widget.diagnosticEventSource,
                      ),
                      diagnosticEventSource: widget.diagnosticEventSource,
                      onAuthenticated: _signedInLocally,
                      rememberSession: _supportsRememberedLocalOwner ? _rememberLocalOwner : null,
                    )
                  : ExtensionStudioPage(
                      store: widget.extensionStore,
                      queue: widget.queue,
                      standaloneMode: true,
                      applicationService: LocalApplicationService(
                        widget.extensionStore,
                        diagnosticEventSource: widget.diagnosticEventSource,
                      ),
                      onSignOut: _signOutLocally,
                      diagnosticEventSource: widget.diagnosticEventSource,
                    )
            : _signingOut
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : _sessionCleanupFailed
            ? Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: _signOut,
                    child: const VentioText('native.ui.secure_sign_out_retry'),
                  ),
                ),
              )
            : !_startupReady
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : _showHostSetup && widget.credentialVault != null
            ? HostSetupPage(
                credentialStore: LocalHostSetupCredentialStore(
                  credentials: widget.credentialVault!,
                  store: widget.extensionStore,
                ),
                onComplete: _finishHostSetup,
              )
            : _showFirstRun
            ? FirstRunSetupPage(
                onSetUpHost: _beginHostSetup,
                onOwnerSetup: () => launchOwnerRecovery(),
                onConnectClient: _connectClient,
              )
            : _accountProfile != null &&
                  widget.credentialVault != null &&
                  _signedInUntil == null
            ? AccountSignInPage(
                signIn: AccountSignIn(
                  credentials: widget.credentialVault!,
                  profile: _accountProfile!,
                ),
                onSignedIn: _signedIn,
                onEnroll: () => _connectClient(context),
              )
            : ExtensionStudioPage(
                store: widget.extensionStore,
                queue: widget.queue,
                onSignOut: _signOut,
                workspacePollInterval: const Duration(seconds: 30),
                accountSettingsBuilder:
                    _accountProfile == null || widget.credentialVault == null
                    ? null
                    : (_) => AccountLoginSettingsPage(
                        signIn: AccountSignIn(
                          credentials: widget.credentialVault!,
                          profile: _accountProfile!,
                        ),
                      ),
                credentialVault: widget.credentialVault,
                diagnosticEventSource: widget.diagnosticEventSource,
              ),
      ),
    );
  }
}

class _ProbeNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    unawaited(VentioPerformanceProbe.measureNavigation(route));
  }
}
