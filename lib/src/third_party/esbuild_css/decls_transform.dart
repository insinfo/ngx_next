// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_transform.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

Token turnPercentIntoNumberIfShorter(Token t) {
  if (t.kind == T.percentage) {
    final shifted = shiftDot(t.percentageValue, -2);
    if (shifted != null && shifted.length < t.text.length) {
      return t.copyWith(kind: T.number, text: shifted);
    }
  }
  return t;
}

Token _lengthOrPercentToZero(Token t) =>
    t.turnLengthOrPercentageIntoNumberIfZero() ?? t;

Token _lengthToZero(Token t) => t.turnLengthIntoNumberIfZero() ?? t;

extension TransformParser on Parser {
  // https://www.w3.org/TR/css-transforms-1/#two-d-transform-functions
  // https://drafts.csswg.org/css-transforms-2/#transform-functions
  //
  // esbuild rewrites `*token.Children` in place; here each function token is
  // replaced by a copy with new children (no other token shares them).
  List<Token> mangleTransforms(List<Token> tokens) {
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.kind != T.function) continue;
      final args = List<Token>.of(token.children!);
      if (!tokensAreCommaSeparated(args)) continue;
      final n = args.length;
      var text = token.text;
      var children = args;

      switch (token.text.toLowerCase()) {
        // 2D transforms

        case 'matrix':
          // A 2D transformation matrix of the six values a, b, c, d, e, f.
          if (n == 11) {
            // | a c 0 e |
            // | b d 0 f |
            // | 0 0 1 0 |
            // | 0 0 0 1 |
            final a = args[0], b = args[2], c = args[4];
            final d = args[6], e = args[8], f = args[10];
            if (b.isZero && c.isZero && e.isZero && f.isZero) {
              if (a.equalIgnoringWhitespace(d)) {
                // "matrix(a, 0, 0, a, 0, 0)" => "scale(a)"
                text = 'scale';
                children = args.sublist(0, 1);
              } else if (d.isOne) {
                // "matrix(a, 0, 0, 1, 0, 0)" => "scaleX(a)"
                text = 'scaleX';
                children = args.sublist(0, 1);
              } else if (a.isOne) {
                // "matrix(1, 0, 0, d, 0, 0)" => "scaleY(d)"
                text = 'scaleY';
                children = args.sublist(6, 7);
              } else {
                // "matrix(a, 0, 0, d, 0, 0)" => "scale(a, d)"
                text = 'scale';
                children = [...args.sublist(0, 2), d];
              }
              // Note: a "matrix" cannot be converted into a "translate"
              // because "translate" requires units and "matrix" has none.
            }
          }

        case 'translate':
          // A 2D translation by [tx, ty]; ty defaults to zero.
          if (n == 1) {
            args[0] = _lengthOrPercentToZero(args[0]);
          } else if (n == 3) {
            args[0] = _lengthOrPercentToZero(args[0]);
            args[2] = _lengthOrPercentToZero(args[2]);
            final tx = args[0], ty = args[2];
            if (ty.isZero) {
              // "translate(tx, 0)" => "translate(tx)"
              children = args.sublist(0, 1);
            } else if (tx.isZero) {
              // "translate(0, ty)" => "translateY(ty)"
              text = 'translateY';
              children = args.sublist(2);
            }
          }

        case 'translatex':
          if (n == 1) {
            // "translateX(tx)" => "translate(tx)"
            text = 'translate';
            args[0] = _lengthOrPercentToZero(args[0]);
          }

        case 'translatey':
          if (n == 1) args[0] = _lengthOrPercentToZero(args[0]);

        case 'scale':
          // A 2D scale by [sx, sy]; sy defaults to sx.
          if (n == 1) {
            args[0] = turnPercentIntoNumberIfShorter(args[0]);
          } else if (n == 3) {
            args[0] = turnPercentIntoNumberIfShorter(args[0]);
            args[2] = turnPercentIntoNumberIfShorter(args[2]);
            final sx = args[0], sy = args[2];
            if (sx.equalIgnoringWhitespace(sy)) {
              // "scale(s, s)" => "scale(s)"
              children = args.sublist(0, 1);
            } else if (sy.isOne) {
              // "scale(s, 1)" => "scaleX(s)"
              text = 'scaleX';
              children = args.sublist(0, 1);
            } else if (sx.isOne) {
              // "scale(1, s)" => "scaleY(s)"
              text = 'scaleY';
              children = args.sublist(2);
            }
          }

        case 'scalex':
          if (n == 1) args[0] = turnPercentIntoNumberIfShorter(args[0]);

        case 'scaley':
          if (n == 1) args[0] = turnPercentIntoNumberIfShorter(args[0]);

        case 'rotate':
          if (n == 1) args[0] = _lengthToZero(args[0]);

        // Note: This is considered a 2D transform even though it's specified
        // in terms of a 3D transform because it doesn't trigger Safari's 3D
        // transform bugs.
        case 'rotatez':
          if (n == 1) {
            // "rotateZ(angle)" => "rotate(angle)"
            text = 'rotate';
            args[0] = _lengthToZero(args[0]);
          }

        case 'skew':
          // A 2D skew by [ax, ay]; ay defaults to zero.
          if (n == 1) {
            args[0] = _lengthToZero(args[0]);
          } else if (n == 3) {
            args[0] = _lengthToZero(args[0]);
            args[2] = _lengthToZero(args[2]);
            if (args[2].isZero) {
              // "skew(ax, 0)" => "skew(ax)"
              children = args.sublist(0, 1);
            }
          }

        case 'skewx':
          if (n == 1) {
            // "skewX(ax)" => "skew(ax)"
            text = 'skew';
            args[0] = _lengthToZero(args[0]);
          }

        case 'skewy':
          if (n == 1) args[0] = _lengthToZero(args[0]);

        // 3D transforms
        //
        // Note: Safari renders 3D transforms differently than other
        // transforms, so a 3D transform is never minified into a 2D one.

        case 'matrix3d':
          // A 4x4 homogeneous matrix of 16 values in column-major order.
          if (n == 31) {
            // | m0 m4 m8  m12 |
            // | m1 m5 m9  m13 |
            // | m2 m6 m10 m14 |
            // | m3 m7 m11 m15 |
            var mask = 0;
            for (var j = 0; j < 16; j++) {
              final arg = args[j * 2];
              if (arg.isZero) {
                mask |= 1 << j;
              } else if (arg.isOne) {
                mask |= (1 << 16) << j;
              }
            }
            const onlyScale =
                0x80007BDE; // 0b1000_0000_0000_0000_0111_1011_1101_1110
            if ((mask & onlyScale) == onlyScale) {
              // | m0 0  0   0 |
              // | 0  m5 0   0 |
              // | 0  0  m10 0 |
              // | 0  0  0   1 |
              final sx = args[0], sy = args[10];
              if (sx.isOne && sy.isOne) {
                text = 'scaleZ';
                children = args.sublist(20, 21);
              } else {
                text = 'scale3d';
                children = [
                  ...args.sublist(0, 2),
                  ...args.sublist(10, 12),
                  args[20],
                ];
              }
            }
            // Note: a "matrix3d" cannot be converted into a "translate3d"
            // because "translate3d" requires units and "matrix3d" has none.
          }

        case 'translate3d':
          // A 3D translation by [tx, ty, tz].
          if (n == 5) {
            args[0] = _lengthOrPercentToZero(args[0]);
            args[2] = _lengthOrPercentToZero(args[2]);
            args[4] = _lengthToZero(args[4]);
            if (args[0].isZero && args[2].isZero) {
              // "translate3d(0, 0, tz)" => "translateZ(tz)"
              text = 'translateZ';
              children = args.sublist(4);
            }
          }

        case 'translatez':
          if (n == 1) args[0] = _lengthToZero(args[0]);

        case 'scale3d':
          // A 3D scale by [sx, sy, sz].
          if (n == 5) {
            args[0] = turnPercentIntoNumberIfShorter(args[0]);
            args[2] = turnPercentIntoNumberIfShorter(args[2]);
            args[4] = turnPercentIntoNumberIfShorter(args[4]);
            if (args[0].isOne && args[2].isOne) {
              // "scale3d(1, 1, sz)" => "scaleZ(sz)"
              text = 'scaleZ';
              children = args.sublist(4);
            }
          }

        case 'scalez':
          if (n == 1) args[0] = turnPercentIntoNumberIfShorter(args[0]);

        case 'rotate3d':
          // A 3D rotation by the last parameter about the [x, y, z] vector.
          if (n == 7) {
            args[6] = _lengthToZero(args[6]);
            final x = args[0], y = args[2], z = args[4];
            if (x.isOne && y.isZero && z.isZero) {
              // "rotate3d(1, 0, 0, angle)" => "rotateX(angle)"
              text = 'rotateX';
              children = args.sublist(6);
            } else if (x.isZero && y.isOne && z.isZero) {
              // "rotate3d(0, 1, 0, angle)" => "rotateY(angle)"
              text = 'rotateY';
              children = args.sublist(6);
            }
          }

        case 'rotatex':
          if (n == 1) args[0] = _lengthToZero(args[0]);

        case 'rotatey':
          if (n == 1) args[0] = _lengthToZero(args[0]);

        case 'perspective':
          // A perspective projection matrix.
          if (n == 1) args[0] = _lengthToZero(args[0]);
      }

      // Trim whitespace at the ends.
      if (children.isNotEmpty) {
        children[0] = children[0]
            .withWhitespace(children[0].whitespace & ~whitespaceBefore);
        final last = children.length - 1;
        children[last] = children[last]
            .withWhitespace(children[last].whitespace & ~whitespaceAfter);
      }

      tokens[i] = token.copyWith(text: text, children: children);
    }

    return tokens;
  }
}
