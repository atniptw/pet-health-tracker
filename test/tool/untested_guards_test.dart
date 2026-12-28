import 'package:flutter_test/flutter_test.dart';

import '../../tool/untested_guards.dart';

/// [content] after each removal found in it when the [changed] lines changed, or
/// every line by default.
List<String> _without(String content, {Set<int>? changed}) {
  final lines = changed ?? {for (var i = 1; i <= content.split('\n').length; i++) i};
  return [for (final removal in removals('lib/a.dart', content, lines)) removal.apply(content)];
}

void main() {
  test('changedLines reads the added lines of each file, and none for a deletion', () {
    const diff = '''
diff --git a/lib/a.dart b/lib/a.dart
--- a/lib/a.dart
+++ b/lib/a.dart
@@ -3 +3,2 @@ class A {
-old
+one
+two
@@ -9,2 +10,0 @@
-gone
-gone
@@ -20,0 +20 @@
+three
diff --git a/lib/b.dart b/lib/b.dart
--- a/lib/b.dart
+++ b/lib/b.dart
@@ -1 +1 @@
-old
+new
''';
    expect(changedLines(diff), {
      'lib/a.dart': {3, 4, 20},
      'lib/b.dart': {1},
    });
  });

  test("runsFor puts the changed file's own test first, on its own", () {
    const others = ['test/app_test.dart', 'test/ui/b_test.dart'];
    expect(runsFor('lib/ui/a.dart', ['test/ui/a_test.dart', ...others]), [
      ['test/ui/a_test.dart'],
      others,
    ]);
    expect(runsFor('lib/ui/a.dart', others), [others]);
    expect(runsFor('lib/ui/a.dart', ['test/ui/a_test.dart']), [
      ['test/ui/a_test.dart'],
    ]);
  });

  group('removals', () {
    test('make an if always true and always false', () {
      expect(_without('void f(bool a) { if (a) return; }'), [
        'void f(bool a) { if (true) return; }',
        'void f(bool a) { if (false) return; }',
      ]);
    });

    test('make a collection if and a ?: always true and always false', () {
      expect(_without('final x = [if (a) 1];'), [
        'final x = [if (true) 1];',
        'final x = [if (false) 1];',
      ]);
      expect(_without('final x = a ? 1 : 2;'), [
        'final x = true ? 1 : 2;',
        'final x = false ? 1 : 2;',
      ]);
    });

    test('drop each side of && and ||, wherever they are', () {
      expect(_without('void f() { if (a && b) g(); }'), [
        'void f() { if ((b)) g(); }',
        'void f() { if ((a)) g(); }',
      ]);
      expect(_without('final x = a || b && c;'), [
        'final x = (b && c);',
        'final x = (a);',
        'final x = a || (c);',
        'final x = a || (b);',
      ]);
    });

    test('make a when always true, and leave the pattern of an if-case', () {
      expect(_without('void f() { if (x case final y? when y == z) g(); }'), [
        'void f() { if (x case final y? when true) g(); }',
      ]);
      expect(_without('void f() { if (x case final y?) g(); }'), isEmpty);
    });

    test('cover only conditions that touch a changed line', () {
      const content = 'void f() {\n  if (a) g();\n  if (b ||\n      c) g();\n}\n';
      expect(_without(content, changed: {2}), hasLength(2));
      expect(_without(content, changed: {4}), hasLength(2));
      expect(_without(content, changed: {1, 5}), isEmpty);
    });

    test('say where they are and what is gone', () {
      final found = removals('lib/a.dart', 'void f() {\n  if (a && b) g();\n}\n', {2});
      expect(
        [for (final removal in found) '${removal.path}:${removal.line} ${removal.what}'],
        ['lib/a.dart:2 `a` is removed from `a && b`', 'lib/a.dart:2 `b` is removed from `a && b`'],
      );
    });
  });
}
