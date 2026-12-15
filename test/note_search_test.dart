import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/note_search.dart';

void main() {
  test('terms are lowercased and split on whitespace', () {
    expect(NoteSearch.terms('  Dart   ASYNC '), ['dart', 'async']);
    expect(NoteSearch.terms('   '), isEmpty);
  });

  test('snippet is centred on the first match', () {
    final text = '${'x ' * 100}# Async await in Dart${' y' * 100}';
    final s = NoteSearch.snippetFor(text, ['async'], radius: 10)!;
    expect(s, startsWith('…'));
    expect(s, endsWith('…'));
    expect(s.toLowerCase(), contains('async await'));
    expect(s, isNot(contains('#')));
  });

  test('snippet is null without a match', () {
    expect(NoteSearch.snippetFor('hello', ['zzz']), isNull);
  });
}
