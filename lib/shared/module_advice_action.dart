import 'package:flutter/material.dart';

import 'advice_service.dart';

class ModuleAdviceAction extends StatefulWidget {
  const ModuleAdviceAction({
    super.key,
    required this.moduleName,
    required this.service,
    this.disclaimer,
  });

  final String moduleName;
  final AdviceService service;
  final String? disclaimer;

  @override
  State<ModuleAdviceAction> createState() => _ModuleAdviceActionState();
}

class _ModuleAdviceActionState extends State<ModuleAdviceAction> {
  bool _busy = false;

  Future<void> _getAdvice() async {
    setState(() => _busy = true);
    String title;
    String message;
    var succeeded = false;
    try {
      message = await widget.service.getAdvice();
      title = '${widget.moduleName} Advice';
      succeeded = true;
    } catch (error) {
      title = '${widget.moduleName} Advice Unavailable';
      message = 'Could not get advice. $error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;

    final key = widget.moduleName.toLowerCase();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: Key('${key}_advice_dialog'),
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message,
                key: Key(
                  succeeded
                      ? '${key}_advice_text'
                      : '${key}_advice_error',
                ),
              ),
              if (succeeded && widget.disclaimer != null) ...[
                const SizedBox(height: 12),
                Text(
                  widget.disclaimer!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            key: Key('${key}_advice_close_button'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.moduleName.toLowerCase();
    return TextButton.icon(
      key: Key('${key}_advice_button'),
      onPressed: _busy ? null : _getAdvice,
      icon: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.auto_awesome),
      label: Text(_busy ? 'Getting advice…' : 'Get Advice'),
    );
  }
}
