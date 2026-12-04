import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/neko_release_notes.dart';

void main() {
  testWidgets('release notes render headings, bullets and bold without their markers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NekoReleaseNotes(
            notes:
                'Plezy Neko 2.24.0-neko.2\n\n## New\n- **The toolbar follows you:** on every tab\n- Run `plezy-neko-setup.exe`\n',
          ),
        ),
      ),
    );

    final shown = tester.widgetList<Text>(find.byType(Text)).map((t) => t.textSpan?.toPlainText() ?? t.data).toList();
    expect(shown, contains('New'));
    expect(shown, contains('The toolbar follows you: on every tab'));
    expect(shown, contains('Run plezy-neko-setup.exe'));
    expect(shown.where((s) => s!.contains('**') || s.contains('##') || s.contains('`')), isEmpty);

    final bold = tester.widget<Text>(find.textContaining('The toolbar follows you')).textSpan! as TextSpan;
    expect(bold.children!.first.style?.fontWeight, FontWeight.w700);
    expect(tester.takeException(), isNull);
  });
}
