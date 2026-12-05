import * as assert from 'node:assert';
import * as vscode from 'vscode';

import {beforeAll, suite, test} from './harness';
import {activate, FOO_TEMPLATE, poll} from './utils';

suite('ngx diagnostics', () => {
  beforeAll(() => activate(FOO_TEMPLATE()).then(() => undefined));

  test('reports an unknown property binding in an external template', async () => {
    const uri = vscode.Uri.file(FOO_TEMPLATE());
    const diagnostics = await poll(
      async () => vscode.languages.getDiagnostics(uri),
      (all) => all.some((d) => d.source === 'ngx' && d.message.includes('unknownProp')),
    );
    const diagnostic = diagnostics.find((d) => d.message.includes('unknownProp'))!;
    // <p [unknownProp]="title"></p>
    assert.strictEqual(diagnostic.range.start.line, 1);
    assert.strictEqual(diagnostic.severity, vscode.DiagnosticSeverity.Error);
  });

  test('diagnostics follow edits', async () => {
    const uri = vscode.Uri.file(FOO_TEMPLATE());
    const document = await vscode.workspace.openTextDocument(uri);
    const edit = new vscode.WorkspaceEdit();
    edit.replace(uri, document.lineAt(1).range, '<p [title]="title"></p>');
    assert.ok(await vscode.workspace.applyEdit(edit));
    try {
      await poll(
        async () => vscode.languages.getDiagnostics(uri),
        (all) => !all.some((d) => d.source === 'ngx' && d.message.includes('unknownProp')),
      );
    } finally {
      await vscode.commands.executeCommand('workbench.action.files.revert');
    }
  });
});
