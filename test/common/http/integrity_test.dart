// Integrity metadata and its hashes; the vectors come from Python's hashlib.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:ngx_next/src/common/http/server/integrity.dart';
import 'package:ngx_next/src/common/http/server/sha512.dart';
import 'package:ngx_next/src/common/http/sha256.dart';
import 'package:test/test.dart';

/// The hashes (SHA-256, SHA-384, SHA-512) of [_data], by length.
const Map<int, (String, String, String)> _vectors = {
  0: ('47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=',
      'OLBgp1GsljhM2TJ+sbHjaiH9txEUvgdDTAzHv2P24donTt6/529l+9Ua0vFImLlb',
      'z4PhNX7vuL3xVChQ1m2AB9Yg5AULVxXcg/SpIdNs6c5H0NE8XYXysP+DGNKHfuwvY7kxvUdBeoGlODJ6+SfaPg=='),
  1: ('S/USLzRFVMU73i67jNK349FgCtYxw4Wl18ziPHeFRZo=',
      'jSzofYb1X8+rdwoEewkNojJw+iBoMt/qfgyUb/9FH4Ga3SQjdL5VGw1jGO1sfUHY',
      'e1S2aDbB+90T0kQdnhQ03GLKZ3+2j1/makZLqt7NvQBXb41rWsO8yAhEt9ULHMZgNES758/Pj8CqHuPGNtnjOQ=='),
  55: ('ga/lt4jcLOE4/4PZsgFk23WpTXXSskMu6koO9gUIjHI=',
      'oYcOXkgYsKMZhmiU2EgDfHXrfEAN5K+dMh3H6HcM6PTycqHyJvTpxZmLwoEXCmqA',
      'GZEPuzRL9XRI//numlgQbzHiOoozmqkfjDHo79GAWV9q6pTPSrtyYrXZPj1w78OHA8zCBOOjuV+qVMUDrOs/Yg=='),
  56: ('KrpU8KxjJCCitQJDFAiGbkDh1eQw30zYImQseKsuucE=',
      'co9yZP3ixGtoRAHHqZ6oKEkBIXJVJmARgAP0cJshh66cFt5dSHQ+cp46A2HUZgC9',
      'h//89od34CHWBouusYqHfZjdGcdYQ10ZZPltJoZaAAYKD0STOB1ZQU9IPzjnKqqPw2T9BgWirqkscJhh4otDyQ=='),
  63: ('cz09Tuee5nFFv3PaE1iPbyNdN0FPxksUovAPF2J5L14=',
      'fodLwpeSQKIgA8f1lERd3WWyPqgm8LkTejv6QAPQC0O+AcgijYhif2VyY6/PxkzN',
      'ot8TY8PKpfJ0TLZs0DiFYyzW/o6MknKXZ2HH6ysPQ4JHogGQKRTsYWs7ODUu/mw0V6DpC45i6/irmfnZK4+02w=='),
  64: ('eTIpB7Pp0BPX3CwvJWZ02/czBFzeAd81OSccb1YF/rg=',
      'HIZRGjhRtXptJ17XHE+M5v7CSEtztMp/yR1GrWx09/t1pGb1f4JEwRQ2lAiMoJ+C',
      'r7orGkRBsjM6f0hoj3puODkxICS61ZDaUjfDg4IcOp6nX/uoUsz1uF2HcmEoUB29a4Bzy8hcCR8pP2g1QsPtnQ=='),
  111: ('tBrlIzuew12FdqAyA00oV7ZnphjHA4cU1yfU2uOqJSU=',
      'LTnV4O0P1AyyDIYPAGIZ5SmbMeZHzYCcIYFa3x4FMNcHuhI/3IjwqHCqKw4nFDB8',
      '33nhhTjsghINDrWfkq3pP8eG5HtcYiEhoGVQNwiIL3gB+ksRUZdQS3T+tCDuWPuFcYq5ilv0Yb9/iJdHLCa+TQ=='),
  112: ('CUlWO8eOXM2FYD+iA2ijPtPS2gFByChKOxUV/kaDzdc=',
      'urwChVbyIW2S+QMc7gFlZaUFIJoC6KjwkP0BZARNW095QalQ9A0ldiTUwY1QbXXn',
      '1zd7xwR0ANqjNIOUam4uxHYJvF9kuDCe/9jTi3ZLbvJQCGURzEzJtOWAZhPs3yp7hv/PC5yIpXG4abMt/spLCg=='),
  113: ('eXsTiBnEZYrFoBF//n2I8rHylDIX3elhv9Nk8f0QKow=',
      'WDC6vAI6lk4xpj8AQ2S/w7YLqps5Lx6O0fp998nehk/mkd/FP/GA8xQQpnetjqSQ',
      'aaEn0ZOlvTI5U10JPcccMsNN8T0rGYKn9GA1ofiphDCM1Vklfb3hfI3dgpm+5wGLgy5FxH7HE1BVF2V5eXxAvQ=='),
  119: ('bIfu3wlrNF3iBbcC5SI7c7RHoyB3kd7T6gB7oV7Wc24=',
      'bR4dS0sJtFNZfr0jtA0nn4OzswafXhZiHikfsqBP3Uq1X8CtDMuh2WL0ksCMrbmH',
      'HvrnHjDDvcbN5yR4hzahAFP+UvSuGEHcJQA6oACjXBvpFUKUBNxzcZzumUX1W4FswzkJNohb14zhHsVnIfEpVw=='),
  120: ('QlAM9qHjk21rngvP4pbWVLYyVeUlSH02NNCxX95ZHE0=',
      'HO7hFT5lOZAWIBjkmMsJccROLJmT0cIGgYUA8+F8EjxIGioSXmPB3YTCHWtbWmGV',
      'rSqOTnah2e7KVJhS7QPovaFZASDNH6vn99bwshG+Cx1YuDMJHq02PFyVZJOO/UXslYMEEeSlwZ3k1hPdEKrS5Q=='),
  127: ('aPb/cQJ2kAwP+7xXQm9n4AwuAfB1DH7cJawGuM56gJU=',
      '2TobDFU5S4W2lGlPDl51JhJIX0ARxoexG7zpeb1ENGUA63YJHfe7/2PRNMayujC3',
      'grf8Dh5dG7jlbiXO+DuhIF07O0TJ76yzOxGxP/xH0VAr60ucyIUjnZoDolV1fFgu6aqicMdC+L/ZWSKEQ3BL9Q=='),
  128: ('SJ1V/qmnOvNrbdC+e0EX2OVoM4bTlUTopEyZqH82hwc=',
      'jSLR3HEzasY+FV8l4KgMF1IFAvHlXCaqtoXF0e11GF3qMiNggK3/61Pc44gt83Sp',
      '61EZpMPhdqPgyyv4piN73B5HT59QHyfIQoTSKJsa3jpaGRMjait3Hg9DXyqbF3kusj65IkihmfmRIo/2XeVdCQ=='),
  129: ('ThVWsumlCjzJR48yVHJ7AQZfmsXSw6i0zVOK5yQLuH0=',
      'l8OEBYKvnwAHl1U9bc5JLn8lnE6Wk7/rgZMlIe8nPGiwLmN9kBnbhFYJXLBaLAFM',
      'BuaL9xGFsf2h1kvI3CIa6qkEC0DSAtYDD4QJQP8uUwBWVQ5ovV16aNb8+RAHfNW2wL76h3pDbdrnZt0nhZLStg=='),
  239: ('7TxbFKD4h99eA/MAwRe9KEMcDZFLzaPB4J3GV6CeKjA=',
      '1gC2m4UUumWtrtH2zy72rQNhHMX7jipRy5y51aqmaoI6efFFlCC8C1cwdD/3/aBc',
      'UR87AjF8OD4n63BkzG4dch0sD/1++1y3BkfwZV6pMogFLVZokvShsUNCrfFPlnQOdDM0a1jVIdhPqLz64Ryp+A=='),
  240: ('x7bMdKKvK8akIonZWon7dtAvm0yzx5LhyQaDw2A2Bqw=',
      'FL7ooBYILGSEV32wjme0D1BB59BHRY5YmNq70aBEFgNnjmabrMXeBt5Neqp8lDvW',
      'd01qEgZIWhwjQs/dxYbSsK+eePTtlbaf8Yv2+j7L5Z/XrhG9xa/UYPRP2Eta8IAW6JhrBHTRUVFI752AaOje3g=='),
  1000: ('aw33ZickPQlbDEQAy2WLfoBN0DRhzAOu6PyP4LytoWg=',
      'EpifqFRgemy4oVupoNZA6f7aCO3Kjtws5IyBGlHPZ+QeExWBDYL+zRNJUz9RXMut',
      'XJgzprbRTKvVJWrlDpIXFjdg1EuvpA0uDmTuE6K3TsPxDZZaBMc4HRI4PFnuRJx1JBMD6zgG3PHYygxWb+Htag=='),
};

List<int> _data(int length) => [for (var i = 0; i < length; i++) (i * 7 + length) % 256];

void main() {
  test('hashes have the values of the standard', () {
    _vectors.forEach((length, expected) {
      final data = _data(length);
      expect((base64.encode(sha256Bytes(data)), base64.encode(sha384(data)), base64.encode(sha512(data))), expected,
          reason: '$length bytes');
    });
  });

  final (hash256, hash384, hash512) = _vectors[1000]!;
  bool? matches(String metadata) => IntegrityMetadata.parse(metadata)?.matches(_data(1000));

  test('a hash matches in either alphabet, with or without padding and options', () {
    expect(matches('sha256-$hash256'), isTrue);
    expect(matches(' \n SHA384-$hash384?foo=bar '), isTrue);
    expect(matches('sha512-${hash512.replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '')}'), isTrue);
    expect(matches('sha256-${_vectors[1]!.$1}'), isFalse);
    expect(matches('sha256-${_vectors[1]!.$1} sha256-$hash256'), isTrue);
  });

  test('only the strongest algorithm counts', () {
    expect(matches('sha256-$hash256 sha512-${_vectors[1]!.$3}'), isFalse);
    expect(matches('sha512-$hash512 sha256-${_vectors[1]!.$1}'), isTrue);
  });

  test('a value that is not a hash matches nothing', () {
    expect(matches('sha256'), isFalse);
    expect(matches('sha256-'), isFalse);
    expect(matches('sha256-?'), isFalse);
  });

  test('nothing is verified without a supported algorithm', () {
    for (final metadata in [null, '', '  ', 'md5-abc', 'sha1-$hash256', 'foo']) {
      expect(IntegrityMetadata.parse(metadata), isNull);
    }
  });
}
