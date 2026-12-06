# stack_trace (ported)

Origin: [`package:stack_trace`](https://pub.dev/packages/stack_trace) version 1.12.2, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: Only the `lib/` sources reachable from the Sass port are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed.
