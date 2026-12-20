# ngx Language Service for VS Code

Editor support for [ngx_next](../../README.md) (Angular for Dart) templates,
ported from Angular's `vscode-ng-language-service`. It requires the
[Dart extension](https://marketplace.visualstudio.com/items?itemName=Dart-Code.dart-code),
which keeps providing everything for plain Dart code.

## Features

In inline templates (`template: '''...'''`) and external templates
(`templateUrl: 'app.html'`):

- diagnostics (pushed as you type, debounced by `ngx.diagnostics.delay`);
- completions, including snippets for control flow blocks and edits that add
  the missing `imports:` entry;
- quick info on hover, signature help in pipe/method calls;
- go to definition and type definition, find references, rename, in templates and
  in the Dart code of the package (through the analysis server of the Dart SDK,
  started when it is needed);
- quick fixes and refactorings (code actions);
- folding, smart selection, linked editing of tag names, document symbols,
  inlay hints and semantic highlighting (external templates);
- *ngx: Go to Component* (from a template, also as a code lens) and
  *ngx: Go to Template* (from a component).

Syntax highlighting (TextMate grammars) covers Angular template syntax in
`.html` files and in the `template:`, `styles:` and `host:` arguments of
`@Component`/`@Directive` annotations, including Dart string escapes
(`\$event`) and interpolation (`$name`, `${expr}`) in non-raw strings.

## How the server runs

The extension starts `ngx language-server` (implemented in
`lib/src/language_server/` of ngx_next), speaking LSP over stdio:

1. `ngx.server.path` when set: an `ngx` executable
   (`dart compile exe bin/ngx.dart -o ngx`) or a `.dart` script run with the
   Dart VM;
2. otherwise `dart run ngx_next:ngx language-server` in the first workspace
   package whose `pubspec.yaml` depends on `ngx_next` (run `dart pub get`
   there first).

The Dart SDK is taken from `ngx.dartSdkPath`, the Dart extension's
`dart.sdkPath`, or `PATH`. The server only starts in trusted workspaces,
because it runs code from the workspace.

The server finds a project for each file by walking up to the nearest
`pubspec.yaml`; packages that do not use ngx_next are ignored, and so are files
in the pub cache and `.dart_tool`.

## Settings

| Setting | Default | |
|---|---|---|
| `ngx.server.path` | `""` | Server executable or `.dart` script. |
| `ngx.server.extraArgs` | `[]` | Extra `ngx language-server` arguments. |
| `ngx.server.useClientSideFileWatcher` | `true` | Let VS Code watch files for the server. |
| `ngx.dartSdkPath` | `""` | Dart SDK used to run the server, or, when the server is an executable, to read the types of the `dart:` libraries. |
| `ngx.log` | `off` | Server log verbosity (`terse`, `normal`, `verbose`); see *ngx: Open Language Server Log*. |
| `ngx.trace.server` | `off` | Trace the LSP messages in the output channel. |
| `ngx.suppressDiagnosticCodes` | `""` | Comma-separated codes, e.g. `NG8103`. |
| `ngx.diagnostics.delay` | `300` | Milliseconds before diagnostics are recomputed. |
| `ngx.suggest.includeCompletionsWithSnippetText` | `true` | Snippet completions. |

Run `dart run ngx_next:ngx language-server --help` for the server's own
options (for other editors: any LSP client can launch it the same way).

## Development

```sh
cd editors/vscode
npm install
npm run compile          # TypeScript -> out/
npm run test:syntaxes    # TextMate grammar cases (test/syntaxes)
npm run test:e2e         # VS Code + Dart extension on test/e2e/test-workspace
npm run package          # .vsix
```

From the ngx_next root, `dart test test/language_server` tests the server
(with a fake language service) and checks that the extension's grammars,
commands, requests and flags agree with it.

The grammars in `syntaxes/` come from two places, both generated:

- `template*.json`, `expression.json`, `let-declaration.json`: Angular's
  grammars with scope names renamed `*.ng` -> `*.ngx` (so both extensions can
  be installed), via
  `npm run sync:syntaxes -- <angular>/vscode-ng-language-service/syntaxes`
  (`tool/sync_syntaxes.dart`);
- `inline-template.json`, `inline-styles.json`, `host-object-literal.json`,
  `dart-string.json`: the Dart counterparts of Angular's TypeScript
  injections, from `tool/dart_grammars.dart` (`npm run build:syntaxes`).

To debug, open `editors/vscode` in VS Code and launch an *Extension
Development Host*, with `ngx.server.path` pointing at `bin/ngx.dart` of your
ngx_next checkout so server changes apply on restart (*ngx: Restart Language
Server*).
