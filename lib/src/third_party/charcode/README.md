# charcode (ported)

Origin: [`package:charcode`](https://pub.dev/packages/charcode) version 1.4.0, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: only `ascii.dart` is kept (`charcode.dart` no longer exports the unused `html_entity.dart`); nothing else was changed.
