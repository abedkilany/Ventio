import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../database/local_command_queue.dart';
import '../notifications/stage081_local_notification_models.dart';
import '../synchronization/command_id.dart';
import '../host/host_credentials.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_ui_action_dispatcher.dart';
import '../platform/applications/stage092_pdf_file_service.dart';
import '../platform/attachments/local_record_attachment_service.dart';
import '../platform/attachments/local_record_attachments_panel.dart';
import '../records/stage098_local_record_sharing.dart';
import 'local_record_comments_panel.dart';
import 'stage096_internal_notes_panel.dart';
import 'stage097_mention_composer.dart';
import 'stage098_record_sharing_panel.dart';
import 'stage091_optional_template_state.dart';
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import 'dynamic_record_conflict_page.dart';
import 'dynamic_record_form_page.dart';
import 'dynamic_record_grid_page.dart';
import 'dynamic_record_revision_history_page.dart';
import 'print_format_renderer.dart';
import 'runtime_presentation_support.dart';

class DynamicRecordDetailsPage extends StatefulWidget {
  const DynamicRecordDetailsPage({
    required this.store,
    this.queue,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.readableFields,
    this.writableFields,
    this.creatableFields,
    this.printPdf,
    this.attachmentServiceFactory,
    required this.record,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;
  final Future<void> Function(String name, List<int> bytes)? printPdf;
  final LocalRecordAttachmentServiceFactory? attachmentServiceFactory;
  final LocalExtensionRecord record;

  @override
  State<DynamicRecordDetailsPage> createState() =>
      _DynamicRecordDetailsPageState();
}

class _DynamicRecordDetailsPageState extends State<DynamicRecordDetailsPage>
    with WidgetsBindingObserver {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  Future<LocalRecordAttachmentService>? _attachmentOpening;

  Future<LocalRecordAttachmentService> _openRecordAttachments() async {
    final existing = _recordAttachments;
    if (existing != null) return existing;

    final generation = _recordLoadGeneration;
    final opening = _attachmentOpening ??=
        widget.attachmentServiceFactory?.call(widget.store) ??
        LocalRecordAttachmentService.openDefault(records: widget.store);

    try {
      final attachments = await opening;
      if (!mounted || generation != _recordLoadGeneration) {
        unawaited(attachments.close());
        throw StateError('Record details page is no longer active.');
      }
      _recordAttachments = attachments;
      return attachments;
    } finally {
      if (identical(_attachmentOpening, opening)) {
        _attachmentOpening = null;
      }
    }
  }

  late LocalExtensionRecord _record;
  Map<RuntimeReferenceKey, String> _referenceLabels = const {};
  List<PrintFormatDefinition> _printFormats = const [];
  String? _hostPrintPackageIdentity;
  String? _hostPrintSchemaIdentity;
  bool _printTemplateUnavailable = false;
  List<LocalRelationshipDefinition> _relationships = const [];
  final Map<String, List<LocalExtensionRecord>> _relationshipTargets = {};
  final Map<String, List<LocalExtensionRecord>> _relationshipChoices = {};
  bool _relationshipsLoading = false;
  String? _relationshipError;
  bool _refreshingConflict = false;
  String? _conflictRefreshError;
  bool _printingRecord = false;
  bool _lifecycleTransitionPending = false;
  int _conflictRefreshGeneration = 0;
  Set<String> _permittedLifecycleTransitionIds = const {};
  LocalRecordAttachmentService? _recordAttachments;
  String? _attachmentError;
  int _recordLoadGeneration = 0;
  int _actionLabelGeneration = 0;
  bool _recordProjectionLoading = true;
  bool _authorizationInvalidated = false;
  bool _grantCleanupOnly = false;
  Object? _grantCleanupSessionToken;
  int _historyAdmissionGeneration = 0;
  bool _historyOwnerAdmitted = false;
  Route<dynamic>? _leaveGuardRoute;
  GlobalKey<LocalRecordCommentsPanelState> _commentsPanelKey = GlobalKey();
  GlobalKey<Stage096InternalNotesPanelState> _internalNotesPanelKey =
      GlobalKey();
  bool _leaveDialogOpen = false;
  List<Stage097MentionRecipient> _commentMentionRecipients = const [];
  List<Stage097MentionRecipient> _noteMentionRecipients = const [];
  Map<String, String> _actionLabels = const {};
  StateSetter? _notificationDialogSetState;
  List<Stage081Notification>? _notificationDialogItems;
  Object? _notificationDialogSession;
  String? _notificationDialogModuleId;
  String? _notificationDialogScopeIdentity;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _onAuthenticatedSessionChanged;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    // The route input may be a snapshot authorized under a previous session.
    // Never render it before this store session supplies a fresh projection.
    _record = _withoutValues(widget.record);
    _loadActionLabels();
    _loadRecord();
    _refreshHistoryOwnerAdmission();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _leaveGuardRoute)) return;
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _leaveGuardRoute = route;
    if (route != null) {
      WorkspaceRouteLeaveGuard.register(route, _requestLeave);
    }
  }

  void _resetDraftPanelKeys() {
    _commentsPanelKey = GlobalKey();
    _internalNotesPanelKey = GlobalKey();
  }

  Future<bool> _requestLeave() async {
    final comments = _commentsPanelKey.currentState;
    final notes = _internalNotesPanelKey.currentState;
    if (comments?.isSaving == true ||
        notes?.isSaving == true ||
        _leaveDialogOpen) {
      return false;
    }
    if (comments?.hasUnsavedDraft != true && notes?.hasUnsavedDraft != true) {
      return true;
    }
    final route = ModalRoute.of(context);
    _leaveDialogOpen = true;
    String? choice;
    try {
      choice = await showDialog<String>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => AlertDialog(
          title: const VentioText('native.ui.grid_leave_dirty_title'),
          content: const VentioText('native.ui.grid_leave_dirty_body'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'stay'),
              child: const VentioText('native.ui.navigation_stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
              child: const VentioText('native.ui.discard_changes'),
            ),
          ],
        ),
      );
    } finally {
      _leaveDialogOpen = false;
    }
    if (!mounted || route?.isCurrent != true || choice != 'discard') {
      return false;
    }
    comments?.discardDraft();
    notes?.discardDraft();
    return true;
  }

  Future<void> _handleSystemBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (!navigator.canPop()) return;
    if (!await _requestLeave() || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent == true && navigator.canPop()) {
      navigator.pop();
    }
  }

  @override
  void didUpdateWidget(covariant DynamicRecordDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final storeChanged = !identical(oldWidget.store, widget.store);
    if (storeChanged) {
      oldWidget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
      widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    }
    final routeContextChanged =
        storeChanged ||
        !identical(oldWidget.applicationService, widget.applicationService) ||
        oldWidget.moduleId != widget.moduleId ||
        !identical(oldWidget.definition, widget.definition) ||
        oldWidget.moduleVersion != widget.moduleVersion ||
        !identical(oldWidget.hostProfile, widget.hostProfile) ||
        !identical(oldWidget.credentialVault, widget.credentialVault) ||
        !identical(
          oldWidget.hostPackageClientFactory,
          widget.hostPackageClientFactory,
        ) ||
        !identical(oldWidget.queue, widget.queue) ||
        !_sameOptionalFieldSet(
          oldWidget.readableFields,
          widget.readableFields,
        ) ||
        !_sameOptionalFieldSet(
          oldWidget.writableFields,
          widget.writableFields,
        ) ||
        !_sameOptionalFieldSet(
          oldWidget.creatableFields,
          widget.creatableFields,
        ) ||
        oldWidget.scope.organizationId != widget.scope.organizationId ||
        oldWidget.scope.companyId != widget.scope.companyId ||
        oldWidget.scope.branchId != widget.scope.branchId ||
        !identical(
          oldWidget.store.authenticatedLocalSession,
          widget.store.authenticatedLocalSession,
        );
    if (routeContextChanged) {
      _clearNotificationDialog();
      _actionLabels = const {};
      _loadActionLabels();
      if (storeChanged) {
        final attachments = _recordAttachments;
        _recordAttachments = null;
        if (attachments != null) unawaited(attachments.close());
        // A pending open captures the previous store. The next projection
        // must be free to open an attachment service for the replacement.
        _attachmentOpening = null;
        _historyOwnerAdmitted = false;
        _refreshHistoryOwnerAdmission();
      }
      _clearRecordProjection(widget.record, authorizationInvalidated: false);
      _loadRecord();
      return;
    }
    if (_sameRecordProjection(oldWidget.record, widget.record)) return;

    // Replacing an owner projection with a member projection must not keep
    // the owner values visible while the store resolves the current session.
    _clearRecordProjection(widget.record, authorizationInvalidated: false);
    _loadRecord();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _clearNotificationDialog();
  }

  void _onAuthenticatedSessionChanged(LocalWorkspaceSession? session) {
    if (!mounted) return;
    _clearNotificationDialog();
    if (_grantCleanupOnly && identical(session, _grantCleanupSessionToken)) {
      return;
    }
    _resetDraftPanelKeys();
    setState(() {
      _grantCleanupOnly = false;
      _grantCleanupSessionToken = null;
      _authorizationInvalidated = false;
      _recordProjectionLoading = true;
      _record = _withoutValues(_record);
      _referenceLabels = const {};
      _historyOwnerAdmitted = false;
    });
    _refreshHistoryOwnerAdmission();
    _loadRecord();
  }

  void _clearNotificationDialog() {
    final update = _notificationDialogSetState;
    final items = _notificationDialogItems;
    if (update != null && items != null) {
      update(() => items.clear());
    }
  }

  bool _notificationDialogContextIsCurrent() =>
      identical(
        _notificationDialogSession,
        widget.store.authenticatedLocalSession,
      ) &&
      _notificationDialogModuleId == widget.moduleId &&
      _notificationDialogScopeIdentity ==
          canonicalJson({
            'organizationId': widget.scope.organizationId,
            'companyId': widget.scope.companyId,
            'branchId': widget.scope.branchId,
          });

  Future<Set<String>> _filterCurrentMentionRecipientIds({
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required Set<String> recipientUserIds,
    String? visibilityScopeId,
  }) async {
    if (recipientUserIds.length > 32) return const {};
    final session = widget.store.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId) {
      return const {};
    }
    final eligible = await widget.store.listRecordMentionRecipients(
      target: target,
      contentKind: contentKind,
      visibilityScopeId: visibilityScopeId,
    );
    if (!identical(session, widget.store.authenticatedLocalSession)) {
      return const {};
    }
    final eligibleIds = eligible.map((recipient) => recipient.userId).toSet();
    return Set.unmodifiable(recipientUserIds.intersection(eligibleIds));
  }

  bool _sameRecordProjection(
    LocalExtensionRecord previous,
    LocalExtensionRecord next,
  ) =>
      previous.recordId == next.recordId &&
      previous.moduleId == next.moduleId &&
      previous.docTypeName == next.docTypeName &&
      previous.scope.organizationId == next.scope.organizationId &&
      previous.scope.companyId == next.scope.companyId &&
      previous.scope.branchId == next.scope.branchId &&
      previous.schemaVersion == next.schemaVersion &&
      previous.revision == next.revision &&
      previous.updatedAtUtc == next.updatedAtUtc &&
      previous.hostRevision == next.hostRevision &&
      previous.pendingCommandId == next.pendingCommandId &&
      previous.authorityState == next.authorityState &&
      previous.documentStatus == next.documentStatus &&
      previous.isDeleted == next.isDeleted &&
      previous.conflictRevision == next.conflictRevision &&
      _sameOptionalFieldSet(previous.readableFields, next.readableFields) &&
      _sameOptionalFieldSet(previous.writableFields, next.writableFields) &&
      _sameOptionalFieldSet(previous.creatableFields, next.creatableFields) &&
      canonicalJson(previous.values) == canonicalJson(next.values) &&
      canonicalJson(previous.conflictValues) ==
          canonicalJson(next.conflictValues);

  bool _sameOptionalFieldSet(Set<String>? previous, Set<String>? next) {
    if (previous == null || next == null) return previous == next;
    return previous.length == next.length && previous.containsAll(next);
  }

  @override
  void dispose() {
    if (_leaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_leaveGuardRoute!);
    }
    _historyAdmissionGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
    _notificationDialogSetState = null;
    _notificationDialogItems = null;
    final attachments = _recordAttachments;
    final opening = _attachmentOpening;
    if (attachments != null) {
      unawaited(attachments.close());
    } else if (opening != null) {
      unawaited(
        opening.then<void>(
          (service) => service.close(),
          onError: (Object error, StackTrace stackTrace) {},
        ),
      );
    }
    super.dispose();
  }

  Future<void> _loadRecord() async {
    final generation = ++_recordLoadGeneration;
    final requestSession = widget.store.authenticatedLocalSession;
    bool currentRequest() =>
        mounted &&
        generation == _recordLoadGeneration &&
        identical(requestSession, widget.store.authenticatedLocalSession);
    try {
      final latest = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: _record.recordId,
        scope: widget.scope,
      );
      if (!currentRequest()) return;
      if (latest == null) {
        final routeSnapshot = widget.record;
        if (requestSession != null &&
            routeSnapshot.moduleId == widget.moduleId &&
            routeSnapshot.docTypeName == widget.definition.name &&
            routeSnapshot.recordId == widget.record.recordId &&
            routeSnapshot.scope.organizationId == widget.scope.organizationId &&
            routeSnapshot.scope.companyId == widget.scope.companyId &&
            routeSnapshot.scope.branchId == widget.scope.branchId &&
            routeSnapshot.authorityState == 'HOST_ACCEPTED' &&
            routeSnapshot.hostRevision != null &&
            routeSnapshot.pendingCommandId == null &&
            !routeSnapshot.isDeleted) {
          final target = LocalRecordSharingTarget(
            workspaceId: requestSession.workspaceId,
            moduleId: widget.moduleId,
            docTypeName: widget.definition.name,
            recordId: widget.record.recordId,
            scope: widget.scope,
          );
          try {
            // A host-accepted row is intentionally unavailable to the local
            // value projection. An owner may still reach the exact-target
            // grant cleanup view, which returns grant metadata only. Printing
            // can use a separate, fresh Host query after the local package and
            // exact Host scope have been revalidated.
            await widget.store.recordSharing.listActiveGrants(target);
            if (!currentRequest()) return;
            final extension = await _applications.getExtension(widget.moduleId);
            if (!currentRequest()) return;
            final rawTypeDefinitions = await _applications.listDocTypes(
              widget.moduleId,
            );
            if (!currentRequest()) return;
            ExtensionBundle? installedBundle;
            try {
              installedBundle = await widget.store.readInstalledBundle(
                widget.moduleId,
              );
            } on Object {
              // The cleanup projection remains available when package state is
              // unavailable, but no Host print capability is admitted.
            }
            if (!currentRequest()) return;
            final hostSchemaMatches = rawTypeDefinitions
                .where(
                  (raw) =>
                      raw['name'] == widget.definition.name &&
                      raw['moduleId'] == widget.moduleId,
                )
                .toList(growable: false);
            final packageMatches =
                installedBundle != null &&
                installedBundle.moduleId == widget.moduleId &&
                installedBundle.version == widget.moduleVersion;
            final hostSchemaIdentity =
                packageMatches && hostSchemaMatches.length == 1
                ? canonicalJson(hostSchemaMatches.single)
                : null;
            final hostPackageIdentity =
                packageMatches && hostSchemaIdentity != null
                ? sha256
                      .convert(
                        utf8.encode(canonicalJson(installedBundle.toJson())),
                      )
                      .toString()
                : null;
            final typeDefinitions = rawTypeDefinitions
                .map(DocTypeDefinition.fromJson)
                .toList(growable: false);
            final formats = <PrintFormatDefinition>[
              ...?extension?.printFormatDefinitions
                  .map(
                    (raw) => PrintFormatDefinition.fromJson(
                      raw,
                      moduleId: widget.moduleId,
                      docTypes: typeDefinitions,
                    ),
                  )
                  .where((format) => format.docType == widget.definition.name),
            ];
            setState(() {
              _record = _withoutValues(routeSnapshot);
              _grantCleanupOnly = true;
              _grantCleanupSessionToken = requestSession;
              _printFormats = formats;
              _hostPrintSchemaIdentity = hostSchemaIdentity;
              _hostPrintPackageIdentity = hostPackageIdentity;
              _printTemplateUnavailable = false;
              _authorizationInvalidated = false;
              _recordProjectionLoading = false;
            });
            return;
          } on Object {
            // Non-owners and stale targets fall through to the ordinary
            // fail-closed detail view without exposing grant metadata.
          }
        }
        _clearAuthorizationProjection();
        return;
      }
      final sessionForMentions = requestSession;
      var commentMentionRecipients = const <Stage097MentionRecipient>[];
      var noteMentionRecipients = const <Stage097MentionRecipient>[];
      if (sessionForMentions != null &&
          latest.authorityState == 'LOCAL_ONLY' &&
          latest.pendingCommandId == null &&
          !latest.isDeleted &&
          latest.documentStatus != 2) {
        final target = LocalRecordCommentTarget(
          workspaceId: sessionForMentions.workspaceId,
          moduleId: latest.moduleId,
          docTypeName: latest.docTypeName,
          recordId: latest.recordId,
          scope: widget.scope,
        );
        commentMentionRecipients = await widget.store
            .listRecordMentionRecipients(
              target: target,
              contentKind: Stage097MentionContentKind.comment,
            );
        if (!currentRequest()) return;
        noteMentionRecipients = await widget.store.listRecordMentionRecipients(
          target: target,
          contentKind: Stage097MentionContentKind.internalNote,
          visibilityScopeId: 'internal',
        );
        if (!currentRequest()) return;
      }
      final extension = await _applications.getExtension(widget.moduleId);
      if (!currentRequest()) return;
      final rawTypeDefinitions = await _applications.listDocTypes(
        widget.moduleId,
      );
      final typeDefinitions = rawTypeDefinitions
          .map(DocTypeDefinition.fromJson)
          .toList(growable: false);
      if (!currentRequest()) return;
      final templateResult = await loadOptionalStage091TemplateState(
        load: () => widget.store.printTemplateStates.read(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
        ),
        isRequestContextCurrent: currentRequest,
      );
      if (templateResult.status ==
          Stage091OptionalTemplateLoadStatus.staleContext) {
        _clearAuthorizationProjection();
        return;
      }
      var templateUnavailable =
          templateResult.status ==
          Stage091OptionalTemplateLoadStatus.unavailable;
      ExtensionBundle? templateBundle;
      try {
        templateBundle = await widget.store.readInstalledBundle(
          widget.moduleId,
        );
        if (!currentRequest()) return;
      } on Object {
        if (!currentRequest()) return;
        templateUnavailable = true;
      }
      if (templateBundle != null &&
          (extension == null || templateBundle.version != extension.version)) {
        templateBundle = null;
        templateUnavailable = true;
      }
      final hostSchemaMatches = rawTypeDefinitions
          .where(
            (raw) =>
                raw['name'] == widget.definition.name &&
                raw['moduleId'] == widget.moduleId,
          )
          .toList(growable: false);
      final hostSchemaIdentity =
          latest.authorityState == 'HOST_ACCEPTED' &&
              hostSchemaMatches.length == 1
          ? canonicalJson(hostSchemaMatches.single)
          : null;
      final hostPackageIdentity =
          hostSchemaIdentity != null && templateBundle != null
          ? sha256
                .convert(utf8.encode(canonicalJson(templateBundle.toJson())))
                .toString()
          : null;
      final packagedTemplate = templateBundle?.printTemplateCatalog?.defaultFor(
        widget.definition.name,
      );
      PrintFormatDefinition? defaultTemplate = packagedTemplate?.layout;
      if (packagedTemplate != null) {
        final readableTemplateFields = await _applications
            .listReadableLocalFields(
              moduleId: widget.moduleId,
              docTypeName: widget.definition.name,
            );
        if (!currentRequest()) return;
        if (!packagedTemplate.placeholderBindings.every(
          readableTemplateFields.contains,
        )) {
          defaultTemplate = null;
          // A packaged default is optional. Keep the record usable while
          // withholding any template whose current field scope is denied.
          templateUnavailable = true;
        }
      }
      final templateState = templateResult.state;
      if (templateState != null) {
        for (final instance in templateState.instances) {
          if (instance.format.id == templateState.defaultInstanceId) {
            defaultTemplate = instance.format;
            break;
          }
        }
      }
      if (!currentRequest()) return;
      final permittedLifecycleTransitionIds =
          await _loadPermittedLifecycleTransitionIds(latest);
      if (!currentRequest()) return;
      final formats = <PrintFormatDefinition>[
        ...?extension?.printFormatDefinitions
            .map(
              (raw) => PrintFormatDefinition.fromJson(
                raw,
                moduleId: widget.moduleId,
                docTypes: typeDefinitions,
              ),
            )
            .where((format) => format.docType == widget.definition.name),
        ?defaultTemplate,
      ];
      LocalRecordAttachmentService? attachments = _recordAttachments;
      String? attachmentError = _attachmentError;
      if (attachments == null &&
          latest.hostRevision == null &&
          latest.pendingCommandId == null &&
          latest.authorityState == 'LOCAL_ONLY' &&
          widget.store.authenticatedLocalSession != null) {
        try {
          attachments = await _openRecordAttachments();
          attachmentError = null;
        } on Object {
          attachmentError = 'Local attachments could not be opened.';
        }
      }
      if (!currentRequest()) return;
      final referenceLabels = await loadRuntimeReferenceLabels(
        applications: _applications,
        moduleId: widget.moduleId,
        scope: widget.scope,
        fields: _detailFields,
        records: [latest],
        isCurrent: currentRequest,
      );
      if (!currentRequest()) return;
      setState(() {
        _record = latest;
        _referenceLabels = referenceLabels;
        _grantCleanupOnly = false;
        _grantCleanupSessionToken = null;
        _commentMentionRecipients = commentMentionRecipients;
        _noteMentionRecipients = noteMentionRecipients;
        _permittedLifecycleTransitionIds = permittedLifecycleTransitionIds;
        _lifecycleTransitionPending = false;
        _printFormats = formats;
        _hostPrintSchemaIdentity = hostSchemaIdentity;
        _hostPrintPackageIdentity = hostPackageIdentity;
        _printTemplateUnavailable = templateUnavailable;
        _recordAttachments = attachments;
        _attachmentError = attachmentError;
        _recordProjectionLoading = false;
        _authorizationInvalidated = false;
      });
      await _loadRelationships(generation);
      if (!currentRequest()) return;
      if (latest.authorityState == 'CONFLICT' &&
          latest.conflictValues == null) {
        await _refreshConflictSnapshot();
      }
    } on Object catch (error) {
      if (!mounted || generation != _recordLoadGeneration) return;
      if (_isLocalAuthorizationFailure(error)) {
        _clearAuthorizationProjection();
        return;
      }
      _clearAuthorizationProjection();
    }
  }

  Future<Set<String>> _loadPermittedLifecycleTransitionIds(
    LocalExtensionRecord record,
  ) async {
    final lifecycle = widget.definition.documentLifecycle;
    if (lifecycle == null ||
        !widget.definition.operations.contains('update') ||
        record.authorityState != 'LOCAL_ONLY' ||
        record.hostRevision != null ||
        record.pendingCommandId != null ||
        record.documentStatus != 0 ||
        record.isDeleted) {
      return const {};
    }
    final stateId = record.values[lifecycle.stateField];
    final state = lifecycle.state(stateId is String ? stateId : null);
    if (state == null) return const {};
    try {
      await widget.store.requireLocalPermission('platform.records.update');
    } on Object {
      return const {};
    }
    final permitted = <String>{};
    for (final transition in lifecycle.transitions.where(
      (item) => item.from == state.id,
    )) {
      try {
        await widget.store.requireLocalLifecycleEdgePermission(
          moduleId: widget.moduleId,
          permission: transition.permission,
        );
        permitted.add(transition.id);
      } on Object {
        // The transactional record API repeats this check when the action runs.
      }
    }
    return Set.unmodifiable(permitted);
  }

  List<DocumentLifecycleTransition> get _availableLifecycleTransitions {
    final lifecycle = widget.definition.documentLifecycle;
    if (lifecycle == null ||
        !widget.definition.operations.contains('update') ||
        _recordProjectionLoading ||
        _authorizationInvalidated ||
        _lifecycleTransitionPending ||
        _record.authorityState != 'LOCAL_ONLY' ||
        _record.hostRevision != null ||
        _record.pendingCommandId != null ||
        _record.documentStatus != 0 ||
        _record.isDeleted) {
      return const [];
    }
    final stateId = _record.values[lifecycle.stateField];
    final state = lifecycle.state(stateId is String ? stateId : null);
    if (state == null) return const [];
    return lifecycle.transitions
        .where(
          (transition) =>
              transition.from == state.id &&
              _permittedLifecycleTransitionIds.contains(transition.id),
        )
        .toList(growable: false);
  }

  String _lifecycleTransitionLabel(DocumentLifecycleTransition transition) {
    final words = transition.id
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .split(' ')
        .where((word) => word.isNotEmpty);
    return words
        .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }

  Future<void> _runLifecycleTransition(
    DocumentLifecycleTransition transition,
  ) async {
    if (_lifecycleTransitionPending || _authorizationInvalidated) return;
    final generation = _recordLoadGeneration;
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    final moduleId = widget.moduleId;
    final docTypeName = widget.definition.name;
    final recordId = _record.recordId;
    final scope = widget.scope;
    bool currentRoute() =>
        mounted &&
        identical(store, widget.store) &&
        identical(session, widget.store.authenticatedLocalSession) &&
        moduleId == widget.moduleId &&
        docTypeName == widget.definition.name &&
        recordId == widget.record.recordId &&
        scope.organizationId == widget.scope.organizationId &&
        scope.companyId == widget.scope.companyId &&
        scope.branchId == widget.scope.branchId;
    bool currentRequest() =>
        currentRoute() && generation == _recordLoadGeneration;
    setState(() => _lifecycleTransitionPending = true);
    try {
      final changed = await store.transitionDocument(
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        scope: scope,
        transitionId: transition.id,
        expectedRevision: _record.revision,
      );
      if (!currentRequest()) return;
      setState(() => _record = changed);
      await _loadRecord();
    } on Object catch (error) {
      if (!currentRequest()) return;
      await _loadRecord();
      if (!mounted || !currentRoute()) return;
      if (error is ExtensionStoreException &&
          const {
            'LOCAL_PERMISSION_DENIED',
            'LOCAL_FIELD_PERMISSION_DENIED',
            'LOCAL_RECORD_PERMISSION_DENIED',
          }.contains(error.code) &&
          !_authorizationInvalidated) {
        setState(() {
          _permittedLifecycleTransitionIds = Set.unmodifiable(
            _permittedLifecycleTransitionIds.where((id) => id != transition.id),
          );
        });
      }
      final message = error is ExtensionStoreException
          ? switch (error.code) {
              'REVISION_CONFLICT' =>
                'This record changed. The latest details were loaded.',
              'DOCUMENT_TRANSITION_NOT_ALLOWED' ||
              'DOCUMENT_TRANSITION_UNAVAILABLE' =>
                'This transition is no longer available for this record.',
              'LOCAL_PERMISSION_DENIED' ||
              'LOCAL_FIELD_PERMISSION_DENIED' ||
              'LOCAL_RECORD_PERMISSION_DENIED' ||
              'LOCAL_AUTH_REQUIRED' ||
              'LOCAL_OWNER_REQUIRED' =>
                'You are not authorized to perform this transition.',
              _ => 'The document transition could not be completed.',
            }
          : 'The document transition could not be completed.';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (currentRoute() && generation == _recordLoadGeneration) {
        setState(() => _lifecycleTransitionPending = false);
      }
    }
  }

  Future<void> _loadActionLabels() async {
    final generation = ++_actionLabelGeneration;
    final store = widget.store;
    final moduleId = widget.moduleId;
    bool currentRequest() =>
        mounted &&
        generation == _actionLabelGeneration &&
        identical(store, widget.store) &&
        moduleId == widget.moduleId;
    if (widget.definition.actions.isEmpty) {
      if (currentRequest()) setState(() => _actionLabels = const {});
      return;
    }
    try {
      final bundle = await store.readInstalledBundle(moduleId);
      if (!currentRequest()) return;
      setState(() => _actionLabels = Map.unmodifiable(bundle.englishCatalog));
    } on Object {
      if (currentRequest()) setState(() => _actionLabels = const {});
    }
  }

  Future<void> _invokeLocalAction(LocalUiActionDefinition action) async {
    final generation = _recordLoadGeneration;
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    final moduleId = widget.moduleId;
    final docTypeName = widget.definition.name;
    final scope = widget.scope;
    final record = _record;
    bool currentRoute() =>
        mounted &&
        identical(store, widget.store) &&
        identical(session, widget.store.authenticatedLocalSession) &&
        moduleId == widget.moduleId &&
        docTypeName == widget.definition.name &&
        scope.organizationId == widget.scope.organizationId &&
        scope.companyId == widget.scope.companyId &&
        scope.branchId == widget.scope.branchId &&
        record.recordId == widget.record.recordId;
    bool currentAction() =>
        currentRoute() && generation == _recordLoadGeneration;

    final dispatcher = LocalUiActionDispatcher(store, scope);
    try {
      await dispatcher.run<void>(
        moduleId: moduleId,
        sourceDocType: docTypeName,
        placement: 'recordDetails',
        action: action,
        record: record,
        perform: (invocation) async {
          if (!currentAction() || _authorizationInvalidated) {
            throw LocalUiActionDispatcher.unavailable;
          }
          switch (action.kind) {
            case 'openList':
              await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => DynamicRecordGridPage(
                    store: store,
                    applicationService: _applications,
                    moduleId: moduleId,
                    definition: invocation.target,
                    scope: scope,
                  ),
                ),
              );
              return;
            case 'editRecord':
              final targetRecord = invocation.record;
              if (targetRecord == null) {
                throw LocalUiActionDispatcher.unavailable;
              }
              final changed = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (context) => DynamicRecordFormPage(
                    store: store,
                    applicationService: _applications,
                    moduleId: moduleId,
                    definition: invocation.target,
                    scope: scope,
                    record: targetRecord,
                  ),
                ),
              );
              if (currentAction()) {
                await _loadRecord();
                if (mounted &&
                    changed == true &&
                    currentRoute() &&
                    !_authorizationInvalidated) {
                  Navigator.pop(context, true);
                }
              }
              return;
            case 'deleteRecord':
              final targetRecord = invocation.record;
              if (targetRecord == null) {
                throw LocalUiActionDispatcher.unavailable;
              }
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const VentioText('native.ui.delete_record'),
                  content: const VentioText('native.ui.confirm_delete_record'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const VentioText('native.ui.cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const VentioText('native.ui.delete_record'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !mounted || !currentAction()) return;
              try {
                await dispatcher.deleteConfirmed(
                  moduleId: moduleId,
                  sourceDocType: docTypeName,
                  placement: 'recordDetails',
                  action: action,
                  record: targetRecord,
                );
              } on AttachmentCleanupPendingException {
                if (mounted && currentAction()) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: VentioText(
                        'native.ui.local_the_record_was_deleted',
                      ),
                    ),
                  );
                }
              }
              if (mounted && currentAction()) Navigator.pop(context, true);
              return;
            default:
              throw LocalUiActionDispatcher.unavailable;
          }
        },
      );
    } on Object {
      if (mounted && currentAction()) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Action unavailable.')));
      }
    }
  }

  Future<void> _loadRelationships(int generation) async {
    if (_authorizationInvalidated || generation != _recordLoadGeneration) {
      return;
    }
    if (_record.authorityState != 'LOCAL_ONLY' || _record.isDeleted) return;
    setState(() => _relationshipsLoading = true);
    try {
      final definitions = await widget.store.listLocalRelationships(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
      );
      if (!mounted || generation != _recordLoadGeneration) return;
      final targets = <String, List<LocalExtensionRecord>>{};
      final choices = <String, List<LocalExtensionRecord>>{};
      for (final relationship in definitions) {
        targets[relationship.id] = await widget.store.getRelationshipTargets(
          moduleId: widget.moduleId,
          sourceDocType: widget.definition.name,
          relationshipId: relationship.id,
          sourceRecordId: _record.recordId,
          scope: widget.scope,
        );
        if (!mounted || generation != _recordLoadGeneration) return;
        choices[relationship.id] = await _applications.listRecords(
          moduleId: widget.moduleId,
          docTypeName: relationship.targetDocType,
          scope: widget.scope,
          limit: 500,
        );
        if (!mounted || generation != _recordLoadGeneration) return;
      }
      if (!mounted || generation != _recordLoadGeneration) return;
      setState(() {
        _relationships = definitions;
        _relationshipError = null;
        _relationshipTargets
          ..clear()
          ..addAll(targets);
        _relationshipChoices
          ..clear()
          ..addAll(choices);
      });
    } on Object catch (error) {
      if (!mounted || generation != _recordLoadGeneration) return;
      if (_isLocalAuthorizationFailure(error)) {
        _clearAuthorizationProjection();
        return;
      }
      setState(() {
        _relationships = const [];
        _relationshipError = 'Related records could not be loaded.';
      });
    } finally {
      if (mounted && generation == _recordLoadGeneration) {
        setState(() => _relationshipsLoading = false);
      }
    }
  }

  bool _isLocalAuthorizationFailure(Object error) =>
      error is ExtensionStoreException &&
      const {
        'LOCAL_AUTH_REQUIRED',
        'LOCAL_PERMISSION_DENIED',
        'LOCAL_OWNER_REQUIRED',
        'LOCAL_FIELD_PERMISSION_DENIED',
      }.contains(error.code);

  void _clearAuthorizationProjection() {
    _clearRecordProjection(_record, authorizationInvalidated: true);
  }

  void _clearRecordProjection(
    LocalExtensionRecord source, {
    required bool authorizationInvalidated,
  }) {
    _recordLoadGeneration++;
    _resetDraftPanelKeys();
    final attachments = _recordAttachments;
    _recordAttachments = null;
    if (attachments != null) unawaited(attachments.close());
    setState(() {
      _grantCleanupOnly = false;
      _grantCleanupSessionToken = null;
      _authorizationInvalidated = authorizationInvalidated;
      _recordProjectionLoading = !authorizationInvalidated;
      _record = _withoutValues(source);
      _referenceLabels = const {};
      _commentMentionRecipients = const [];
      _noteMentionRecipients = const [];
      _printFormats = const [];
      _hostPrintSchemaIdentity = null;
      _hostPrintPackageIdentity = null;
      _printTemplateUnavailable = false;
      _relationships = const [];
      _relationshipTargets.clear();
      _relationshipChoices.clear();
      _relationshipsLoading = false;
      _permittedLifecycleTransitionIds = const {};
      _lifecycleTransitionPending = false;
      _relationshipError = null;
      _conflictRefreshError = null;
      _attachmentError = null;
      _refreshingConflict = false;
      _printingRecord = false;
    });
  }

  LocalExtensionRecord _withoutValues(LocalExtensionRecord source) =>
      LocalExtensionRecord(
        recordId: source.recordId,
        moduleId: source.moduleId,
        docTypeName: source.docTypeName,
        scope: source.scope,
        schemaVersion: source.schemaVersion,
        revision: source.revision,
        values: const {},
        updatedAtUtc: source.updatedAtUtc,
        hostRevision: source.hostRevision,
        authorityState: source.authorityState,
        documentStatus: source.documentStatus,
        isDeleted: source.isDeleted,
        conflictRevision: source.conflictRevision,
      );

  Future<void> _addRelationshipTarget(
    LocalRelationshipDefinition relationship,
  ) async {
    final linkedIds = (_relationshipTargets[relationship.id] ?? const [])
        .map((record) => record.recordId)
        .toSet();
    final available = (_relationshipChoices[relationship.id] ?? const [])
        .where((record) => !linkedIds.contains(record.recordId))
        .toList(growable: false);
    final selected = await showDialog<LocalExtensionRecord>(
      context: context,
      builder: (context) => SimpleDialog(
        title: VentioText(
          'native.ui.local_select',
          params: {'value1': relationship.targetDocType},
        ),
        children: [
          for (final target in available)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, target),
              child: Text(_relationshipRecordTitle(target)),
            ),
          if (available.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: VentioText('native.ui.local_no_available_local_records'),
            ),
        ],
      ),
    );
    if (selected == null) return;
    try {
      await widget.store.addRelationshipLink(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
        relationshipId: relationship.id,
        sourceRecordId: _record.recordId,
        targetRecordId: selected.recordId,
        scope: widget.scope,
      );
      await _loadRelationships(_recordLoadGeneration);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.local_the_relationship_could_not'),
          ),
        );
      }
    }
  }

  Future<void> _removeRelationshipTarget(
    LocalRelationshipDefinition relationship,
    LocalExtensionRecord target,
  ) async {
    try {
      await widget.store.removeRelationshipLink(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
        relationshipId: relationship.id,
        sourceRecordId: _record.recordId,
        targetRecordId: target.recordId,
        scope: widget.scope,
      );
      await _loadRelationships(_recordLoadGeneration);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.local_the_relationship_could_not_2'),
          ),
        );
      }
    }
  }

  String _relationshipRecordTitle(LocalExtensionRecord record) =>
      runtimeRecordTitle(record) ??
      context.ventioText('native.ui.report_value_unavailable');

  Widget _relationshipCard(LocalRelationshipDefinition relationship) {
    final targets = _relationshipTargets[relationship.id] ?? const [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              relationship.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${relationship.cardinality} · ${relationship.targetDocType}'),
            for (final target in targets)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_relationshipRecordTitle(target)),
                trailing: IconButton(
                  tooltip: context.ventioText(
                    'native.ui.local_remove_relationship',
                  ),
                  onPressed: _record.pendingCommandId == null
                      ? () => _removeRelationshipTarget(relationship, target)
                      : null,
                  icon: const Icon(Icons.link_off),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _record.pendingCommandId == null
                    ? () => _addRelationshipTarget(relationship)
                    : null,
                icon: const Icon(Icons.add_link),
                label: const VentioText('native.ui.local_add_related_record'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _canPrintRecord(LocalExtensionRecord record) {
    if (_recordProjectionLoading ||
        _authorizationInvalidated ||
        _printingRecord ||
        record.pendingCommandId != null ||
        record.isDeleted) {
      return false;
    }
    if (record.authorityState == 'LOCAL_ONLY') {
      return widget.store.authenticatedLocalSession != null;
    }
    return record.authorityState == 'HOST_ACCEPTED' &&
        record.hostRevision != null &&
        _hostPrintScopeMatches &&
        widget.credentialVault != null &&
        widget.moduleVersion != null;
  }

  bool get _hostPrintScopeMatches {
    final profile = widget.hostProfile;
    if (profile == null ||
        profile.tenantId != widget.scope.organizationId ||
        profile.companyId != widget.scope.companyId ||
        profile.branchId != widget.scope.branchId) {
      return false;
    }
    final endpoint = Uri.tryParse(profile.endpoint);
    return endpoint != null &&
        endpoint.scheme == 'https' &&
        endpoint.host.isNotEmpty;
  }

  Future<void> _printRecord({bool saveToFiles = false}) async {
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    final moduleVersion = widget.moduleVersion;
    final moduleId = widget.moduleId;
    final docType = widget.definition;
    final docTypeName = docType.name;
    final recordId = _record.recordId;
    final recordRevision = _record.hostRevision;
    final localRecordRevision = _record.revision;
    final localSession = widget.store.authenticatedLocalSession;
    final scope = widget.scope;
    final localOnly = _record.authorityState == 'LOCAL_ONLY';
    final printStore = widget.store;
    final printGeneration = _recordLoadGeneration;
    final expectedHostSchema = _hostPrintSchemaIdentity;
    final expectedHostPackage = _hostPrintPackageIdentity;
    final printClientFactory = widget.hostPackageClientFactory;
    if (_printingRecord ||
        _printFormats.isEmpty ||
        _recordProjectionLoading ||
        _authorizationInvalidated ||
        !(localOnly || _record.authorityState == 'HOST_ACCEPTED') ||
        _record.moduleId != moduleId ||
        _record.docTypeName != docTypeName ||
        _record.pendingCommandId != null ||
        _record.isDeleted ||
        (localOnly && localSession == null) ||
        (!localOnly &&
            (_record.hostRevision == null ||
                !_hostPrintScopeMatches ||
                vault == null ||
                moduleVersion == null))) {
      return;
    }
    final selected = _printFormats.length == 1
        ? _printFormats.single
        : await showDialog<PrintFormatDefinition>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const VentioText('native.ui.choose_print_format'),
              children: [
                for (final format in _printFormats)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, format),
                    child: Text(
                      context.extensionMetadataText(
                        format.labelKey,
                        format.label,
                      ),
                    ),
                  ),
              ],
            ),
          );
    if (selected == null || !mounted) return;
    setState(() => _printingRecord = true);
    try {
      if (localOnly) {
        if (!identical(localSession, widget.store.authenticatedLocalSession)) {
          throw const FormatException('LOCAL_PRINT_CONTEXT_CHANGED');
        }
        await _printLocalRecord(
          selected,
          saveToFiles: saveToFiles,
          expectedSession: localSession!,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          recordRevision: localRecordRevision,
          scope: scope,
        );
        return;
      }
      if (profile == null ||
          vault == null ||
          moduleVersion == null ||
          recordRevision == null ||
          expectedHostSchema == null ||
          expectedHostPackage == null) {
        throw const HostPackageTransportException('HOST_PRINT_CONTEXT_CHANGED');
      }
      bool hostPrintContextCurrent() =>
          mounted &&
          printGeneration == _recordLoadGeneration &&
          identical(printStore, widget.store) &&
          identical(localSession, widget.store.authenticatedLocalSession) &&
          identical(widget.definition, docType) &&
          widget.moduleId == moduleId &&
          widget.moduleVersion == moduleVersion &&
          _hostPrintScopeMatches &&
          identical(widget.credentialVault, vault) &&
          widget.hostProfile == profile &&
          identical(widget.hostPackageClientFactory, printClientFactory) &&
          widget.scope.organizationId == scope.organizationId &&
          widget.scope.companyId == scope.companyId &&
          widget.scope.branchId == scope.branchId &&
          _record.moduleId == moduleId &&
          _record.docTypeName == docTypeName &&
          _record.recordId == recordId &&
          _record.authorityState == 'HOST_ACCEPTED' &&
          _record.hostRevision == recordRevision &&
          _record.pendingCommandId == null &&
          !_record.isDeleted &&
          !_authorizationInvalidated &&
          !_recordProjectionLoading &&
          _hostPrintSchemaIdentity == expectedHostSchema &&
          _hostPrintPackageIdentity == expectedHostPackage;

      final bundle = await _applications.readInstalledBundle(moduleId);
      final bundleDocTypes = bundle.docTypes
          .where(
            (type) => type.name == docTypeName && type.moduleId == moduleId,
          )
          .toList(growable: false);
      final bundleSchema = bundle.docTypeJson
          .where(
            (raw) => raw['name'] == docTypeName && raw['moduleId'] == moduleId,
          )
          .toList(growable: false);
      final activeSchema = await _applications.getDocType(
        moduleId,
        docTypeName,
      );
      final digest = sha256
          .convert(utf8.encode(canonicalJson(bundle.toJson())))
          .toString();
      if (!hostPrintContextCurrent() ||
          bundle.moduleId != moduleId ||
          bundle.version != moduleVersion ||
          bundleDocTypes.length != 1 ||
          bundleSchema.length != 1 ||
          canonicalJson(bundleSchema.single) != expectedHostSchema ||
          activeSchema == null ||
          canonicalJson(activeSchema) != expectedHostSchema ||
          digest != expectedHostPackage ||
          !_printFormats.any(
            (format) =>
                canonicalJson(format.toJson()) ==
                canonicalJson(selected.toJson()),
          )) {
        throw const HostPackageTransportException('HOST_PRINT_CONTEXT_CHANGED');
      }
      // Use the exact current installed package schema for permission checks
      // and rendering, rather than serializing a mutable route definition.
      final trustedDocType = bundleDocTypes.single;
      final trustedFormat = PrintFormatDefinition.fromJson(
        selected.toJson(),
        moduleId: moduleId,
        docTypes: bundle.docTypes,
      );
      final client =
          printClientFactory?.call(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          ) ??
          HostExtensionPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          );
      final page = await client.queryRecords(
        companyId: profile.companyId,
        branchId: profile.branchId,
        moduleId: moduleId,
        version: moduleVersion,
        docType: docTypeName,
        recordId: recordId,
        sortField: null,
        limit: 1,
      );
      final requiredFields = requiredPrintFormatFields(trustedFormat);
      final fieldPermissionsDeclared = trustedDocType.fields.any((field) {
        if (field.readPermission != null &&
            requiredFields.contains(field.name)) {
          return true;
        }
        final childFields =
            field.childDocType?.fields ?? const <FieldDefinition>[];
        return childFields.any(
          (child) =>
              child.readPermission != null &&
              requiredFields.contains('${field.name}.${child.name}'),
        );
      });
      final values = verifiedHostPrintValues(
        page: page,
        recordId: recordId,
        minimumRevision: recordRevision,
        approvedPackageDigest: digest,
        requiredFields: requiredFields,
        fieldPermissionsDeclared: fieldPermissionsDeclared,
      );
      final bytes = await buildPrintFormatPdf(
        format: trustedFormat,
        docType: trustedDocType,
        englishCatalog: bundle.englishCatalog,
        record: values,
        useSystemFonts: widget.printPdf == null,
      );
      final safeRecordId = recordId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final name = '${selected.id}-$safeRecordId.pdf';
      Future<void> reauthorizeHostPrint() async {
        if (!hostPrintContextCurrent()) {
          throw const HostPackageTransportException(
            'HOST_PRINT_CONTEXT_CHANGED',
          );
        }
        final latestPage = await client.queryRecords(
          companyId: profile.companyId,
          branchId: profile.branchId,
          moduleId: moduleId,
          version: moduleVersion,
          docType: docTypeName,
          recordId: recordId,
          sortField: null,
          limit: 1,
        );
        final latestValues = verifiedHostPrintValues(
          page: latestPage,
          recordId: recordId,
          minimumRevision: recordRevision,
          approvedPackageDigest: digest,
          requiredFields: requiredFields,
          fieldPermissionsDeclared: fieldPermissionsDeclared,
        );
        final currentBundle = await _applications.readInstalledBundle(moduleId);
        final currentDigest = sha256
            .convert(utf8.encode(canonicalJson(currentBundle.toJson())))
            .toString();
        final latestSchema = await _applications.getDocType(
          moduleId,
          docTypeName,
        );
        if (!hostPrintContextCurrent() ||
            canonicalJson(latestValues) != canonicalJson(values) ||
            currentDigest != digest ||
            latestSchema == null ||
            canonicalJson(latestSchema) != expectedHostSchema) {
          throw const HostPackageTransportException('HOST_PRINT_DATA_CHANGED');
        }
      }

      // Recheck after rendering and again after filesystem staging immediately
      // before printer or atomic no-replace publication.
      await reauthorizeHostPrint();
      final injectedPrint = widget.printPdf;
      final pdfFiles = Stage092PdfFileService(
        printer: injectedPrint == null
            ? null
            : (provideAuthorizedPdfBytes) async {
                final pdfBytes = await provideAuthorizedPdfBytes();
                await injectedPrint(name, pdfBytes);
                return true;
              },
      );
      final pdfBytes = Uint8List.fromList(bytes);
      if (saveToFiles) {
        final directory = await _safePdfDirectory();
        final path = p.join(
          directory.path,
          '${name.substring(0, name.length - 4)}-${DateTime.now().toUtc().microsecondsSinceEpoch}.pdf',
        );
        await pdfFiles.publish(
          pdfBytes: pdfBytes,
          destination: File(path),
          authorizeBeforePublish: reauthorizeHostPrint,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: VentioText('native.ui.pdf_saved')),
          );
        }
      } else {
        await pdfFiles.printPdf(
          pdfBytes: pdfBytes,
          authorizeBeforePrint: reauthorizeHostPrint,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: VentioText(
              error is FormatException &&
                      error.message == 'PDF_FONT_UNAVAILABLE'
                  ? 'native.ui.print_font_unavailable'
                  : 'native.ui.print_failed',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _printingRecord = false);
    }
  }

  Future<void> _printLocalRecord(
    PrintFormatDefinition selected, {
    required bool saveToFiles,
    required Object expectedSession,
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required int recordRevision,
    required RecordScope scope,
  }) async {
    final store = widget.store;
    if (!identical(expectedSession, store.authenticatedLocalSession)) {
      throw const FormatException('LOCAL_PRINT_CONTEXT_CHANGED');
    }

    bool requestContextCurrent() =>
        mounted &&
        identical(widget.store, store) &&
        identical(store.authenticatedLocalSession, expectedSession) &&
        widget.moduleId == moduleId &&
        widget.definition.name == docTypeName &&
        widget.scope.organizationId == scope.organizationId &&
        widget.scope.companyId == scope.companyId &&
        widget.scope.branchId == scope.branchId &&
        _record.recordId == recordId &&
        _record.revision == recordRevision &&
        _record.authorityState == 'LOCAL_ONLY' &&
        _record.pendingCommandId == null &&
        !_record.isDeleted &&
        !_authorizationInvalidated;

    Future<
      ({
        ExtensionBundle bundle,
        DocTypeDefinition docType,
        Map<String, dynamic> values,
        Set<String> permittedFields,
        String recordIdentity,
      })
    >
    readAuthorizedContext() async {
      if (!requestContextCurrent()) {
        throw const FormatException('LOCAL_PRINT_CONTEXT_CHANGED');
      }
      final extension = await _applications.getExtension(moduleId);
      final bundle = await store.readInstalledBundle(moduleId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active ||
          bundle.moduleId != moduleId ||
          bundle.version != extension.version) {
        throw const FormatException('LOCAL_PRINT_CONTEXT_CHANGED');
      }
      final typeDefinitions = (await _applications.listDocTypes(
        moduleId,
      )).map(DocTypeDefinition.fromJson).toList(growable: false);
      final matchingTypes = typeDefinitions
          .where((type) => type.name == docTypeName)
          .toList(growable: false);
      if (matchingTypes.length != 1) {
        throw const FormatException('LOCAL_PRINT_CONTEXT_CHANGED');
      }
      final currentDocType = matchingTypes.single;
      final currentFormatJson = canonicalJson(selected.toJson());
      final currentFormats = <PrintFormatDefinition>[
        ...extension.printFormatDefinitions.map(
          (raw) => PrintFormatDefinition.fromJson(
            Map<String, dynamic>.from(raw),
            moduleId: moduleId,
            docTypes: typeDefinitions,
          ),
        ),
        ...?bundle.printTemplateCatalog?.templates
            .where((template) => template.layout.docType == docTypeName)
            .map((template) => template.layout),
      ];
      final templateState = await store.printTemplateStates.read(
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      currentFormats.addAll(
        templateState.instances.map((instance) => instance.format),
      );
      if (!currentFormats.any(
        (format) => canonicalJson(format.toJson()) == currentFormatJson,
      )) {
        throw const FormatException('LOCAL_PRINT_TEMPLATE_CHANGED');
      }
      final snapshot = await store.readLocalPrintPreviewSnapshot(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        recordId: recordId,
      );
      final currentRecord = await _applications.getRecord(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        recordId: recordId,
      );
      final requiredFields = requiredPrintFormatFields(selected);
      if (!requestContextCurrent() ||
          snapshot.recordId != recordId ||
          currentRecord == null ||
          currentRecord.recordId != recordId ||
          currentRecord.revision != recordRevision ||
          currentRecord.authorityState != 'LOCAL_ONLY' ||
          currentRecord.pendingCommandId != null ||
          currentRecord.isDeleted ||
          !snapshot.permittedFields.containsAll(requiredFields) ||
          canonicalJson(snapshot.values) !=
              canonicalJson(currentRecord.values)) {
        throw const FormatException('LOCAL_PRINT_AUTHORIZATION_CHANGED');
      }
      return (
        bundle: bundle,
        docType: currentDocType,
        values: snapshot.values,
        permittedFields: snapshot.permittedFields,
        recordIdentity: canonicalJson({
          'recordId': snapshot.recordId,
          'revision': currentRecord.revision,
          'values': snapshot.values,
          'permittedFields': snapshot.permittedFields.toList()..sort(),
        }),
      );
    }

    final initial = await readAuthorizedContext();
    final bundleIdentity = canonicalJson(initial.bundle.toJson());
    final bytes = await buildPrintFormatPdf(
      format: selected,
      docType: initial.docType,
      englishCatalog: initial.bundle.englishCatalog,
      record: initial.values,
      useSystemFonts: widget.printPdf == null,
    );

    Future<void> reauthorizeLocalPrint() async {
      final latest = await readAuthorizedContext();
      if (canonicalJson(latest.bundle.toJson()) != bundleIdentity ||
          latest.recordIdentity != initial.recordIdentity) {
        throw const FormatException('LOCAL_PRINT_AUTHORIZATION_CHANGED');
      }
    }

    final pdfFiles = Stage092PdfFileService(
      printer: widget.printPdf == null
          ? null
          : (provideAuthorizedPdfBytes) async {
              final pdfBytes = await provideAuthorizedPdfBytes();
              await widget.printPdf!('${selected.id}-$recordId.pdf', pdfBytes);
              return true;
            },
    );
    final pdfBytes = Uint8List.fromList(bytes);
    if (saveToFiles) {
      final directory = await _safePdfDirectory();
      final safeRecordId = recordId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final path = p.join(
        directory.path,
        '${selected.id}-$safeRecordId-${DateTime.now().toUtc().microsecondsSinceEpoch}.pdf',
      );
      await pdfFiles.publish(
        pdfBytes: pdfBytes,
        destination: File(path),
        authorizeBeforePublish: reauthorizeLocalPrint,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: VentioText('native.ui.pdf_saved')),
        );
      }
    } else {
      await pdfFiles.printPdf(
        pdfBytes: pdfBytes,
        authorizeBeforePrint: reauthorizeLocalPrint,
      );
    }
  }

  Future<Directory> _safePdfDirectory() async {
    final documents = await getApplicationDocumentsDirectory();
    if (await FileSystemEntity.type(documents.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException(
        'The local documents folder is unavailable.',
      );
    }
    var current = Directory(await documents.resolveSymbolicLinks());
    for (final segment in const ['Ventio', 'Reports']) {
      final next = Directory(p.join(current.path, segment));
      var kind = await FileSystemEntity.type(next.path, followLinks: false);
      if (kind == FileSystemEntityType.notFound) {
        await next.create();
        kind = await FileSystemEntity.type(next.path, followLinks: false);
      }
      if (kind != FileSystemEntityType.directory) {
        throw const FileSystemException(
          'The local PDF folder is not a safe directory.',
        );
      }
      if (p.normalize(await next.resolveSymbolicLinks()) !=
          p.normalize(next.path)) {
        throw const FileSystemException(
          'The local PDF folder cannot contain links.',
        );
      }
      current = next;
    }
    return current;
  }

  Future<void> _refreshConflictSnapshot() async {
    final routeGeneration = _recordLoadGeneration;
    final refreshGeneration = ++_conflictRefreshGeneration;
    final store = widget.store;
    final applicationService = _applications;
    final session = store.authenticatedLocalSession;
    final moduleId = widget.moduleId;
    final definition = widget.definition;
    final scope = widget.scope;
    final record = _record;
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    final version = widget.moduleVersion;
    final clientFactory = widget.hostPackageClientFactory;
    bool currentRequest() =>
        mounted &&
        routeGeneration == _recordLoadGeneration &&
        refreshGeneration == _conflictRefreshGeneration &&
        identical(store, widget.store) &&
        identical(session, widget.store.authenticatedLocalSession) &&
        moduleId == widget.moduleId &&
        definition.name == widget.definition.name &&
        version == widget.moduleVersion &&
        identical(profile, widget.hostProfile) &&
        identical(vault, widget.credentialVault) &&
        identical(clientFactory, widget.hostPackageClientFactory) &&
        scope.organizationId == widget.scope.organizationId &&
        scope.companyId == widget.scope.companyId &&
        scope.branchId == widget.scope.branchId &&
        record.recordId == widget.record.recordId;
    if (profile == null || vault == null || version == null) {
      if (!currentRequest()) return;
      setState(() {
        _conflictRefreshError =
            'Connect to the authenticated Host to fetch its latest record.';
      });
      return;
    }
    setState(() {
      _refreshingConflict = true;
      _conflictRefreshError = null;
    });
    try {
      final client =
          clientFactory?.call(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          ) ??
          HostExtensionPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          );
      final bundle = await applicationService.readInstalledBundle(moduleId);
      if (!currentRequest()) return;
      final digest = sha256
          .convert(utf8.encode(canonicalJson(bundle.toJson())))
          .toString();
      final page = await client.queryRecords(
        companyId: profile.companyId,
        branchId: profile.branchId,
        moduleId: moduleId,
        version: version,
        docType: definition.name,
        recordId: record.recordId,
        sortField: null,
        limit: 1,
      );
      if (!currentRequest()) return;
      if (page.packageSha256 != digest) {
        throw const HostPackageTransportException(
          'LOCAL_PACKAGE_DIFFERS_FROM_HOST_APPROVED_RELEASE',
        );
      }
      if (definition.fields.any(
            (field) =>
                field.readPermission != null || field.writePermission != null,
          ) &&
          (page.readableFields == null ||
              page.writableFields == null ||
              page.creatableFields == null)) {
        throw const HostPackageTransportException(
          'HOST_FIELD_PERMISSIONS_MISSING',
        );
      }
      if (page.records.length != 1 ||
          page.records.single.recordId != record.recordId) {
        throw const HostPackageTransportException(
          'CONFLICT_RECORD_NOT_AVAILABLE',
        );
      }
      if (page.readableFields != null && page.writableFields != null) {
        if (!currentRequest()) return;
        await store.applyHostFieldPermissions(
          moduleId: moduleId,
          docTypeName: definition.name,
          scope: scope,
          readableFields: page.readableFields!,
          writableFields: page.writableFields!,
          creatableFields: page.creatableFields!,
          profile: profile,
        );
      }
      if (!currentRequest()) return;
      final hostRecord = page.records.single;
      final minimumRevision = record.hostRevision ?? 0;
      if (hostRecord.revision < minimumRevision) {
        throw const HostPackageTransportException(
          'HOST_RETURNED_STALE_CONFLICT_SNAPSHOT',
        );
      }
      if (!currentRequest()) return;
      await store.applyHostRecord(
        moduleId: moduleId,
        docTypeName: definition.name,
        scope: scope,
        recordId: hostRecord.recordId,
        revision: hostRecord.revision,
        values: hostRecord.values,
        updatedAtUtc: DateTime.parse(hostRecord.updatedAtUtc),
        readableFields: page.readableFields,
        writableFields: page.writableFields,
        creatableFields: page.creatableFields,
      );
      if (!currentRequest()) return;
      final latest = await applicationService.getRecord(
        moduleId: moduleId,
        docTypeName: definition.name,
        recordId: record.recordId,
        scope: scope,
      );
      if (currentRequest() && latest != null) setState(() => _record = latest);
    } catch (error) {
      if (currentRequest()) {
        setState(() => _conflictRefreshError = error.toString());
      }
    } finally {
      if (currentRequest()) setState(() => _refreshingConflict = false);
    }
  }

  Future<void> _editRecord({Map<String, dynamic>? initialValues}) async {
    final store = widget.store;
    final applicationService = _applications;
    final session = store.authenticatedLocalSession;
    final moduleId = widget.moduleId;
    final definition = widget.definition;
    final scope = widget.scope;
    final record = _record;
    final queue = widget.queue;
    final moduleVersion = widget.moduleVersion;
    final hostProfile = widget.hostProfile;
    final credentialVault = widget.credentialVault;
    final hostPackageClientFactory = widget.hostPackageClientFactory;
    final readableFields = widget.readableFields;
    final writableFields = widget.writableFields;
    final creatableFields = widget.creatableFields;
    bool currentRoute() =>
        mounted &&
        identical(store, widget.store) &&
        identical(session, widget.store.authenticatedLocalSession) &&
        moduleId == widget.moduleId &&
        definition.name == widget.definition.name &&
        moduleVersion == widget.moduleVersion &&
        identical(hostProfile, widget.hostProfile) &&
        identical(credentialVault, widget.credentialVault) &&
        identical(hostPackageClientFactory, widget.hostPackageClientFactory) &&
        identical(queue, widget.queue) &&
        _sameOptionalFieldSet(readableFields, widget.readableFields) &&
        _sameOptionalFieldSet(writableFields, widget.writableFields) &&
        _sameOptionalFieldSet(creatableFields, widget.creatableFields) &&
        scope.organizationId == widget.scope.organizationId &&
        scope.companyId == widget.scope.companyId &&
        scope.branchId == widget.scope.branchId &&
        record.recordId == widget.record.recordId;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: store,
          applicationService: applicationService,
          queue: queue,
          moduleId: moduleId,
          definition: definition,
          scope: scope,
          moduleVersion: moduleVersion,
          hostProfile: hostProfile,
          credentialVault: credentialVault,
          hostPackageClientFactory: hostPackageClientFactory,
          readableFields: readableFields,
          writableFields: writableFields,
          creatableFields: creatableFields,
          record: record,
          initialValues: initialValues,
        ),
      ),
    );
    if (!currentRoute()) return;
    await _loadRecord();
    if (mounted &&
        changed == true &&
        currentRoute() &&
        !_authorizationInvalidated) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _deleteRecord() async {
    final generation = _recordLoadGeneration;
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    final applicationService = _applications;
    final moduleId = widget.moduleId;
    final definition = widget.definition;
    final scope = widget.scope;
    final record = _record;
    final queue = widget.queue;
    final moduleVersion = widget.moduleVersion;
    final hostProfile = widget.hostProfile;
    bool currentAction() =>
        mounted &&
        generation == _recordLoadGeneration &&
        identical(store, widget.store) &&
        identical(session, widget.store.authenticatedLocalSession) &&
        moduleId == widget.moduleId &&
        definition.name == widget.definition.name &&
        scope.organizationId == widget.scope.organizationId &&
        scope.companyId == widget.scope.companyId &&
        scope.branchId == widget.scope.branchId &&
        record.recordId == widget.record.recordId;

    if (record.pendingCommandId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.delete_record'),
        content: const VentioText('native.ui.confirm_delete_record'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.delete_record'),
          ),
        ],
      ),
    );
    if (confirmed != true || !currentAction()) return;
    try {
      if (record.hostRevision == null) {
        if (session != null) {
          final attachments =
              _recordAttachments ?? await _openRecordAttachments();
          if (!currentAction()) return;
          await attachments.deleteLocalRecord(record: record, scope: scope);
        } else {
          await applicationService.deleteLocalRecord(
            moduleId: moduleId,
            docTypeName: definition.name,
            recordId: record.recordId,
            scope: scope,
          );
        }
      } else {
        final profile = hostProfile;
        final version = moduleVersion;
        final actor = profile?.actorId;
        final device = profile?.deviceId;
        if (profile == null ||
            queue == null ||
            version == null ||
            actor == null ||
            device == null) {
          throw const ExtensionStoreException(
            'HOST_COMMAND_QUEUE_UNAVAILABLE',
            'The Host identity and durable command queue are required to delete a shared record.',
          );
        }
        final commandId = createCommandId();
        final command = ExtensionRecordCommand.delete(
          commandId: commandId,
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
          recordId: record.recordId,
          expectedRevision: record.hostRevision!,
          actorId: actor,
          deviceId: device,
          moduleId: moduleId,
          moduleVersion: version,
          docType: definition.name,
          schemaVersion: definition.schemaVersion,
        );
        await queue.enqueue(command.envelope);
        await store.markRecordPending(
          recordId: record.recordId,
          scope: scope,
          commandId: commandId,
          operation: 'delete',
        );
      }
      if (mounted && currentAction()) Navigator.pop(context, true);
    } on AttachmentCleanupPendingException {
      if (mounted && currentAction()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.local_the_record_was_deleted'),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted && currentAction()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: VentioText('native.ui.delete_record_failed')),
        );
      }
    }
  }

  Future<void> _openRevisionHistory() async {
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    try {
      await store.requireLocalOwnerAuthority();
    } on Object {
      if (mounted &&
          identical(store, widget.store) &&
          identical(session, widget.store.authenticatedLocalSession)) {
        setState(() => _historyOwnerAdmitted = false);
      }
      return;
    }
    if (!mounted ||
        !identical(store, widget.store) ||
        !identical(session, widget.store.authenticatedLocalSession)) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => DynamicRecordRevisionHistoryPage(
          store: widget.store,
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          recordId: _record.recordId,
        ),
      ),
    );
  }

  Future<void> _refreshHistoryOwnerAdmission() async {
    final generation = ++_historyAdmissionGeneration;
    final store = widget.store;
    final session = store.authenticatedLocalSession;
    var admitted = false;
    try {
      await store.requireLocalOwnerAuthority();
      admitted = true;
    } on Object {
      admitted = false;
    }
    if (!mounted ||
        generation != _historyAdmissionGeneration ||
        !identical(store, widget.store)) {
      return;
    }
    LocalWorkspaceSession? currentSession;
    try {
      currentSession = store.authenticatedLocalSession;
    } on Object {
      // Store teardown may finish while the owner check is in flight.
      return;
    }
    if (mounted &&
        identical(session, currentSession) &&
        admitted != _historyOwnerAdmitted) {
      setState(() => _historyOwnerAdmitted = admitted);
    }
  }

  Future<void> _executeBusinessOperation(
    BusinessOperationDefinition operation,
  ) async {
    final queue = widget.queue;
    final profile = widget.hostProfile;
    final moduleVersion = widget.moduleVersion;
    final actor = profile?.actorId;
    final device = profile?.deviceId;
    final transitions = operation.effects
        .where((effect) => effect.type == 'document.transition')
        .toList(growable: false);
    final amendments = operation.effects
        .where((effect) => effect.type == 'document.amend')
        .toList(growable: false);
    final isAmendment = amendments.length == 1 && transitions.isEmpty;
    if (queue == null ||
        profile == null ||
        moduleVersion == null ||
        actor == null ||
        device == null ||
        _record.hostRevision == null ||
        _record.pendingCommandId != null ||
        _record.authorityState != 'HOST_ACCEPTED' ||
        (isAmendment
            ? _record.documentStatus != 2
            : transitions.length != 1 ||
                  transitions.single.targetStatus == null)) {
      return;
    }
    if (!isAmendment) {
      final transition = transitions.single;
      if ((transition.targetStatus == 1 && _record.documentStatus != 0) ||
          (transition.targetStatus == 2 && _record.documentStatus != 1)) {
        return;
      }
    }
    if (operation.inputs.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: VentioText(
            'native.ui.business_operation_inputs_unavailable',
          ),
        ),
      );
      return;
    }
    final commandId = createCommandId();
    final command = ExtensionBusinessOperationCommand.execute(
      commandId: commandId,
      tenantId: profile.tenantId,
      companyId: profile.companyId,
      branchId: profile.branchId,
      recordId: _record.recordId,
      expectedRevision: _record.hostRevision!,
      actorId: actor,
      deviceId: device,
      moduleId: widget.moduleId,
      moduleVersion: moduleVersion,
      docType: widget.definition.name,
      schemaVersion: widget.definition.schemaVersion,
      operationId: operation.id,
      operationVersion: operation.version,
      inputs: const {},
    );
    try {
      await queue.enqueue(command.envelope);
      if (isAmendment) {
        await widget.store.createAmendmentDraft(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          sourceRecordId: _record.recordId,
          scope: widget.scope,
          expectedSourceRevision: _record.hostRevision!,
          commandId: commandId,
          linkField: amendments.single.linkField!,
        );
      } else {
        await widget.store.markRecordPending(
          recordId: _record.recordId,
          scope: widget.scope,
          commandId: commandId,
        );
      }
      await _loadRecord();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.business_operation_queue_failed'),
          ),
        );
      }
    }
  }

  Future<void> _reviewConflict() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordConflictPage(
          store: widget.store,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          readableFields: widget.readableFields,
          writableFields: widget.writableFields,
          creatableFields: widget.creatableFields,
          record: _record,
        ),
      ),
    );
    if (!mounted || changed != true) return;
    await _loadRecord();
    if (_record.authorityState != 'CONFLICT' && mounted) {
      Navigator.pop(context, true);
    }
  }

  List<FieldDefinition> get _detailFields => widget.definition.detailFields
      .map(
        (name) =>
            widget.definition.fields.firstWhere((field) => field.name == name),
      )
      .where(
        (field) =>
            widget.readableFields?.contains(field.name) ??
            field.readPermission == null,
      )
      .toList(growable: false);

  Future<void> _showNotificationCenter() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) return;
    try {
      final notifications = await widget.store.refreshNotificationInbox();
      if (!mounted ||
          !identical(session, widget.store.authenticatedLocalSession)) {
        return;
      }
      final visibleNotifications = notifications.toList(growable: true);
      _notificationDialogSession = session;
      _notificationDialogModuleId = widget.moduleId;
      _notificationDialogScopeIdentity = canonicalJson({
        'organizationId': widget.scope.organizationId,
        'companyId': widget.scope.companyId,
        'branchId': widget.scope.branchId,
      });
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            _notificationDialogSetState = setDialogState;
            _notificationDialogItems = visibleNotifications;
            return AlertDialog(
              title: const Text('Notifications'),
              content: SizedBox(
                width: 560,
                child: visibleNotifications.isEmpty
                    ? const Text('No notifications.')
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final notification in visibleNotifications)
                            ListTile(
                              title: Text(notification.title),
                              subtitle: Text(notification.message),
                              leading: Icon(
                                notification.isRead
                                    ? Icons.notifications_none
                                    : Icons.notifications_active_outlined,
                              ),
                              onTap: () async {
                                try {
                                  if (!_notificationDialogContextIsCurrent()) {
                                    return;
                                  }
                                  if (notification.target == null) {
                                    await widget.store.notifications.markRead(
                                      session.workspaceId,
                                      session.userId,
                                      notification.notificationId,
                                    );
                                    if (!_notificationDialogContextIsCurrent()) {
                                      return;
                                    }
                                    setDialogState(
                                      () => visibleNotifications.removeWhere(
                                        (item) =>
                                            item.notificationId ==
                                            notification.notificationId,
                                      ),
                                    );
                                    return;
                                  }
                                  final target = await widget
                                      .store
                                      .notifications
                                      .authorizedNavigationTarget(
                                        workspaceId: session.workspaceId,
                                        recipientUserId: session.userId,
                                        notificationId:
                                            notification.notificationId,
                                      );
                                  if (!_notificationDialogContextIsCurrent() ||
                                      target == null) {
                                    return;
                                  }
                                  final rawType = await widget.store.getDocType(
                                    target.moduleId,
                                    target.docTypeName,
                                  );
                                  if (!_notificationDialogContextIsCurrent() ||
                                      rawType == null) {
                                    return;
                                  }
                                  final scope = RecordScope(
                                    organizationId: target.organizationId,
                                    companyId: target.companyId,
                                    branchId: target.branchId,
                                  );
                                  final record = await _applications.getRecord(
                                    moduleId: target.moduleId,
                                    docTypeName: target.docTypeName,
                                    recordId: target.recordId,
                                    scope: scope,
                                  );
                                  if (!_notificationDialogContextIsCurrent() ||
                                      record == null) {
                                    return;
                                  }
                                  final readableFields = await _applications
                                      .listReadableLocalFields(
                                        moduleId: target.moduleId,
                                        docTypeName: target.docTypeName,
                                      );
                                  if (!mounted ||
                                      !_notificationDialogContextIsCurrent()) {
                                    return;
                                  }
                                  await widget.store.notifications.markRead(
                                    session.workspaceId,
                                    session.userId,
                                    notification.notificationId,
                                  );
                                  if (!mounted ||
                                      !_notificationDialogContextIsCurrent()) {
                                    return;
                                  }
                                  if (!context.mounted) return;
                                  Navigator.pop(dialogContext);
                                  await Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => DynamicRecordDetailsPage(
                                        store: widget.store,
                                        applicationService: _applications,
                                        moduleId: target.moduleId,
                                        definition: DocTypeDefinition.fromJson(
                                          rawType,
                                        ),
                                        scope: scope,
                                        readableFields: readableFields,
                                        record: record,
                                      ),
                                    ),
                                  );
                                } on Object {
                                  if (mounted &&
                                      _notificationDialogContextIsCurrent()) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Notification is unavailable under current access.',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                              trailing: IconButton(
                                tooltip: 'Dismiss notification',
                                onPressed: () async {
                                  if (!_notificationDialogContextIsCurrent()) {
                                    return;
                                  }
                                  await widget.store.notifications.dismiss(
                                    session.workspaceId,
                                    session.userId,
                                    notification.notificationId,
                                  );
                                  if (!_notificationDialogContextIsCurrent()) {
                                    return;
                                  }
                                  setDialogState(() {
                                    visibleNotifications.removeWhere(
                                      (item) =>
                                          item.notificationId ==
                                          notification.notificationId,
                                    );
                                  });
                                },
                                icon: const Icon(Icons.close),
                              ),
                            ),
                        ],
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        ),
      );
      _notificationDialogSetState = null;
      _notificationDialogItems = null;
      _notificationDialogSession = null;
      _notificationDialogModuleId = null;
      _notificationDialogScopeIdentity = null;
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Notifications are unavailable.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_recordProjectionLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_grantCleanupOnly) {
      final session = widget.store.authenticatedLocalSession;
      if (session == null || !identical(session, _grantCleanupSessionToken)) {
        return Scaffold(
          appBar: AppBar(title: const VentioText('native.ui.form_save_failed')),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(context.ventioText('native.ui.form_save_failed')),
            ),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(
          title: const Text('Local sharing cleanup'),
          actions: [
            if (_printFormats.isNotEmpty && _canPrintRecord(_record))
              IconButton(
                tooltip: context.ventioText('native.ui.print_record'),
                onPressed: _printingRecord ? null : _printRecord,
                icon: _printingRecord
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print_outlined),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Stage098LocalRecordSharingSurface(
              key: ValueKey(
                'record-sharing-cleanup-${identityHashCode(session)}-${session.workspaceId}-${widget.moduleId}-${widget.definition.name}-${widget.record.recordId}-${widget.scope.organizationId}-${widget.scope.companyId}-${widget.scope.branchId}',
              ),
              store: widget.store,
              allowCreate: false,
              target: LocalRecordSharingTarget(
                workspaceId: session.workspaceId,
                moduleId: widget.moduleId,
                docTypeName: widget.definition.name,
                recordId: widget.record.recordId,
                scope: widget.scope,
              ),
            ),
          ],
        ),
      );
    }
    if (_authorizationInvalidated) {
      return Scaffold(
        appBar: AppBar(title: const VentioText('native.ui.form_save_failed')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.ventioText('native.ui.form_save_failed')),
          ),
        ),
      );
    }
    final record = _record;
    final commentSession = widget.store.authenticatedLocalSession;
    final commentTarget = commentSession == null
        ? null
        : LocalRecordCommentTarget(
            workspaceId: commentSession.workspaceId,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            recordId: record.recordId,
            scope: widget.scope,
          );
    final conflicted = record.authorityState == 'CONFLICT';
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleSystemBack());
      },
      child: Scaffold(
        key: ValueKey('dynamic-record-details:${record.recordId}'),
        appBar: AppBar(
          leading: Navigator.of(context).canPop()
              ? BackButton(onPressed: () => unawaited(_handleSystemBack()))
              : null,
          title: Text(
            context.ventioText(
              'native.ui.details_for_doctype',
              params: {
                'label': context.extensionMetadataText(
                  widget.definition.labelKey,
                  widget.definition.label,
                ),
              },
            ),
          ),
          actions: [
            if (commentSession != null)
              IconButton(
                key: const ValueKey('stage081-notification-center'),
                tooltip: 'Notifications',
                onPressed: _showNotificationCenter,
                icon: const Icon(Icons.notifications_outlined),
              ),
            if (_historyOwnerAdmitted &&
                record.authorityState == 'LOCAL_ONLY' &&
                record.pendingCommandId == null &&
                !record.isDeleted)
              IconButton(
                key: const ValueKey('record-revision-history-button'),
                tooltip: context.ventioText('native.ui.version_history'),
                onPressed: _openRevisionHistory,
                icon: const Icon(Icons.history),
              ),
            if (_printFormats.isNotEmpty)
              IconButton(
                tooltip: context.ventioText('native.ui.print_record'),
                onPressed: _canPrintRecord(record) ? _printRecord : null,
                icon: _printingRecord
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print_outlined),
              ),
            if (_printFormats.isNotEmpty)
              IconButton(
                tooltip: context.ventioText('native.ui.save_pdf'),
                onPressed: _canPrintRecord(record)
                    ? () => _printRecord(saveToFiles: true)
                    : null,
                icon: const Icon(Icons.save_alt),
              ),
            for (final action in widget.definition.actions.where(
              (item) => item.placement == 'recordDetails',
            ))
              if (_actionLabels[action.labelKey] case final label?)
                IconButton(
                  key: ValueKey('s055-action:${action.id}'),
                  tooltip: label,
                  onPressed:
                      _recordProjectionLoading || _authorizationInvalidated
                      ? null
                      : () => _invokeLocalAction(action),
                  icon: Icon(switch (action.kind) {
                    'openList' => Icons.list_alt,
                    'editRecord' => Icons.edit_outlined,
                    _ => Icons.delete_outline,
                  }),
                ),
            if (widget.definition.operations.contains('delete'))
              IconButton(
                tooltip: context.ventioText('native.ui.delete_record'),
                onPressed: record.pendingCommandId == null
                    ? _deleteRecord
                    : null,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        floatingActionButton:
            !conflicted &&
                record.documentStatus == 0 &&
                widget.definition.operations.contains('update') &&
                widget.definition.formFields.any((name) {
                  final field = widget.definition.fields.firstWhere(
                    (field) => field.name == name,
                  );
                  return widget.writableFields?.contains(field.name) ??
                      field.writePermission == null;
                })
            ? FloatingActionButton.extended(
                onPressed: _editRecord,
                icon: const Icon(Icons.edit_outlined),
                label: const VentioText('native.ui.edit_record'),
              )
            : null,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                RuntimeLocalOnlyNotice(
                  title: switch (record.authorityState) {
                    'HOST_ACCEPTED' => 'Host accepted record',
                    'PENDING' => 'Waiting for Host receipt',
                    'CONFLICT' => 'Host revision conflict',
                    'REJECTED' => 'Host rejected this operation',
                    _ => 'Provisional device record',
                  },
                  body: switch (record.authorityState) {
                    'HOST_ACCEPTED' =>
                      'Host revision ${record.hostRevision ?? record.revision} is authoritative. Local edits remain provisional until accepted.',
                    'PENDING' =>
                      'This record has a durable command in the local queue and is not shared until the Host returns a real receipt.',
                    'CONFLICT' =>
                      'The Host has revision ${record.hostRevision ?? 'unknown'}. Local values are preserved separately until you review the latest Host version.',
                    'REJECTED' =>
                      'The Host denied the queued operation. Local values are preserved on this device.',
                    _ =>
                      'The record is stored locally. A Host receipt is required before it becomes shared data.',
                  },
                  icon: record.authorityState == 'HOST_ACCEPTED'
                      ? Icons.verified_user_outlined
                      : Icons.info_outline,
                ),
                if (_printTemplateUnavailable) ...[
                  const SizedBox(height: 8),
                  const Text('The optional print template is unavailable.'),
                ],
                if (_availableLifecycleTransitions.isNotEmpty ||
                    _lifecycleTransitionPending) ...[
                  const SizedBox(height: 12),
                  for (final transition in _availableLifecycleTransitions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton.tonalIcon(
                        key: ValueKey(
                          'document-lifecycle-transition:${transition.id}',
                        ),
                        onPressed:
                            _recordProjectionLoading ||
                                _lifecycleTransitionPending ||
                                _authorizationInvalidated
                            ? null
                            : () => _runLifecycleTransition(transition),
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(_lifecycleTransitionLabel(transition)),
                      ),
                    ),
                  if (_lifecycleTransitionPending)
                    const LinearProgressIndicator(
                      key: ValueKey('document-lifecycle-transition-progress'),
                    ),
                ],
                for (final operation in widget.definition.businessOperations)
                  if (operation.effects.any((effect) {
                    if (effect.type == 'document.amend') {
                      return record.documentStatus == 2;
                    }
                    return effect.type == 'document.transition' &&
                        ((effect.targetStatus == 1 &&
                                record.documentStatus == 0) ||
                            (effect.targetStatus == 2 &&
                                record.documentStatus == 1));
                  })) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed:
                          record.authorityState == 'HOST_ACCEPTED' &&
                              record.pendingCommandId == null
                          ? () => _executeBusinessOperation(operation)
                          : null,
                      icon: Icon(
                        operation.effects.any(
                              (effect) =>
                                  effect.type == 'document.transition' &&
                                  effect.targetStatus == 1,
                            )
                            ? Icons.task_alt
                            : operation.effects.any(
                                (effect) => effect.type == 'document.amend',
                              )
                            ? Icons.copy_outlined
                            : Icons.cancel_outlined,
                      ),
                      label: VentioText(
                        operation.effects.any(
                              (effect) =>
                                  effect.type == 'document.transition' &&
                                  effect.targetStatus == 1,
                            )
                            ? 'native.ui.submit_document'
                            : operation.effects.any(
                                (effect) => effect.type == 'document.amend',
                              )
                            ? 'native.ui.amend_document'
                            : 'native.ui.cancel_document',
                      ),
                    ),
                  ],
                if (conflicted) ...[
                  const SizedBox(height: 12),
                  if (_conflictRefreshError != null)
                    Text(
                      _conflictRefreshError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (record.conflictValues == null)
                    FilledButton.icon(
                      onPressed: _refreshingConflict
                          ? null
                          : _refreshConflictSnapshot,
                      icon: _refreshingConflict
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: Text(
                        _refreshingConflict
                            ? 'Fetching Host version…'
                            : 'Fetch latest Host version',
                      ),
                    )
                  else ...[
                    Text(
                      context.ventioText(
                        'native.ui.host_snapshot_revision',
                        params: {'revision': record.conflictRevision},
                      ),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    OutlinedButton.icon(
                      onPressed: _refreshingConflict
                          ? null
                          : _refreshConflictSnapshot,
                      icon: const Icon(Icons.refresh),
                      label: const VentioText('native.ui.refresh_host_version'),
                    ),
                    FilledButton.icon(
                      onPressed: _reviewConflict,
                      icon: const Icon(Icons.compare_arrows),
                      label: const VentioText(
                        'native.ui.review_and_resolve_conflict',
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final field in _detailFields) ...[
                          Text(
                            context.extensionMetadataText(
                              field.labelKey,
                              field.label,
                            ),
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            runtimeReferenceDisplayValue(
                              context,
                              field,
                              record.values[field.name],
                              moduleId: widget.moduleId,
                              labels: _referenceLabels,
                            ),
                          ),
                          const Divider(height: 24),
                        ],
                        Text(
                          context.ventioText(
                            'native.ui.local_host_revision',
                            params: {
                              'localRevision': record.revision,
                              'hostRevision': record.hostRevision ?? 'none',
                              'syncState': record.syncState,
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_relationshipsLoading) const LinearProgressIndicator(),
                if (_relationshipError case final error?) Text(error),
                for (final relationship in _relationships)
                  _relationshipCard(relationship),
                if (_recordAttachments case final attachments?)
                  LocalRecordAttachmentsPanel(
                    service: attachments,
                    record: record,
                    scope: widget.scope,
                  )
                else if (_attachmentError != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(_attachmentError!),
                    ),
                  ),
                if (commentTarget != null &&
                    record.authorityState == 'LOCAL_ONLY' &&
                    record.pendingCommandId == null &&
                    record.documentStatus != 2 &&
                    !record.isDeleted)
                  Stage096InternalNotesPanel(
                    key: _internalNotesPanelKey,
                    loadNotes: () => widget.store.internalNotes.listNotes(
                      target: commentTarget,
                      visibilityScopeId: 'internal',
                    ),
                    addNote: (body) async {
                      await widget.store.internalNotes.addNote(
                        target: commentTarget,
                        visibilityScopeId: 'internal',
                        body: body,
                      );
                    },
                    editNote: (noteId, body) async {
                      await widget.store.internalNotes.editNote(
                        target: commentTarget,
                        noteId: noteId,
                        body: body,
                      );
                    },
                    loadMentionRecipientUserIds: (noteId) =>
                        widget.store.loadMentionRecipientUserIds(
                          target: commentTarget,
                          contentKind: Stage097MentionContentKind.internalNote,
                          contentId: noteId,
                          visibilityScopeId: 'internal',
                        ),
                    editNoteWithMentions: (noteId, body, recipientIds) async {
                      final eligibleIds =
                          await _filterCurrentMentionRecipientIds(
                            target: commentTarget,
                            contentKind:
                                Stage097MentionContentKind.internalNote,
                            recipientUserIds: recipientIds,
                            visibilityScopeId: 'internal',
                          );
                      await widget.store.internalNotes.editNote(
                        target: commentTarget,
                        noteId: noteId,
                        body: body,
                        mentionRecipientUserIds: eligibleIds,
                      );
                    },
                    deleteNote: (noteId) => widget.store.internalNotes
                        .deleteNote(target: commentTarget, noteId: noteId),
                    currentSession: () =>
                        widget.store.authenticatedLocalSession,
                    eligibleMentionRecipients: _noteMentionRecipients,
                    addNoteWithMentions: (body, recipientIds) async {
                      final eligibleIds =
                          await _filterCurrentMentionRecipientIds(
                            target: commentTarget,
                            contentKind:
                                Stage097MentionContentKind.internalNote,
                            recipientUserIds: recipientIds,
                            visibilityScopeId: 'internal',
                          );
                      await widget.store.internalNotes.addNote(
                        target: commentTarget,
                        visibilityScopeId: 'internal',
                        body: body,
                        mentionRecipientUserIds: eligibleIds,
                      );
                    },
                    canManageNote: (note) =>
                        widget.store.authenticatedLocalSession?.userId ==
                        note.authorUserId,
                  ),
                if (commentSession != null &&
                    commentTarget != null &&
                    record.authorityState == 'LOCAL_ONLY' &&
                    record.pendingCommandId == null &&
                    record.documentStatus != 2 &&
                    !record.isDeleted)
                  LocalRecordCommentsPanel(
                    key: _commentsPanelKey,
                    loadComments: () =>
                        widget.store.recordComments.listComments(commentTarget),
                    addComment: (body) async {
                      await widget.store.recordComments.addComment(
                        target: commentTarget,
                        body: body,
                      );
                    },
                    eligibleMentionRecipients: _commentMentionRecipients,
                    addCommentWithMentions: (body, recipientIds) async {
                      final eligibleIds =
                          await _filterCurrentMentionRecipientIds(
                            target: commentTarget,
                            contentKind: Stage097MentionContentKind.comment,
                            recipientUserIds: recipientIds,
                          );
                      await widget.store.recordComments.addComment(
                        target: commentTarget,
                        body: body,
                        mentionRecipientUserIds: eligibleIds,
                      );
                    },
                    editComment: (commentId, body) async {
                      await widget.store.recordComments.editComment(
                        target: commentTarget,
                        commentId: commentId,
                        body: body,
                      );
                    },
                    loadMentionRecipientUserIds: (commentId) =>
                        widget.store.loadMentionRecipientUserIds(
                          target: commentTarget,
                          contentKind: Stage097MentionContentKind.comment,
                          contentId: commentId,
                        ),
                    editCommentWithMentions:
                        (commentId, body, recipientIds) async {
                          final eligibleIds =
                              await _filterCurrentMentionRecipientIds(
                                target: commentTarget,
                                contentKind: Stage097MentionContentKind.comment,
                                recipientUserIds: recipientIds,
                              );
                          await widget.store.recordComments.editComment(
                            target: commentTarget,
                            commentId: commentId,
                            body: body,
                            mentionRecipientUserIds: eligibleIds,
                          );
                        },
                    deleteComment: (commentId) =>
                        widget.store.recordComments.deleteComment(
                          target: commentTarget,
                          commentId: commentId,
                        ),
                  ),
                if (commentSession != null &&
                    const {
                      'LOCAL_ONLY',
                      'HOST_ACCEPTED',
                    }.contains(record.authorityState) &&
                    !record.isDeleted)
                  Stage098LocalRecordSharingSurface(
                    key: ValueKey(
                      'record-sharing-${identityHashCode(commentSession)}-${commentSession.workspaceId}-${record.moduleId}-${record.docTypeName}-${record.recordId}-${widget.scope.organizationId}-${widget.scope.companyId}-${widget.scope.branchId}',
                    ),
                    store: widget.store,
                    allowCreate:
                        record.authorityState == 'LOCAL_ONLY' &&
                        record.pendingCommandId == null,
                    target: LocalRecordSharingTarget(
                      workspaceId: commentSession.workspaceId,
                      moduleId: record.moduleId,
                      docTypeName: record.docTypeName,
                      recordId: record.recordId,
                      scope: widget.scope,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
