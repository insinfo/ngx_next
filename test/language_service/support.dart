// Test support: a throw-away Dart package that depends on ngx_next, opened
// with the language service, and `¦` cursor markers in sources.
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart' show joinPath, relativePathWithin;
import 'package:ngx_next/src/language_service/api.dart';
import 'package:ngx_next/src/language_service/language_service.dart';

const String cursor = '¦';

/// A temporary package `fixture` with [files] (paths relative to the
/// package root). Text may contain one [cursor] marker per file, removed
/// before writing; its position is available through [pos].
class Fixture {
  Fixture(Map<String, String> files) : dir = Directory.systemTemp.createTempSync('ngx_ls_') {
    final root = Directory.current;
    final own = jsonDecode(File('${root.path}/.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
    final configDir = Uri.directory('${root.path}/.dart_tool/');
    final packages = <Map<String, Object?>>[];
    for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>()) {
      packages.add({...p, 'rootUri': configDir.resolve(p['rootUri']! as String).toString()});
    }
    packages.add({'name': 'fixture', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'});
    File('${dir.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': packages}));
    File('${dir.path}/pubspec.yaml').writeAsStringSync('name: fixture\nenvironment:\n  sdk: ^3.6.0\n');
    files.forEach(write);
    service = NgxLanguageServiceImpl(dir.path);
  }

  final Directory dir;
  late final NgxLanguageServiceImpl service;
  final Map<String, LsPosition> _cursors = {};
  final Map<String, String> texts = {};

  /// The absolute path of [rel], spelled as the service reports it.
  String path(String rel) => joinPath(dir.resolveSymbolicLinksSync(), rel);

  /// The path of the package file [path] relative to its root (`/` separators).
  String relative(String path) => relativePathWithin(path, dir.resolveSymbolicLinksSync())!;

  /// Writes [rel] (handling the cursor marker).
  void write(String rel, String text) {
    final i = text.indexOf(cursor);
    if (i >= 0) {
      text = text.replaceFirst(cursor, '');
      _cursors[rel] = positionOf(text, i);
    } else {
      _cursors.remove(rel);
    }
    texts[rel] = text;
    File('${dir.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  /// Updates [rel] as an editor buffer.
  void edit(String rel, String text) {
    final i = text.indexOf(cursor);
    if (i >= 0) {
      text = text.replaceFirst(cursor, '');
      _cursors[rel] = positionOf(text, i);
    }
    texts[rel] = text;
    service.updateFile(path(rel), text);
  }

  LsPosition pos(String rel) => _cursors[rel] ?? (throw StateError('no cursor in $rel'));

  /// Position of the [occurrence]-th match of [needle] in [rel] (+[delta]).
  LsPosition at(String rel, String needle, {int delta = 0, int occurrence = 0}) {
    final text = texts[rel]!;
    var i = -1;
    for (var k = 0; k <= occurrence; k++) {
      i = text.indexOf(needle, i + 1);
      if (i < 0) throw StateError('"$needle" not found in $rel');
    }
    return positionOf(text, i + delta);
  }

  /// The text of [rel] in [range].
  String textAt(String rel, LsRange range) {
    final text = texts[rel]!;
    return text.substring(offsetOf(text, range.start), offsetOf(text, range.end));
  }

  void dispose() => dir.deleteSync(recursive: true);
}

LsPosition positionOf(String text, int offset) {
  var line = 0;
  var lineStart = 0;
  for (var i = 0; i < offset; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
      lineStart = i + 1;
    }
  }
  return LsPosition(line, offset - lineStart);
}

int offsetOf(String text, LsPosition pos) {
  var line = 0;
  var i = 0;
  while (line < pos.line && i < text.length) {
    if (text.codeUnitAt(i) == 0x0A) line++;
    i++;
  }
  return i + pos.character;
}

/// Applies [edits] (all on [text]) and returns the new text.
String applyEdits(String text, List<LsTextEdit> edits) {
  final sorted = [...edits]..sort((a, b) => offsetOf(text, b.range.start).compareTo(offsetOf(text, a.range.start)));
  var out = text;
  for (final e in sorted) {
    out = out.replaceRange(offsetOf(text, e.range.start), offsetOf(text, e.range.end), e.newText);
  }
  return out;
}
