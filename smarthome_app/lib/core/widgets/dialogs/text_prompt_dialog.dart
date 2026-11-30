import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core.dart';

/// Asks for one value (a password, a PIN, a name) in a dialog; null when
/// cancelled.
///
/// The dialog owns its text controller and disposes it in [State.dispose],
/// after the closing animation. A controller disposed by the caller as soon
/// as `showDialog` returns is still used by the field while the dialog fades
/// out, which throws and paints the red error screen.
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  required String label,
  required String confirmLabel,
  String? message,
  String? notice,
  String initialValue = '',
  bool obscure = false,
  bool digitsOnly = false,
  int? maxLength,
  String? Function(String value)? validate,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: title,
        label: label,
        confirmLabel: confirmLabel,
        message: message,
        notice: notice,
        initialValue: initialValue,
        obscure: obscure,
        digitsOnly: digitsOnly,
        maxLength: maxLength,
        validate: validate,
      ),
    );

class TextPromptDialog extends StatefulWidget {
  const TextPromptDialog({
    super.key,
    required this.title,
    required this.label,
    required this.confirmLabel,
    this.message,
    this.notice,
    this.initialValue = '',
    this.obscure = false,
    this.digitsOnly = false,
    this.maxLength,
    this.validate,
  });

  final String title;
  final String label;
  final String confirmLabel;
  final String? message;

  /// Shown above the field in the error colour (e.g. "Sai mã PIN, còn 2 lần thử").
  final String? notice;
  final String initialValue;
  final bool obscure;
  final bool digitsOnly;
  final int? maxLength;

  /// The error text for [value], or null when it may be submitted. Without
  /// it, any non-empty value is accepted.
  final String? Function(String value)? validate;

  @override
  State<TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<TextPromptDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialValue);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = widget.digitsOnly ? _controller.text.trim() : _controller.text;
    final error = widget.validate?.call(value) ?? (value.trim().isEmpty ? '' : null);
    if (error != null) {
      setState(() => _error = error.isEmpty ? null : error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.message != null) ...[
            Text(widget.message!),
            const SizedBox(height: AppSpacing.md),
          ],
          if (widget.notice != null) ...[
            Text(
              widget.notice!,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: widget.obscure,
            keyboardType: widget.digitsOnly ? TextInputType.number : null,
            inputFormatters: widget.digitsOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
            maxLength: widget.maxLength,
            decoration: InputDecoration(labelText: widget.label, errorText: _error),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
