// Copyright 2017 Google Inc. Use of this source code is governed by an
// MIT-style license that can be found in the LICENSE file or at
// https://opensource.org/licenses/MIT.

// ngx_next: ported code, kept as upstream.
// ignore_for_file: deprecated_member_use_from_same_package

import '../../../meta/meta.dart';

import '../importer.dart';

/// Resolves a `package:` URL to the `file:` URL it refers to, or returns `null`
/// if the package is unknown.
///
/// ngx_next: this replaces the `PackageConfig` type from the `package_config`
/// package so that the compiler can plug in its own package resolution.
typedef PackageUriResolver = Uri? Function(Uri packageUrl);

/// An importer that loads stylesheets from `package:` imports.
///
/// {@category Importer}
@sealed
class PackageImporter extends Importer {
  /// The resolver that converts `package:` imports to `file:`.
  final PackageUriResolver _resolve;

  /// Creates an importer that loads stylesheets from `package:` URLs according
  /// to [_resolve].
  ///
  /// ngx_next: upstream takes a `PackageConfig` from the `package_config`
  /// package instead of a resolver function.
  PackageImporter(this._resolve);

  @override
  Uri? canonicalize(Uri url) {
    if (url.scheme == 'file') return FilesystemImporter.cwd.canonicalize(url);
    if (url.scheme != 'package') return null;

    var resolved = _resolve(url);
    if (resolved == null) throw "Unknown package.";

    if (resolved.scheme.isNotEmpty && resolved.scheme != 'file') {
      throw "Unsupported URL $resolved.";
    }

    return FilesystemImporter.cwd.canonicalize(resolved);
  }

  @override
  ImporterResult? load(Uri url) => FilesystemImporter.cwd.load(url);

  @override
  DateTime modificationTime(Uri url) =>
      FilesystemImporter.cwd.modificationTime(url);

  @override
  bool couldCanonicalize(Uri url, Uri canonicalUrl) =>
      (url.scheme == 'file' || url.scheme == 'package' || url.scheme == '') &&
      FilesystemImporter.cwd.couldCanonicalize(
        Uri(path: url.path),
        canonicalUrl,
      );

  @override
  String toString() => "package:...";
}
