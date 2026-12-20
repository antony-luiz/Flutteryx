import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/ai/mentions.dart';

/// `@` in the AI chat: finding what is typed, the list, inserting, and the
/// context block sent to the AI (mentioned files, the selected widget).
void main() {
  final items = mentionItems(
    pages: {'HomePage': 'lib/pages/home_page.dart', 'LoginPage': 'lib/pages/login_page.dart'},
    components: {'ProductCard': 'lib/components/product_card.dart'},
    files: ['lib/main.dart', 'pubspec.yaml', 'lib/main.dart'],
  );

  test('the list: pages, components, files once each', () {
    expect(
      [for (final i in items) i.token],
      ['HomePage', 'LoginPage', 'ProductCard', 'lib/main.dart', 'pubspec.yaml'],
    );
  });

  test('what is being typed after @', () {
    expect(mentionAt('veja @Ho', 8), (start: 5, query: 'Ho'));
    expect(mentionAt('@', 1), (start: 0, query: ''));
    expect(mentionAt('email@site', 10), isNull);
    expect(mentionAt('veja @Home agora', 16), isNull);
    expect(mentionAt('@lib/ma', 7), (start: 0, query: 'lib/ma'));
  });

  test('filter: starting with first, then containing; file names too', () {
    expect([for (final i in filterMentions(items, 'home')) i.token], ['HomePage']);
    expect([for (final i in filterMentions(items, 'page')) i.token], ['HomePage', 'LoginPage']);
    expect([for (final i in filterMentions(items, 'main')) i.token], ['lib/main.dart']);
    expect(filterMentions(items, ''), hasLength(5));
  });

  test('the selected widget comes first, when it matches what is typed', () {
    const w = MentionItem('Scaffold', 'lib/pages/home_page.dart', MentionKind.widget);
    expect(withSelectedWidget(items, '', w).first, w);
    expect(withSelectedWidget(items, '', w), hasLength(items.length + 1));
    expect(withSelectedWidget(const [], 'scaf', w), [w]);
    expect(withSelectedWidget(items, 'home', w), items);
    expect(withSelectedWidget(items, '', null), items);
  });

  test('picking replaces the @query and puts the cursor after it', () {
    final r = insertMention('veja @Ho e diga', 5, 8, 'HomePage');
    expect(r.text, 'veja @HomePage  e diga');
    expect(r.cursor, 15);
  });

  test('context: mentioned files and the selected widget', () {
    const prompt = 'Mude a cor do botão em @HomePage, igual ao @ProductCard.';
    expect([for (final m in mentionsIn(prompt, items)) m.token], ['HomePage', 'ProductCard']);
    final out = withMentionContext(prompt, items);
    expect(out, startsWith(prompt));
    expect(out, contains('@HomePage → `lib/pages/home_page.dart`'));
    expect(out, contains('@ProductCard → `lib/components/product_card.dart`'));
    expect(withMentionContext('sem citar nada', items), 'sem citar nada');

    final big = 'Container(\n${'  // x\n' * 2000})';
    final w = withMentionContext(
      'deixe maior',
      items,
      widget: WidgetContext(
        type: 'Container',
        owner: 'HomePage',
        path: 'lib/pages/home_page.dart',
        startLine: 40,
        endLine: 2041,
        code: big,
      ),
    );
    expect(w, contains('Container (HomePage)'));
    expect(w, contains('`lib/pages/home_page.dart`'));
    expect(w, contains('40–2041'));
    expect(w, contains('```dart'));
    // Cut so a big widget doesn't flood the message.
    expect(w.length, lessThan(maxWidgetCode + 600));
  });
}
