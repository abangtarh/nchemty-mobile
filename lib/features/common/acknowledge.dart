import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/strings.dart';
import '../auth/auth_controller.dart';

/// Show the key terms of a money-moving action and require the member to read
/// them, sign (type their name) and agree, then confirm with the device lock.
///
/// This is an IN-APP acknowledgement used by the loan, shares and investment
/// flows. Unlike the savings application, it is not yet recorded on the server;
/// a follow-up ACAO change will store it. Returns true only when the member
/// agreed, signed and passed the device lock.
Future<bool> acknowledgeTerms(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required List<String> points,
  String? confirmLabel,
}) async {
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AcknowledgeSheet(
        title: title,
        points: points,
        confirmLabel: confirmLabel ?? tr('Agree & continue', 'Accepter et continuer')),
  );
  if (agreed != true || !context.mounted) return false;
  return ref.read(authProvider.notifier).confirmIdentity('Confirm: $title');
}

class _AcknowledgeSheet extends StatefulWidget {
  const _AcknowledgeSheet({required this.title, required this.points, required this.confirmLabel});
  final String title;
  final List<String> points;
  final String confirmLabel;

  @override
  State<_AcknowledgeSheet> createState() => _AcknowledgeSheetState();
}

class _AcknowledgeSheetState extends State<_AcknowledgeSheet> {
  final _name = TextEditingController();
  bool _agreed = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _agreed && _name.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(
          left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final p in widget.points)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('•  '),
                          Expanded(child: Text(p, style: const TextStyle(fontSize: 13))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: tr('Type your full name to confirm',
                    'Saisissez votre nom complet pour confirmer')),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _agreed,
            onChanged: (v) => setState(() => _agreed = v ?? false),
            title: Text(tr('I have read and agree to these terms.',
                'J\'ai lu et j\'accepte ces conditions.')),
          ),
          FilledButton(
            onPressed: ok ? () => Navigator.pop(context, true) : null,
            child: Text(widget.confirmLabel),
          ),
        ],
      ),
    );
  }
}
