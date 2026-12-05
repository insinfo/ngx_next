import * as assert from 'node:assert';
import * as vscode from 'vscode';

import {beforeAll, suite, test} from './harness';
import {activate, APP_COMPONENT, FOO_TEMPLATE, HOVER_COMMAND, hoverText, poll} from './utils';

suite('ngx quick info', () => {
  beforeAll(() => activate(FOO_TEMPLATE()).then(() => undefined));

  test('hover in an external template', async () => {
    // <h2>{{ title }}</h2>
    //        ^
    const uri = vscode.Uri.file(FOO_TEMPLATE());
    const hovers = await poll(
      () => vscode.commands.executeCommand<vscode.Hover[]>(HOVER_COMMAND, uri, new vscode.Position(0, 8)),
      (h) => hoverText(h).includes('title'),
    );
    assert.ok(hoverText(hovers).includes('String'), hoverText(hovers));
  });

  test('hover in an inline template', async () => {
    await activate(APP_COMPONENT());
    //   template: '<h1>Hello {{ name }}</h1>',
    //                           ^
    const uri = vscode.Uri.file(APP_COMPONENT());
    const hovers = await poll(
      () => vscode.commands.executeCommand<vscode.Hover[]>(HOVER_COMMAND, uri, new vscode.Position(4, 27)),
      (h) => hoverText(h).includes('name'),
    );
    assert.ok(hoverText(hovers).includes('String'), hoverText(hovers));
  });
});
