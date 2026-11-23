/// Help — the questions the first weeks raise, answered where they are asked.
library;

import 'package:flutter/material.dart';

import '../domain/help.dart';
import '../screens/tour.dart';
import '../theme.dart';
import '../widgets/primitives.dart';

Future<void> showHelpSheet(BuildContext context) => showAppSheet(
  context,
  (ctx) => const _HelpSheet(),
  footer: (ctx) => PrimaryButton('Done', onTap: () => Navigator.pop(ctx)),
);

/// The first-launch tour again. Nothing is stored: having seen it once is already true.
Future<void> replayTour(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (ctx) =>
        TourScreen(onDone: () => Navigator.of(ctx).pop(), doneLabel: 'Finish', skipLabel: 'Close'),
  ),
);

class _HelpSheet extends StatefulWidget {
  const _HelpSheet();
  @override
  State<_HelpSheet> createState() => _HelpSheetState();
}

class _HelpSheetState extends State<_HelpSheet> {
  /// One at a time. Eight open answers is a page of text to search again.
  int? _open;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Help',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600, color: c.ink),
          ),
          const SizedBox(height: 14),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < helpTopics.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.line),
                  _topic(c, i),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topic(Palette c, int i) {
    final t = helpTopics[i];
    final open = _open == i;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = open ? null : i),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        t.question,
                        style: sans(c, size: 14.5, color: c.ink, weight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more_rounded, size: 20, color: c.ink3),
                  ),
                ],
              ),
            ),
          ),
        ),
        SmoothReveal(
          visible: open,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              t.answer,
              style: sans(c, size: 13.5, color: c.ink2).copyWith(height: 1.45),
            ),
          ),
        ),
      ],
    );
  }
}
