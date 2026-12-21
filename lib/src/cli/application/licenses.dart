// `3rdpartylicenses.txt`: port of the Angular CLI's `extractLicenses`
// (angular-cli/packages/angular/build/src/tools/esbuild/license-extractor.ts,
// @angular/build 22.3.0) for Dart packages.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The CLI lists the npm packages of the files esbuild put in the output, with
// the `license` of their package.json and the text of their license file. The
// files of a Dart application are those dart2js read (its `.deps` file): its
// packages other than the application itself, and the Dart SDK. A pubspec has
// no license field: the license is the SPDX identifier of the license file's
// text when it is one of the common ones (the one that starts first in the
// file, for files with several), else `SEE LICENSE IN <file>`, the npm way of
// pointing at a license file.
import 'dart:convert';
import 'dart:io';

import '../../third_party/path/path.dart' as p;
import '../serve/web_compiler.dart' show PackageConfig;

/// A regular expression for commonly named license files found within packages.
final RegExp _licenseFile = RegExp(r'^(?:mit-)?licen[cs]e(?:$|[-._])', caseSensitive: false);

/// Header text that will be added to the top of the output license extraction file.
const String _header = '';

/// The package entry separator to use within the output license extraction file.
final String _separator = '${'-' * 80}\n';

/// The name of the entry of the Dart SDK.
const String dartSdkPackageName = 'Dart SDK';

/// The contents of `3rdpartylicenses.txt` for the files [inputs] (absolute
/// paths) of an application at [root] compiled with the SDK at [sdkRoot].
String extractLicenses(List<String> inputs, {required String root, required String sdkRoot, required PackageConfig packages}) {
  final out = StringBuffer('$_header\n$_separator');
  final names = <String>{};
  var usesSdk = false;
  final rootPackage = packages.packageUriFor(p.join(root, 'lib', '_'))?.pathSegments.first;
  for (final input in inputs) {
    if (p.isWithin(sdkRoot, input)) {
      usesSdk = true;
      continue;
    }
    if (p.isWithin(root, input)) continue;
    final package = packages.packageUriFor(input)?.pathSegments.first;
    if (package != null && package != rootPackage) names.add(package);
  }
  for (final name in names.toList()..sort()) {
    final lib = packages.packages[name]!;
    _entry(out, name, p.dirname(lib));
  }
  if (usesSdk) _entry(out, dartSdkPackageName, sdkRoot);
  return out.toString();
}

void _entry(StringBuffer out, String name, String directory) {
  var licenseText = '';
  String? licenseName;
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(directory).listSync()..sort((a, b) => a.path.compareTo(b.path));
  } on FileSystemException {
    return;
  }
  for (final entry in entries) {
    final type = FileSystemEntity.typeSync(entry.path);
    if (type != FileSystemEntityType.file || !_licenseFile.hasMatch(p.basename(entry.path))) continue;
    try {
      licenseText = File(entry.path).readAsStringSync();
      licenseName = p.basename(entry.path);
      break;
    } on FileSystemException {
      continue;
    }
  }
  final license = licenseName == null ? null : detectLicense(licenseText) ?? 'SEE LICENSE IN $licenseName';
  out
    ..write('Package: $name\n')
    // JSON.stringify(undefined) is `undefined` in the CLI.
    ..write('License: ${license == null ? 'undefined' : const JsonEncoder.withIndent('  ').convert(license)}\n')
    ..write('\n$licenseText\n')
    ..write(_separator);
}

/// The texts that identify the common licenses, by SPDX identifier: all the
/// phrases of a license must be in the text.
const Map<String, List<String>> _fingerprints = {
  'Apache-2.0': ['apache license', 'version 2.0'],
  'MPL-2.0': ['mozilla public license', '2.0'],
  'BSD-3-Clause': [
    'redistribution and use in source and binary forms',
    'neither the name',
  ],
  'BSD-2-Clause': ['redistribution and use in source and binary forms'],
  'ISC': ['permission to use, copy, modify, and/or distribute this software for any purpose with or without fee'],
  'MIT': ['permission is hereby granted, free of charge, to any person obtaining a copy'],
  'Zlib': ["this software is provided 'as-is'", 'permission is granted to anyone to use this software for any purpose'],
  'Unlicense': ['this is free and unencumbered software released into the public domain'],
};

/// The SPDX identifier of the license [text], or null when it is not one of
/// the common ones. In a file with several licenses, the one that starts
/// first.
String? detectLicense(String text) {
  final normalized = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  String? best;
  var bestAt = -1;
  for (final MapEntry(key: id, value: phrases) in _fingerprints.entries) {
    var at = -1;
    var all = true;
    for (final phrase in phrases) {
      final i = normalized.indexOf(phrase);
      if (i < 0) {
        all = false;
        break;
      }
      if (at < 0 || i < at) at = i;
    }
    if (!all) continue;
    // A BSD license with "neither the name" is the 3-clause one, whichever
    // comes first.
    if (id == 'BSD-2-Clause' && best == 'BSD-3-Clause') continue;
    if (best == null || at < bestAt) {
      best = id;
      bestAt = at;
    }
  }
  return best;
}
