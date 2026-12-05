import * as assert from 'node:assert';
import * as vscode from 'vscode';

import {beforeAll, suite, test} from './harness';
import {activate, APP_COMPONENT, COMPLETION_COMMAND, FOO_TEMPLATE, poll} from './utils';

const labels = (list: vscode.CompletionList | undefined) =>
  (list?.items ?? []).map((i) => (typeof i.label === 'string' ? i.label : i.label.label));

suite('ngx completions', () => {
  beforeAll(() => activate(FOO_TEMPLATE()).then(() => undefined));

  test('component members in an external template interpolation', async () => {
    // <h2>{{ title }}</h2>
    //        ^
    const uri = vscode.Uri.file(FOO_TEMPLATE());
    const list = await poll(
      () => vscode.commands.executeCommand<vscode.CompletionList>(COMPLETION_COMMAND, uri, new vscode.Position(0, 7)),
      (l) => labels(l).includes('title'),
    );
    assert.ok(labels(list).includes('title'));
  });

  test('does not duplicate HTML completions in external templates', async () => {
    const uri = vscode.Uri.file(FOO_TEMPLATE());
    const list = await vscode.commands.executeCommand<vscode.CompletionList>(
      COMPLETION_COMMAND,
      uri,
      new vscode.Position(0, 0),
    );
    assert.ok(labels(list).filter((l) => l === '#region').length <= 1, labels(list).join(', '));
  });

  test('component members in an inline template', async () => {
    await activate(APP_COMPONENT());
    //   template: '<h1>Hello {{ name }}</h1>',
    //                           ^
    const uri = vscode.Uri.file(APP_COMPONENT());
    const list = await poll(
      () => vscode.commands.executeCommand<vscode.CompletionList>(COMPLETION_COMMAND, uri, new vscode.Position(4, 26)),
      (l) => labels(l).includes('name'),
    );
    assert.ok(labels(list).includes('name'));
  });
});
