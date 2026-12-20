// The persistent state of `ngx build` (`.dart_tool/ngx/build_cache.bin`):
// what the last build read (every library and resource, with its stat and
// content fingerprint), the import/export/part graph with the library shapes
// (for `Program.invalidateChanged` without loading the libraries), the
// output of every discovered source (its generated file, diagnostics and the
// resources it read), and the output of every global stylesheet (its
// generated CSS file, diagnostics and the files its compilation depends on). A build in a new process loads it, stats the files and
// recompiles only what changed since (see `Builder`).
//
// Binary format (all integers are unsigned LEB128 varints unless noted):
//   magic 'NGXB', u32 format version (little endian), key fingerprint,
//   string table: count, then (byte length, UTF-8 bytes) per string,
//   files:     count, then (path, record) per file,
//   libraries: count, then (uri, path + 1 or 0, shape?, deps, parts),
//   outputs:   count, then (source path, library, generated?, companion?,
//              diagnostics, translation diagnostics, resources),
//   styles:    count, then (source path, flags (failed, generated?,
//              map?), generated?, map?, diagnostics, inputs).
// Strings are string-table indices; a fingerprint is two little-endian
// 64-bit words. A cache with another magic, version or key, or that does not
// decode, is ignored (and replaced by the next build).
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../compiler/ngx/fingerprint.dart';
import '../compiler/ngx/metadata.dart' show NgxDiagnostic;
import '../compiler/ngx/program.dart';
import '../compiler/styles/stylesheet_compiler.dart' show StylesheetDiagnostic;

/// What a build knows of a file: its stat (modification time in
/// milliseconds, size) and content fingerprint when it was read, or that it
/// did not exist.
final class FileRecord {
  const FileRecord(this.mtime, this.size, this.fingerprint);

  /// The file did not exist (or was not a file).
  static const FileRecord missing = FileRecord(-1, -1, null);

  /// Nothing is known of the file: it is treated as changed.
  static const FileRecord unknown = FileRecord(-1, -2, null);

  final int mtime;
  final int size;
  final Fingerprint? fingerprint;

  bool get isMissing => size == -1;
  bool get isUnknown => size == -2;
}

/// A library of the dependency graph of the last build.
final class LibraryRecord {
  LibraryRecord(this.path, this.dependencies, this.parts, this.unitShape);

  /// Its file, or null when the URI resolves to no file.
  final String? path;

  /// Canonical URIs of its imports, exports and parts ([Program.directDependencies]).
  final List<Uri> dependencies;

  /// Canonical URIs of its parts.
  final List<Uri> parts;

  /// [Program.unitShapeOf] it, or null when the library did not exist.
  final Fingerprint? unitShape;
}

/// A diagnostic of a cached output, turned back into an [NgxDiagnostic]
/// when the output is reused.
final class DiagnosticRecord {
  DiagnosticRecord(this.library, this.offset, this.end, this.message, this.isError, this.code, this.filePath,
      this.fileTextFingerprint);

  DiagnosticRecord.of(NgxDiagnostic d)
      : this(d.library.uri, d.offset, d.end, d.message, d.isError, d.code, d.filePath,
            d.fileText == null ? null : Fingerprint.ofString(d.fileText!));

  final Uri library;
  final int offset;
  final int end;
  final String message;
  final bool isError;
  final String? code;

  /// For diagnostics in external resources: the resource and the
  /// fingerprint of its text (re-read when the diagnostic is restored).
  final String? filePath;
  final Fingerprint? fileTextFingerprint;
}

/// The output of one discovered source in the last build.
final class LibraryOutput {
  LibraryOutput(this.library, this.generatedPath, this.generated, this.diagnostics, this.translationDiagnostics,
      this.resources)
      : diagnosticRecords = null;

  LibraryOutput.cached(this.library, this.generatedPath, this.generated, List<DiagnosticRecord> this.diagnosticRecords,
      this.translationDiagnostics, this.resources);

  /// Canonical URI of the library.
  final Uri library;

  /// Its generated library, or null when it has nothing annotated.
  final String? generatedPath;

  /// The generated file as the build left it (null when it has none).
  FileRecord? generated;

  /// The generated `.template.dart` library of an AngularDart-dialect
  /// library ([NgxCompiler.templatePathFor]), as the build left it (null
  /// when it has none).
  FileRecord? companion;

  /// Its diagnostics; null for a cached output until they are restored
  /// from [diagnosticRecords].
  List<NgxDiagnostic>? diagnostics;

  /// The diagnostics of a cached output.
  final List<DiagnosticRecord>? diagnosticRecords;

  final List<String> translationDiagnostics;

  /// Templates, stylesheets and other resources read while compiling it.
  final Set<String> resources;

  /// The files its stylesheets need in the media directory
  /// (`StylesheetResult.media`).
  Map<String, String> media = const {};

  /// The diagnostic libraries and resources the output refers to.
  Iterable<Uri> get diagnosticLibraries sync* {
    final records = diagnosticRecords;
    if (records != null) {
      for (final r in records) {
        yield r.library;
      }
    } else {
      for (final d in diagnostics!) {
        yield d.library.uri;
      }
    }
  }
}

/// A diagnostic of a cached global stylesheet output.
final class StyleDiagnosticRecord {
  StyleDiagnosticRecord(this.message, this.isError, this.path, this.offset, this.end, this.textFingerprint);

  final String message;
  final bool isError;

  /// The file it is located in (with the fingerprint of its text, re-read
  /// when the diagnostic is restored), or null.
  final String? path;
  final int offset;
  final int end;
  final Fingerprint? textFingerprint;
}

/// The output of one global stylesheet (`web/*.scss`, `web/*.less`, see
/// `global_styles.dart`) in the last build.
final class StyleOutput {
  StyleOutput(this.failed, this.generated, this.diagnostics, this.inputs, [this.map]);

  /// Whether the compilation failed (no CSS file was written).
  final bool failed;

  /// The CSS file as the build left it; null when none was written.
  FileRecord? generated;

  /// The source map file (`<css>.map`) as the build left it; null when none
  /// was written.
  FileRecord? map;

  final List<StyleDiagnosticRecord> diagnostics;

  /// The files the compilation depends on (`StylesheetResult.inputs`).
  final Set<String> inputs;

  /// The files it needs in the media directory (`StylesheetResult.media`).
  Map<String, String> media = const {};

  /// The diagnostics, once compiled or restored from [diagnostics] (not
  /// persisted).
  List<StylesheetDiagnostic>? restored;
}

/// The content of a build cache file.
final class BuildCacheData {
  BuildCacheData(this.key, this.files, this.libraries, this.outputs, this.styles);

  /// The build cache file of the package at [root].
  static File cacheFile(Directory root) => File('${root.path}/.dart_tool/ngx/build_cache.bin');

  /// Bumped on any change of the format or of what it records.
  static const int formatVersion = 7;

  static const List<int> _magic = [0x4E, 0x47, 0x58, 0x42]; // NGXB

  /// The fingerprint of the compiler and of everything global the outputs
  /// depend on (see `Builder`).
  final Fingerprint key;
  final Map<String, FileRecord> files;
  final Map<Uri, LibraryRecord> libraries;

  /// By discovered source path.
  final Map<String, LibraryOutput> outputs;

  /// By global stylesheet path.
  final Map<String, StyleOutput> styles;

  Uint8List encode() {
    final body = _Writer();
    final strings = <String, int>{};
    int str(String s) => strings.putIfAbsent(s, () => strings.length);
    int uri(Uri u) => str(u.toString());
    void media(Map<String, String> files) {
      body.uint(files.length);
      files.forEach((name, path) => body
        ..uint(str(name))
        ..uint(str(path)));
    }

    body.uint(files.length);
    files.forEach((path, r) {
      body
        ..uint(str(path))
        .._file(r);
    });
    body.uint(libraries.length);
    libraries.forEach((u, l) {
      body
        ..uint(uri(u))
        ..uint(l.path == null ? 0 : str(l.path!) + 1)
        .._optionalFingerprint(l.unitShape)
        ..uint(l.dependencies.length);
      for (final d in l.dependencies) {
        body.uint(uri(d));
      }
      body.uint(l.parts.length);
      for (final p in l.parts) {
        body.uint(uri(p));
      }
    });
    body.uint(outputs.length);
    outputs.forEach((path, o) {
      body
        ..uint(str(path))
        ..uint(uri(o.library));
      if (o.generatedPath case final g?) {
        body
          ..uint(str(g) + 1)
          .._file(o.generated ?? FileRecord.unknown);
        if (o.companion case final c?) {
          body
            ..uint(1)
            .._file(c);
        } else {
          body.uint(0);
        }
      } else {
        body.uint(0);
      }
      final records = o.diagnosticRecords ?? [for (final d in o.diagnostics!) DiagnosticRecord.of(d)];
      body.uint(records.length);
      for (final d in records) {
        body
          ..uint(uri(d.library))
          ..uint(d.offset)
          ..uint(d.end)
          ..uint(str(d.message))
          ..uint((d.isError ? 1 : 0) | (d.code != null ? 2 : 0) | (d.filePath != null ? 4 : 0));
        if (d.code != null) body.uint(str(d.code!));
        if (d.filePath != null) {
          body
            ..uint(str(d.filePath!))
            .._optionalFingerprint(d.fileTextFingerprint);
        }
      }
      body.uint(o.translationDiagnostics.length);
      for (final t in o.translationDiagnostics) {
        body.uint(str(t));
      }
      body.uint(o.resources.length);
      for (final r in o.resources) {
        body.uint(str(r));
      }
      media(o.media);
    });
    body.uint(styles.length);
    styles.forEach((path, o) {
      body
        ..uint(str(path))
        ..uint((o.failed ? 1 : 0) | (o.generated != null ? 2 : 0) | (o.map != null ? 4 : 0));
      if (o.generated case final g?) body._file(g);
      if (o.map case final m?) body._file(m);
      body.uint(o.diagnostics.length);
      for (final d in o.diagnostics) {
        body
          ..uint(str(d.message))
          ..uint((d.isError ? 1 : 0) | (d.path != null ? 2 : 0))
          ..uint(d.offset)
          ..uint(d.end);
        if (d.path != null) {
          body
            ..uint(str(d.path!))
            .._optionalFingerprint(d.textFingerprint);
        }
      }
      body.uint(o.inputs.length);
      for (final i in o.inputs) {
        body.uint(str(i));
      }
      media(o.media);
    });

    final out = _Writer()..bytes(_magic);
    out
      ..u32(formatVersion)
      ..fingerprint(key)
      ..uint(strings.length);
    strings.keys.forEach(out.string);
    out.bytes(body.takeBytes());
    return out.takeBytes();
  }

  /// Decodes [bytes], or returns null when they are not a cache of this
  /// format and [key].
  static BuildCacheData? decode(Uint8List bytes, Fingerprint key) {
    try {
      final r = _Reader(bytes);
      for (final m in _magic) {
        if (r.byte() != m) return null;
      }
      if (r.u32() != formatVersion) return null;
      if (r.fingerprint() != key) return null;
      final strings = List<String>.generate(r.uint(), (_) => r.utf8String(r.uint()), growable: false);
      final uris = List<Uri?>.filled(strings.length, null);
      Uri uri() {
        final i = r.uint();
        return uris[i] ??= Uri.parse(strings[i]);
      }

      Map<String, String> media() => {for (var k = r.uint(); k > 0; k--) strings[r.uint()]: strings[r.uint()]};

      final files = <String, FileRecord>{};
      for (var n = r.uint(); n > 0; n--) {
        files[strings[r.uint()]] = r.file();
      }
      final libraries = <Uri, LibraryRecord>{};
      for (var n = r.uint(); n > 0; n--) {
        final u = uri();
        final path = r.uint();
        final shape = r.optionalFingerprint();
        final deps = List<Uri>.generate(r.uint(), (_) => uri(), growable: false);
        final parts = List<Uri>.generate(r.uint(), (_) => uri(), growable: false);
        libraries[u] = LibraryRecord(path == 0 ? null : strings[path - 1], deps, parts, shape);
      }
      final outputs = <String, LibraryOutput>{};
      for (var n = r.uint(); n > 0; n--) {
        final path = strings[r.uint()];
        final library = uri();
        final g = r.uint();
        final generatedPath = g == 0 ? null : strings[g - 1];
        final generated = g == 0 ? null : r.file();
        final companion = g != 0 && r.uint() != 0 ? r.file() : null;
        final diagnostics = <DiagnosticRecord>[];
        for (var k = r.uint(); k > 0; k--) {
          final lib = uri();
          final offset = r.uint();
          final end = r.uint();
          final message = strings[r.uint()];
          final flags = r.uint();
          final code = flags & 2 != 0 ? strings[r.uint()] : null;
          String? filePath;
          Fingerprint? textFingerprint;
          if (flags & 4 != 0) {
            filePath = strings[r.uint()];
            textFingerprint = r.optionalFingerprint();
          }
          diagnostics
              .add(DiagnosticRecord(lib, offset, end, message, flags & 1 != 0, code, filePath, textFingerprint));
        }
        final translations = List<String>.generate(r.uint(), (_) => strings[r.uint()], growable: false);
        final resources = {for (var k = r.uint(); k > 0; k--) strings[r.uint()]};
        outputs[path] = LibraryOutput.cached(library, generatedPath, generated, diagnostics, translations, resources)
          ..companion = companion
          ..media = media();
      }
      final styles = <String, StyleOutput>{};
      for (var n = r.uint(); n > 0; n--) {
        final path = strings[r.uint()];
        final flags = r.uint();
        final generated = flags & 2 != 0 ? r.file() : null;
        final map = flags & 4 != 0 ? r.file() : null;
        final diagnostics = <StyleDiagnosticRecord>[];
        for (var k = r.uint(); k > 0; k--) {
          final message = strings[r.uint()];
          final dFlags = r.uint();
          final offset = r.uint();
          final end = r.uint();
          String? file;
          Fingerprint? textFingerprint;
          if (dFlags & 2 != 0) {
            file = strings[r.uint()];
            textFingerprint = r.optionalFingerprint();
          }
          diagnostics.add(StyleDiagnosticRecord(message, dFlags & 1 != 0, file, offset, end, textFingerprint));
        }
        final inputs = {for (var k = r.uint(); k > 0; k--) strings[r.uint()]};
        styles[path] = StyleOutput(flags & 1 != 0, generated, diagnostics, inputs, map)..media = media();
      }
      if (!r.atEnd) return null;
      return BuildCacheData(key, files, libraries, outputs, styles);
    } on Object {
      // Truncated or corrupt (RangeError, FormatException, ...).
      return null;
    }
  }
}

/// The identity of the running compiler, for the build cache key: computed
/// once per isolate, as early as possible (the code that runs is the code
/// loaded at startup, whatever happens to its files afterwards).
///
/// From source (JIT: `dart run bin/ngx.dart`, tests, `dart run ngx_next:ngx`),
/// the stat of every Dart file of ngx_next's `lib/` (whatever the builder
/// imports, directly or not); compiled (`dart compile exe`, AOT), the stat of
/// the executable and of the script (an AOT or JIT snapshot).
final String compilerIdentity = _computeCompilerIdentity();

String _computeCompilerIdentity() {
  final b = StringBuffer('dart ${Platform.version}\n');
  void stat(String path) {
    final s = FileStat.statSync(path);
    b.writeln('$path ${s.type} ${s.modified.millisecondsSinceEpoch} ${s.size}');
  }

  Uri? self;
  try {
    self = Isolate.resolvePackageUriSync(Uri.parse('package:ngx_next/src/cli/build_cache.dart'));
  } on UnsupportedError {
    // AOT: no package resolution.
  }
  if (self != null && self.scheme == 'file' && File.fromUri(self).existsSync()) {
    final lib = Directory.fromUri(self.resolve('../../'));
    final files = [
      for (final e in lib.listSync(recursive: true, followLinks: false))
        if (e is File && e.path.endsWith('.dart')) e.path,
    ]..sort();
    files.forEach(stat);
  } else {
    stat(Platform.resolvedExecutable);
    final script = Platform.script;
    if (script.scheme == 'file' && script.toFilePath() != Platform.resolvedExecutable) stat(script.toFilePath());
  }
  return b.toString();
}

final class _Writer {
  Uint8List _buf = Uint8List(1 << 16);
  int _len = 0;

  void _ensure(int n) {
    if (_len + n <= _buf.length) return;
    var size = _buf.length * 2;
    while (size < _len + n) {
      size *= 2;
    }
    _buf = Uint8List(size)..setRange(0, _len, _buf);
  }

  void uint(int v) {
    assert(v >= 0);
    _ensure(10);
    while (v >= 0x80) {
      _buf[_len++] = (v & 0x7F) | 0x80;
      v >>>= 7;
    }
    _buf[_len++] = v;
  }

  /// A signed value (modification times are negative for unknown files).
  void sint(int v) => uint(v >= 0 ? v << 1 : ((-v) << 1) - 1);

  void u32(int v) {
    _ensure(4);
    for (var i = 0; i < 4; i++) {
      _buf[_len++] = (v >> (8 * i)) & 0xFF;
    }
  }

  void u64(int v) {
    _ensure(8);
    for (var i = 0; i < 8; i++) {
      _buf[_len++] = (v >>> (8 * i)) & 0xFF;
    }
  }

  void bytes(List<int> b) {
    _ensure(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  /// [s] as its UTF-8 byte length and bytes (ASCII copied directly).
  void string(String s) {
    final n = s.length;
    _ensure(n + 5);
    final start = _len;
    uint(n);
    final buf = _buf;
    var p = _len;
    for (var i = 0; i < n; i++) {
      final c = s.codeUnitAt(i);
      if (c >= 0x80) {
        _len = start;
        final b = utf8.encode(s);
        uint(b.length);
        bytes(b);
        return;
      }
      buf[p++] = c;
    }
    _len = p;
  }

  void fingerprint(Fingerprint f) {
    u64(f.a);
    u64(f.b);
  }

  void _optionalFingerprint(Fingerprint? f) {
    if (f == null) {
      uint(0);
    } else {
      uint(1);
      fingerprint(f);
    }
  }

  void _file(FileRecord r) {
    sint(r.size);
    if (r.size < 0) return;
    sint(r.mtime);
    fingerprint(r.fingerprint!);
  }

  Uint8List takeBytes() => Uint8List.sublistView(_buf, 0, _len);
}

final class _Reader {
  _Reader(this._buf);

  final Uint8List _buf;
  int _pos = 0;

  bool get atEnd => _pos == _buf.length;

  int byte() => _buf[_pos++];

  int uint() {
    var v = 0;
    var shift = 0;
    while (true) {
      final b = _buf[_pos++];
      v |= (b & 0x7F) << shift;
      if (b < 0x80) return v;
      shift += 7;
      if (shift > 63) throw const FormatException('varint too long');
    }
  }

  int sint() {
    final v = uint();
    return v & 1 == 0 ? v >>> 1 : -((v + 1) >>> 1);
  }

  int u32() {
    var v = 0;
    for (var i = 0; i < 4; i++) {
      v |= _buf[_pos++] << (8 * i);
    }
    return v;
  }

  int u64() {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      v |= _buf[_pos++] << (8 * i);
    }
    return v;
  }

  Fingerprint fingerprint() {
    final a = u64();
    return Fingerprint(a, u64());
  }

  Fingerprint? optionalFingerprint() => uint() == 0 ? null : fingerprint();

  FileRecord file() {
    final size = sint();
    if (size == -1) return FileRecord.missing;
    if (size < 0) return FileRecord.unknown;
    final mtime = sint();
    return FileRecord(mtime, size, fingerprint());
  }

  String utf8String(int length) {
    if (_pos + length > _buf.length) throw RangeError('string past the end');
    final s = utf8.decode(Uint8List.sublistView(_buf, _pos, _pos + length));
    _pos += length;
    return s;
  }
}
