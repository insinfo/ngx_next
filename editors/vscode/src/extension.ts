/**
 * Entry point of the ngx VS Code extension.
 */

import * as vscode from 'vscode';

import {NgxLanguageClient} from './client';
import {registerCommands} from './commands';
import {shouldRestartOnConfigurationChange} from './config_change';

let client: NgxLanguageClient | undefined;

export function activate(context: vscode.ExtensionContext): void {
  client = new NgxLanguageClient(context);
  context.subscriptions.push(client);
  const ngx = client;

  const startServer = async () => {
    registerCommands(ngx, context);
    context.subscriptions.push(
      vscode.workspace.onDidChangeConfiguration(async (e) => {
        if (!shouldRestartOnConfigurationChange(e)) {
          return;
        }
        await ngx.stop();
        await ngx.start();
      }),
    );
    try {
      await ngx.start();
    } catch (err) {
      ngx.outputChannel.appendLine(`Failed to start the ngx language server: ${err}`);
      const showOutput = 'Show Output';
      const selection = await vscode.window.showErrorMessage(
        'The ngx language server failed to start. Check that the Dart SDK is available and run ' +
          '`dart pub get` in your package.',
        showOutput,
      );
      if (selection === showOutput) {
        ngx.outputChannel.show();
      }
    }
  };

  // The server runs code from the workspace (`dart run`): wait for trust.
  if (!vscode.workspace.isTrusted) {
    context.subscriptions.push(vscode.workspace.onDidGrantWorkspaceTrust(() => void startServer()));
    return;
  }
  void startServer();
}

export function deactivate(): Thenable<void> | undefined {
  return client?.stop();
}
