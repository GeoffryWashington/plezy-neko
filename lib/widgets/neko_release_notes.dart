import 'package:flutter/material.dart';

/// Renders the small slice of Markdown the fork's release notes use —
/// `#`/`##` headings, `-` bullets, `**bold**`, `*italic*` and `` `code` `` —
/// instead of showing the markers as text. Anything else passes through as
/// plain text.
class NekoReleaseNotes extends StatelessWidget {
  const NekoReleaseNotes({super.key, required this.notes});

  final String notes;

  static final _inline = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`|\*([^*\s][^*]*?)\*');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium ?? const TextStyle();
    final children = <Widget>[];
    var pendingGap = false;

    void add(Widget child, {double gapBefore = 0}) {
      if (children.isNotEmpty) {
        final gap = pendingGap && gapBefore < 8 ? 8.0 : gapBefore;
        if (gap > 0) children.add(SizedBox(height: gap));
      }
      pendingGap = false;
      children.add(child);
    }

    for (final rawLine in notes.replaceAll('\r\n', '\n').split('\n')) {
      final line = rawLine.trimRight();
      final trimmed = line.trimLeft();
      if (trimmed.isEmpty) {
        pendingGap = true;
        continue;
      }
      final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
      if (heading != null) {
        final style = (heading.group(1)!.length <= 1 ? theme.textTheme.titleMedium : theme.textTheme.titleSmall)
            ?.copyWith(fontWeight: FontWeight.w700);
        add(Text.rich(_spans(heading.group(2)!, style ?? body)), gapBefore: 12);
        continue;
      }
      final bullet = RegExp(r'^[-*+]\s+(.*)$').firstMatch(trimmed);
      if (bullet != null) {
        add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 8),
                child: Text('•', style: body),
              ),
              Expanded(child: Text.rich(_spans(bullet.group(1)!, body))),
            ],
          ),
          gapBefore: 4,
        );
        continue;
      }
      add(Text.rich(_spans(trimmed, body)), gapBefore: 4);
    }

    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  TextSpan _spans(String text, TextStyle base) {
    final spans = <InlineSpan>[];
    var index = 0;
    for (final match in _inline.allMatches(text)) {
      if (match.start > index) spans.add(TextSpan(text: text.substring(index, match.start)));
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            text: match.group(1),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(2),
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: match.group(3),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      }
      index = match.end;
    }
    if (index < text.length) spans.add(TextSpan(text: text.substring(index)));
    return TextSpan(style: base, children: spans);
  }
}
