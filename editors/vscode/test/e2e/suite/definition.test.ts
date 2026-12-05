import * as assert from 'node:assert';
import * as vscode from 'vscode';

import {beforeAll, suite, test} from './harness';
import {activate, APP_COMPONENT, DEFINITION_COMMAND, FOO_COMPONENT, FOO_TEMPLATE, poll, toLocation} from './utils';

suite('ngx definitions and navigation', () => {
  beforeAll(() => activate(APP_COMPONENT()).then(() => undefined));

  test('definition of a component member used in an inline template', async () => {
    //   template: '<h1>Hello {{ name }}</h1>',
    //                           ^
    const uri = vscode.Uri.file(APP_COMPONENT());
    const definitions = await poll(
      () =>
        vscode.commands.executeCommand<(vscode.Location | vscode.LocationLink)[]>(
          DEFINITION_COMMAND,
          uri,
          new vscode.Position(4, 26),
        ),
      (d) => (d ?? []).some((l) => toLocation(l).path === APP_COMPONENT()),
    );
    const def = definitions.map(toLocation).find((l) => l.path === APP_COMPONENT())!;
    //   String name = 'ngx';
    assert.strictEqual(def.range.start.line, 7);
    assert.strictEqual(def.range.start.character, 9);
    assert.strictEqual(def.range.end.character, 9 + 'name'.length);
  });

  test('go to the template of a component', async () => {
    const editor = await activate(FOO_COMPONENT());
    // On the class name.
    editor.selection = new vscode.Selection(6, 7, 6, 7);
    await poll(
      async () => {
        await vscode.commands.executeCommand('ngx.goToTemplateForComponent');
        return vscode.window.activeTextEditor?.document.uri.fsPath;
      },
      (active) => active === FOO_TEMPLATE(),
    );
  });
});
