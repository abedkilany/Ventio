import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../applications/local_application_navigation_catalog.dart';
import '../platform/attachments/local_record_attachment_service.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_global_search_service.dart';
import 'dynamic_record_details_page.dart';

class LocalGlobalSearchPage extends StatefulWidget {
  const LocalGlobalSearchPage({
    required this.store,
    required this.applicationService,
    required this.scope,
    this.attachmentServiceFactory,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService applicationService;
  final RecordScope scope;
  final LocalRecordAttachmentServiceFactory? attachmentServiceFactory;

  @override
  State<LocalGlobalSearchPage> createState() => _LocalGlobalSearchPageState();
}

class _LocalGlobalSearchPageState extends State<LocalGlobalSearchPage>
    with WidgetsBindingObserver {
  final _queryController = TextEditingController();
  late LocalGlobalSearchService _search;
  late LocalApplicationNavigationCatalog _navigation;
  LocalGlobalSearchResponse _response = const LocalGlobalSearchResponse(
    results: [],
    isTruncated: false,
  );
  String? _error;
  bool _loading = false;
  String? _openingResult;
  int _requestGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeServices();
  }

  @override
  void didUpdateWidget(covariant LocalGlobalSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store) ||
        oldWidget.scope != widget.scope ||
        !identical(oldWidget.applicationService, widget.applicationService)) {
      _initializeServices();
      if (_queryController.text.trim().isNotEmpty) {
        unawaited(_submitSearch());
      }
    }
  }

  void _initializeServices() {
    _search = LocalGlobalSearchService(
      store: widget.store,
      applications: widget.applicationService,
      scope: widget.scope,
    );
    _navigation = LocalApplicationNavigationCatalog(widget.store);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _queryController.text.trim().isNotEmpty) {
      unawaited(_submitSearch());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _submitSearch() async {
    final generation = ++_requestGeneration;
    final rawQuery = _queryController.text;
    setState(() {
      _loading = true;
      _error = null;
      _openingResult = null;
    });
    try {
      final response = await _search.search(rawQuery);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _response = response;
        _loading = false;
      });
    } on ArgumentError {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _response = const LocalGlobalSearchResponse(
          results: [],
          isTruncated: false,
        );
        _loading = false;
        _error =
            'Enter a query of 256 characters or fewer without control characters.';
      });
    } on Object {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _response = const LocalGlobalSearchResponse(
          results: [],
          isTruncated: false,
        );
        _loading = false;
        _error = 'Search is unavailable under the current workspace policy.';
      });
    }
  }

  String _resultKey(LocalGlobalSearchResult result) =>
      '${result.moduleId}::${result.docTypeName}::${result.recordId}';

  Future<void> _openResult(LocalGlobalSearchResult result) async {
    final resultKey = _resultKey(result);
    if (_openingResult != null) return;
    setState(() {
      _openingResult = resultKey;
      _error = null;
    });
    try {
      // Re-run against current permissions before acting on a potentially
      // stale result left on screen while another role/session changed.
      final current = await _search.search(_queryController.text);
      final isStillAuthorized = current.results.any(
        (candidate) => _resultKey(candidate) == resultKey,
      );
      if (!isStillAuthorized) {
        if (!mounted) return;
        setState(() {
          _response = current;
          _openingResult = null;
          _error = 'This result is no longer available. Search again.';
        });
        return;
      }

      final target = await _navigation.resolveTarget(result.routeId);
      if (target == null ||
          target.moduleId != result.moduleId ||
          target.docTypeName != result.docTypeName) {
        throw const LocalGlobalSearchException(
          'The result route is no longer available.',
        );
      }
      final rawDefinition = await widget.applicationService.getDocType(
        target.moduleId,
        target.docTypeName,
      );
      if (rawDefinition == null) {
        throw const LocalGlobalSearchException(
          'The result route is no longer available.',
        );
      }
      final definition = DocTypeDefinition.fromJson(rawDefinition);
      if (definition.moduleId != target.moduleId ||
          definition.name != target.docTypeName ||
          !definition.operations.contains('read')) {
        throw const LocalGlobalSearchException(
          'The result route is no longer available.',
        );
      }
      final record = await widget.applicationService.getRecord(
        moduleId: result.moduleId,
        docTypeName: result.docTypeName,
        recordId: result.recordId,
        scope: widget.scope,
      );
      if (record == null) {
        throw const LocalGlobalSearchException(
          'The result is no longer available.',
        );
      }
      if (!mounted) return;
      setState(() => _openingResult = null);
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => DynamicRecordDetailsPage(
            store: widget.store,
            applicationService: widget.applicationService,
            moduleId: target.moduleId,
            definition: definition,
            scope: widget.scope,
            moduleVersion: target.moduleVersion,
            record: record,
            attachmentServiceFactory: widget.attachmentServiceFactory,
          ),
        ),
      );
      if (mounted && _queryController.text.trim().isNotEmpty) {
        await _submitSearch();
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _openingResult = null;
        _error = 'The result is no longer available under the current policy.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Global search')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('s060-global-search-query'),
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  maxLength: LocalGlobalSearchService.maxQueryCharacters,
                  decoration: const InputDecoration(
                    labelText: 'Search installed applications',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onSubmitted: (_) => _submitSearch(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('s060-global-search-submit'),
                onPressed: _loading ? null : _submitSearch,
                icon: const Icon(Icons.search),
                label: const Text('Search'),
              ),
            ],
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_error!, key: const ValueKey('s060-search-error')),
            ),
          if (_response.isTruncated)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Showing up to 50 results.'),
            ),
          Expanded(
            child: _response.results.isEmpty
                ? Center(
                    child: Text(
                      _loading
                          ? 'Searching…'
                          : _queryController.text.trim().isEmpty
                          ? 'Enter a search term.'
                          : 'No matching records were found.',
                    ),
                  )
                : ListView.builder(
                    itemCount: _response.results.length,
                    itemBuilder: (context, index) {
                      final result = _response.results[index];
                      final key = _resultKey(result);
                      return ListTile(
                        key: ValueKey('s060-search-result:$key'),
                        title: Text(result.recordLabel),
                        subtitle: Text(
                          '${result.moduleName} · ${result.docTypeLabel} · ${result.recordId}',
                        ),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: _openingResult == null
                            ? () => _openResult(result)
                            : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
