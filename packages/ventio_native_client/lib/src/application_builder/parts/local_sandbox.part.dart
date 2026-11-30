part of '../builder_studio_shell.dart';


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
        title: const VentioText('native.ui.local_reset_sandbox'),
        content: const VentioText(
          'native.ui.local_this_permanently_deletes_the',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.local_reset_sandbox_2'),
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
        title: const VentioText('native.ui.local_delete_sandbox'),
        content: const VentioText(
          'native.ui.local_all_sandbox_data_application',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.local_delete_sandbox_2'),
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
        title: const VentioText('native.ui.local_disposable_sandbox'),
        actions: [
          IconButton(
            tooltip: context.ventioText('native.ui.local_reset_sandbox_2'),
            onPressed: _busy || session == null ? null : _reset,
            icon: const Icon(Icons.restart_alt),
          ),
          IconButton(
            tooltip: context.ventioText(
              'native.ui.local_delete_sandbox_and_close',
            ),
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
                  child: BuilderLocalOnlyNotice(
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
