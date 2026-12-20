/**
 * Finds how to start `ngx language-server`:
 *
 * 1. `ngx.server.path`: an `ngx` executable (`dart compile exe bin/ngx.dart`)
 *    or a `.dart` script (run with the Dart VM);
 * 2. otherwise `dart run ngx_next:ngx language-server` in the first workspace
 *    package that depends on ngx_next, so the server matches the ngx_next
 *    version the project resolved.
 *
 * The Dart executable comes from `ngx.dartSdkPath`, then the Dart extension's
 * `dart.sdkPath`, then `PATH`.
 */

import * as fs from 'node:fs';
import * as path from 'node:path';
import * as vscode from 'vscode';

export interface ServerCommand {
  command: string;
  args: string[];
  cwd?: string;
  /** Human-readable summary for the output channel. */
  description: string;
}

const exe = process.platform === 'win32' ? '.exe' : '';

function expandVariables(value: string): string {
  const folder = vscode.workspace.workspaceFolders?.[0]?.uri.fsPath ?? '';
  return value
    .replace(/\$\{workspaceFolder\}/g, folder)
    .replace(/^~(?=$|[\\/])/, process.env['HOME'] ?? process.env['USERPROFILE'] ?? '~');
}

/** The Dart SDK of the settings, if any. */
function configuredDartSdk(config: vscode.WorkspaceConfiguration): string | undefined {
  const candidates = [config.get<string>('ngx.dartSdkPath', ''), config.get<string>('dart.sdkPath', '')];
  for (const candidate of candidates) {
    if (!candidate || !candidate.trim()) continue;
    const sdk = expandVariables(candidate.trim());
    if (fs.existsSync(path.join(sdk, 'bin', `dart${exe}`))) return sdk;
  }
  return undefined;
}

/** The `dart` executable to use. */
export function resolveDartExecutable(config: vscode.WorkspaceConfiguration): string {
  const sdk = configuredDartSdk(config);
  return sdk === undefined ? `dart${exe}` : path.join(sdk, 'bin', `dart${exe}`);
}

/** Whether the pubspec at [pubspecPath] is ngx_next itself or depends on it. */
export function pubspecUsesNgx(pubspecPath: string): boolean {
  let text: string;
  try {
    text = fs.readFileSync(pubspecPath, 'utf8');
  } catch {
    return false;
  }
  return /^name:\s*ngx_next\s*$/m.test(text) || /^[ \t]+ngx_next[ \t]*:/m.test(text);
}

/** Directory of the first workspace package that uses ngx_next. */
export async function findNgxPackage(): Promise<string | undefined> {
  const folders = vscode.workspace.workspaceFolders ?? [];
  // Workspace folder roots first: the common case, and no glob search.
  for (const folder of folders) {
    const pubspec = path.join(folder.uri.fsPath, 'pubspec.yaml');
    if (pubspecUsesNgx(pubspec)) return folder.uri.fsPath;
  }
  const pubspecs = await vscode.workspace.findFiles(
    '**/pubspec.yaml',
    '{**/.dart_tool/**,**/build/**,**/node_modules/**,**/.git/**}',
    50,
  );
  pubspecs.sort((a, b) => a.fsPath.length - b.fsPath.length);
  for (const uri of pubspecs) {
    if (pubspecUsesNgx(uri.fsPath)) return path.dirname(uri.fsPath);
  }
  return undefined;
}

export async function resolveServerCommand(
  config: vscode.WorkspaceConfiguration,
  serverArgs: string[],
): Promise<ServerCommand | undefined> {
  const configured = config.get<string>('ngx.server.path', '').trim();
  const cwd = vscode.workspace.workspaceFolders?.[0]?.uri.fsPath;
  if (configured) {
    let serverPath = expandVariables(configured);
    if (!path.isAbsolute(serverPath) && cwd) serverPath = path.join(cwd, serverPath);
    if (serverPath.endsWith('.dart')) {
      const dart = resolveDartExecutable(config);
      return {
        command: dart,
        args: [serverPath, 'language-server', ...serverArgs],
        cwd: path.dirname(path.dirname(serverPath)),
        description: `${dart} ${serverPath}`,
      };
    }
    // No SDK runs an executable: it is told which one to read the types of.
    const sdk = configuredDartSdk(config);
    return {
      command: serverPath,
      args: ['language-server', ...(sdk === undefined ? [] : ['--dartSdk', sdk]), ...serverArgs],
      cwd,
      description: serverPath,
    };
  }

  const pkg = await findNgxPackage();
  if (!pkg) return undefined;
  const dart = resolveDartExecutable(config);
  return {
    command: dart,
    args: ['run', 'ngx_next:ngx', 'language-server', ...serverArgs],
    cwd: pkg,
    description: `${dart} run ngx_next:ngx (in ${pkg})`,
  };
}
