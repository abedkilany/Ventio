part of '../extension_studio_page.dart';

class LocalSandboxPage extends StatefulWidget {
  const LocalSandboxPage({required this.service, super.key});

  final LocalSandboxService service;

  @override
  State<LocalSandboxPage> createState() => _LocalSandboxPageState();
}

class _LocalSandboxPageState extends State<LocalSandboxPage> {
  LocalSandboxSession? _session;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final session = await widget.service.create();
      if (!mounted) {
        await session.closeAndDelete();
        return;
      }
      setState(() {
        _session = session;
        _busy = false;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _reset() async {
    final session = _session;
    if (session == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset sandbox?'),
        content: const Text(
          'This permanently deletes the sandbox application data, records, queue and files, then creates a new empty sandbox.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset sandbox'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await widget.service.reset(session);
      if (mounted) {
        setState(() {
          _session = next;
          _busy = false;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _deleteAndClose() async {
    final session = _session;
    if (session == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete sandbox?'),
        content: const Text(
          'All sandbox data, application packages, records, queue entries and files will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete sandbox'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.delete(session);
      if (!mounted) return;
      _session = null;
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    final session = _session;
    if (session != null) unawaited(session.closeAndDelete());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Disposable sandbox'),
        actions: [
          IconButton(
            tooltip: 'Reset sandbox',
            onPressed: _busy || session == null ? null : _reset,
            icon: const Icon(Icons.restart_alt),
          ),
          IconButton(
            tooltip: 'Delete sandbox and close',
            onPressed: _busy || session == null ? null : _deleteAndClose,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : session == null
          ? const SizedBox.shrink()
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _LocalOnlyNotice(
                    title: 'Empty test workspace',
                    body:
                        'No live records, attachments, Host queue or settings are copied. Import only the declarative application package you want to test.',
                    icon: Icons.science_outlined,
                  ),
                ),
                Expanded(
                  child: ExtensionStudioPage(
                    key: ValueKey(session.id),
                    store: session.store,
                    queue: session.queue,
                    standaloneMode: true,
                    sandboxMode: true,
                    recoverPendingAttachmentDeletions: (_) =>
                        session.attachments.recoverPendingRecordDeletions(),
                  ),
                ),
              ],
            ),
    );
  }
}
