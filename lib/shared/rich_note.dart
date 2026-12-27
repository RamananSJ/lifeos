import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';

/// Shows note text with `# headings`, `**bold**`, `- bullets` and tappable links.
class RichNote extends StatefulWidget {
  const RichNote(this.text, {super.key});
  final String text;
  @override
  State<RichNote> createState() => _RichNoteState();
}

class _RichNoteState extends State<RichNote> {
  final _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  List<InlineSpan> _inline(String line, Color link) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in RegExp(r'\*\*(.+?)\*\*|(https?://[^\s<>)]+)').allMatches(line)) {
      spans.add(TextSpan(text: line.substring(at, m.start)));
      if (m[1] != null) {
        spans.add(TextSpan(text: m[1], style: const TextStyle(fontWeight: FontWeight.w700)));
      } else {
        final tap = TapGestureRecognizer()..onTap = () => Platform.openUrl(m[2]!);
        _taps.add(tap);
        spans.add(TextSpan(text: m[2], recognizer: tap, style: TextStyle(color: link, decoration: TextDecoration.underline)));
      }
      at = m.end;
    }
    return spans..add(TextSpan(text: line.substring(at)));
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final theme = Theme.of(context);
    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final line in widget.text.split('\n'))
          if (RegExp(r'^(#{1,3})\s+(.*)').firstMatch(line) case final h?)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text.rich(TextSpan(children: _inline(h[2]!, theme.colorScheme.primary)),
                  style: h[1]!.length == 1 ? theme.textTheme.titleLarge : theme.textTheme.titleMedium),
            )
          else if (RegExp(r'^\s*[-*]\s+(.*)').firstMatch(line) case final b?)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  '),
                Expanded(child: Text.rich(TextSpan(children: _inline(b[1]!, theme.colorScheme.primary)))),
              ]),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(TextSpan(children: _inline(line, theme.colorScheme.primary)), style: theme.textTheme.bodyLarge),
            ),
      ]),
    );
  }
}
