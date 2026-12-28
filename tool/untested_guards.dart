// Lists the conditions a change adds or edits in lib/ that no test needs. In
// temporary copies of the project, it removes each one in turn and runs the
// given tests: a condition they still pass without has no test. Fails when it
// finds any.
//
//   dart tool/untested_guards.dart <test files>
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// How many copies run tests at the same time.
const _copies = 3;

/// A test run that takes longer counts as failing: the edit made it hang. The
/// tool's tests set a shorter one.
final _runLimit = Duration(
  seconds: int.parse(Platform.environment['UNTESTED_GUARDS_LIMIT'] ?? '120'),
);

/// One condition, or one side of an `&&` or `||`, taken out of a file.
class Removal {
  const Removal(this.path, this.line, this.what, this.offset, this.end, this.replacement);

  final String path;
  final int line;
  final String what;
  final int offset;
  final int end;
  final String replacement;

  String apply(String content) => content.replaceRange(offset, end, replacement);
}

/// The lines of the new version that `git diff -U0` output adds or edits, by
/// file.
Map<String, Set<int>> changedLines(String diff) {
  final lines = <String, Set<int>>{};
  var path = '';
  for (final line in const LineSplitter().convert(diff)) {
    if (line.startsWith('+++ b/')) path = line.substring('+++ b/'.length);
    final hunk = RegExp(r'^@@ -\S+ \+(\d+)(?:,(\d+))? @@').firstMatch(line);
    if (hunk == null) continue;
    final first = int.parse(hunk[1]!);
    final count = int.parse(hunk[2] ?? '1');
    lines.putIfAbsent(path, () => {}).addAll([for (var i = 0; i < count; i++) first + i]);
  }
  return lines;
}

/// Every removal for the conditions of [content] that touch [changed] lines.
/// An `&&` or `||` is tried without each of its sides. Any other `if` or `?:`
/// condition is tried as always true and as always false, and any other `when`
/// as always true. The pattern of an `if (x case ...)` isn't tried.
List<Removal> removals(String path, String content, Set<int> changed) {
  final result = parseString(content: content, path: path, throwIfDiagnostics: false);
  final visitor = _Conditions(path, content, result.lineInfo, changed);
  result.unit.accept(visitor);
  return visitor.found;
}

class _Conditions extends RecursiveAstVisitor<void> {
  _Conditions(this.path, this.content, this.lineInfo, this.changed);

  final String path;
  final String content;
  final LineInfo lineInfo;
  final Set<int> changed;
  final found = <Removal>[];

  int _line(int offset) => lineInfo.getLocation(offset).lineNumber;

  void _add(AstNode node, String what, String replacement) {
    final first = _line(node.offset);
    final last = _line(node.end);
    if (!changed.any((line) => line >= first && line <= last)) return;
    found.add(Removal(path, first, what, node.offset, node.end, replacement));
  }

  void _condition(Expression condition, List<bool> values) {
    // Its sides are tried one at a time instead.
    if (condition is BinaryExpression && _isLogical(condition)) return;
    for (final value in values) {
      _add(condition, '`${condition.toSource()}` is always $value', '$value');
    }
  }

  static bool _isLogical(BinaryExpression node) =>
      node.operator.type == TokenType.AMPERSAND_AMPERSAND ||
      node.operator.type == TokenType.BAR_BAR;

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (_isLogical(node)) {
      for (final (gone, kept) in [
        (node.leftOperand, node.rightOperand),
        (node.rightOperand, node.leftOperand),
      ]) {
        final what = '`${gone.toSource()}` is removed from `${node.toSource()}`';
        _add(node, what, '(${content.substring(kept.offset, kept.end)})');
      }
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    if (node.caseClause == null) _condition(node.expression, const [true, false]);
    super.visitIfStatement(node);
  }

  @override
  void visitIfElement(IfElement node) {
    if (node.caseClause == null) _condition(node.expression, const [true, false]);
    super.visitIfElement(node);
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    _condition(node.condition, const [true, false]);
    super.visitConditionalExpression(node);
  }

  @override
  void visitWhenClause(WhenClause node) {
    _condition(node.expression, const [true]);
    super.visitWhenClause(node);
  }
}

String _git(List<String> args) {
  final result = Process.runSync('git', args);
  if (result.exitCode != 0) {
    throw ProcessException('git', args, '${result.stderr}', result.exitCode);
  }
  return result.stdout as String;
}

/// A copy of the project's files, without `android/`, `ios/` and what git
/// ignores, apart from the package files `flutter test` needs.
Directory _copyProject() {
  final copy = Directory.systemTemp.createTempSync('untested_guards');
  final files = _git(['ls-files', '-co', '--exclude-standard', '--', '.', ':!android', ':!ios']);
  for (final path in [
    ...const LineSplitter().convert(files),
    '.dart_tool/package_config.json',
    '.dart_tool/package_graph.json',
  ]) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final target = File('${copy.path}/$path')..parent.createSync(recursive: true);
    file.copySync(target.path);
  }
  return copy;
}

/// Runs [tests] in [project]. A removal that no longer compiles fails them too:
/// the compiler already guards it.
Future<({bool passed, String output})> _runTests(Directory project, List<String> tests) async {
  // Straight to flutter, in the time zone of scripts/test.sh: stopping a script
  // in between would leave flutter running.
  final process = await Process.start(
    Platform.environment['FLUTTER'] ?? 'flutter',
    ['test', '--no-pub', '--fail-fast', '--reporter', 'failures-only', ...tests],
    workingDirectory: project.path,
    environment: {'TZ': 'America/Chicago'},
  );
  final output = StringBuffer();
  final read = Future.wait([
    process.stdout.transform(utf8.decoder).forEach(output.write),
    process.stderr.transform(utf8.decoder).forEach(output.write),
  ]);
  final code = await process.exitCode.timeout(
    _runLimit,
    onTimeout: () {
      process.kill();
      return process.exitCode;
    },
  );
  await read;
  return (passed: code == 0, output: '$output');
}

/// [tests] in the order to run them for a change to [path]: the file's own test,
/// which is the likeliest to fail, then the others together.
List<List<String>> runsFor(String path, List<String> tests) {
  final own = path.replaceFirst('lib/', 'test/').replaceFirst(RegExp(r'\.dart$'), '_test.dart');
  return [
    if (tests.contains(own)) [own],
    if (tests.any((test) => test != own)) [...tests.where((test) => test != own)],
  ];
}

Future<bool> _passes(Directory project, List<List<String>> runs) async {
  for (final tests in runs) {
    if (!(await _runTests(project, tests)).passed) return false;
  }
  return true;
}

/// Runs the tests on each of [all] in [project] until none is left, adding the
/// ones they pass without to [untested].
Future<void> _tryEach(
  Iterator<Removal> all,
  Directory project,
  List<String> tests,
  List<Removal> untested,
) async {
  while (all.moveNext()) {
    final removal = all.current;
    final file = File('${project.path}/${removal.path}');
    final content = file.readAsStringSync();
    file.writeAsStringSync(removal.apply(content));
    if (await _passes(project, runsFor(removal.path, tests))) untested.add(removal);
    file.writeAsStringSync(content);
  }
}

/// Every removal for what differs from HEAD in lib/, new files included.
List<Removal> _allRemovals() {
  final changed = changedLines(
    _git(['diff', 'HEAD', '-U0', '--no-ext-diff', '--dst-prefix=b/', '--', 'lib']),
  );
  final created = _git(['ls-files', '-o', '--exclude-standard', '--', 'lib']);
  for (final path in const LineSplitter().convert(created)) {
    final count = File(path).readAsLinesSync().length;
    changed[path] = {for (var line = 1; line <= count; line++) line};
  }
  return [
    for (final MapEntry(key: path, value: lines) in changed.entries)
      if (path.endsWith('.dart') && lines.isNotEmpty)
        ...removals(path, File(path).readAsStringSync(), lines),
  ];
}

Future<void> main(List<String> tests) async {
  if (tests.isEmpty) {
    stderr.writeln('usage: dart tool/untested_guards.dart <test files>');
    exitCode = 2;
    return;
  }
  final all = _allRemovals();
  final copies = [for (var i = 0; i < _copies; i++) _copyProject()];
  try {
    final (:passed, :output) = await _runTests(copies.first, tests);
    if (!passed) {
      stderr.writeln('$output\nThe tests fail before anything is removed.');
      exitCode = 2;
      return;
    }
    final untested = <Removal>[];
    final left = all.iterator;
    await Future.wait([for (final copy in copies) _tryEach(left, copy, tests, untested)]);
    for (final removal in untested) {
      stdout.writeln('${removal.path}:${removal.line}: no test fails when ${removal.what}');
    }
    stdout.writeln('${untested.length} of ${all.length} removals untested');
    if (untested.isNotEmpty) exitCode = 1;
  } finally {
    for (final copy in copies) {
      copy.deleteSync(recursive: true);
    }
  }
}
