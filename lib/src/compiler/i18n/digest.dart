// Ported from angular/packages/compiler/src/i18n/digest.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// `fingerprint` / `computeMsgId` live in `lib/src/localize/message_id.dart` (shared with the
// `$localize` runtime, like `@angular/localize` imports them from the compiler) and are re-exported
// here. See that file for the notes on 64-bit arithmetic on the VM vs the web. [sha1] is written
// with masked 32-bit operations too, so it is also platform independent.

import 'dart:convert' show utf8;
import 'dart:typed_data';

import '../../localize/message_id.dart' show computeMsgId;
import 'i18n_ast.dart' as i18n;
import 'js_compat.dart';

export '../../localize/message_id.dart' show computeMsgId, fingerprint;

/// Return the message id or compute it using the XLIFF1 digest.
String digest(i18n.Message message) =>
    message.id.isNotEmpty ? message.id : computeDigest(message);

/// Compute the message id using the XLIFF1 digest.
String computeDigest(i18n.Message message) =>
    sha1('${serializeNodes(message.nodes).join('')}[${message.meaning}]');

/// Return the message id or compute it using the XLIFF2/XMB/$localize digest.
String decimalDigest(i18n.Message message) =>
    message.id.isNotEmpty ? message.id : computeDecimalDigest(message);

/// Compute the message id using the XLIFF2/XMB/$localize digest.
String computeDecimalDigest(i18n.Message message) {
  final visitor = _SerializerIgnoreIcuExpVisitor();
  final parts = [for (final a in message.nodes) a.visit(visitor, null)! as String];
  return computeMsgId(parts.join(''), message.meaning);
}

/// Serialize the i18n ast to something xml-like in order to generate an UID.
///
/// The visitor is also used in the i18n parser tests
class _SerializerVisitor implements i18n.Visitor {
  @override
  String visitText(i18n.Text text, [Object? context]) => text.value;

  @override
  String visitContainer(i18n.Container container, [Object? context]) =>
      '[${container.children.map((child) => child.visit(this)).join(', ')}]';

  @override
  String visitIcu(i18n.Icu icu, [Object? context]) {
    final strCases = [
      for (final k in jsObjectKeys(icu.cases)) '$k {${icu.cases[k]!.visit(this)}}',
    ];
    return '{${icu.expression}, ${icu.type}, ${strCases.join(', ')}}';
  }

  @override
  String visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) => ph.isVoid
      ? '<ph tag name="${ph.startName}"/>'
      : '<ph tag name="${ph.startName}">'
          '${ph.children.map((child) => child.visit(this)).join(', ')}'
          '</ph name="${ph.closeName}">';

  @override
  String visitPlaceholder(i18n.Placeholder ph, [Object? context]) => ph.value.isNotEmpty
      ? '<ph name="${ph.name}">${ph.value}</ph>'
      : '<ph name="${ph.name}"/>';

  @override
  String visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) =>
      '<ph icu name="${ph.name}">${ph.value.visit(this)}</ph>';

  @override
  String visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) =>
      '<ph block name="${ph.startName}">'
      '${ph.children.map((child) => child.visit(this)).join(', ')}'
      '</ph name="${ph.closeName}">';
}

final _SerializerVisitor _serializerVisitor = _SerializerVisitor();

List<String> serializeNodes(List<i18n.Node> nodes) =>
    [for (final a in nodes) a.visit(_serializerVisitor, null)! as String];

/// Serialize the i18n ast to something xml-like in order to generate an UID.
///
/// Ignore the ICU expressions so that message IDs stays identical if only the expression changes.
class _SerializerIgnoreIcuExpVisitor extends _SerializerVisitor {
  @override
  String visitIcu(i18n.Icu icu, [Object? context]) {
    final strCases = [
      for (final k in jsObjectKeys(icu.cases)) '$k {${icu.cases[k]!.visit(this)}}',
    ];
    // Do not take the expression into account
    return '{${icu.type}, ${strCases.join(', ')}}';
  }
}

/// Compute the SHA1 of the given string
///
/// see https://csrc.nist.gov/publications/fips/fips180-4/fips-180-4.pdf
///
/// WARNING: this function has not been designed nor tested with security in mind.
///          DO NOT USE IT IN A SECURITY SENSITIVE CONTEXT.
String sha1(String str) {
  // Dart's UTF-8 encoder replaces lone surrogates with U+FFFD, like `TextEncoder`.
  final utf8Bytes = utf8.encode(str);
  final byteLength = utf8Bytes.length;
  // Message + 0x80 + zero padding + 64-bit big-endian bit length, rounded to 64-byte blocks.
  final paddedLength = ((byteLength + 8) >> 6 << 6) + 64;
  final padded = Uint8List(paddedLength)..setRange(0, byteLength, utf8Bytes);
  padded[byteLength] = 0x80;
  final bitLength = byteLength * 8;
  // TS stores the bit length as a 32-bit value in the last word (strings < 512 MiB).
  padded[paddedLength - 4] = (bitLength >> 24) & 0xff;
  padded[paddedLength - 3] = (bitLength >> 16) & 0xff;
  padded[paddedLength - 2] = (bitLength >> 8) & 0xff;
  padded[paddedLength - 1] = bitLength & 0xff;

  final w = Uint32List(80);
  var a = 0x67452301, b = 0xefcdab89, c = 0x98badcfe, d = 0x10325476, e = 0xc3d2e1f0;

  for (var offset = 0; offset < paddedLength; offset += 64) {
    final h0 = a, h1 = b, h2 = c, h3 = d, h4 = e;
    for (var j = 0; j < 16; j++) {
      final i = offset + j * 4;
      w[j] = (padded[i] << 24) | (padded[i + 1] << 16) | (padded[i + 2] << 8) | padded[i + 3];
    }
    for (var j = 16; j < 80; j++) {
      w[j] = _rol32(w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16], 1);
    }
    for (var j = 0; j < 80; j++) {
      int f, k;
      if (j < 20) {
        f = (b & c) | (~b & d & 0xffffffff);
        k = 0x5a827999;
      } else if (j < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (j < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      final temp = (_rol32(a, 5) + f + e + k + w[j]) & 0xffffffff;
      e = d;
      d = c;
      c = _rol32(b, 30);
      b = a;
      a = temp;
    }
    a = (a + h0) & 0xffffffff;
    b = (b + h1) & 0xffffffff;
    c = (c + h2) & 0xffffffff;
    d = (d + h3) & 0xffffffff;
    e = (e + h4) & 0xffffffff;
  }

  // Convert the output parts to a 160-bit hexadecimal string
  return _toHexU32(a) + _toHexU32(b) + _toHexU32(c) + _toHexU32(d) + _toHexU32(e);
}

String _toHexU32(int value) => value.toRadixString(16).padLeft(8, '0');

// Rotate a 32b number left `count` position
int _rol32(int a, int count) => ((a << count) & 0xffffffff) | (a >> (32 - count));
