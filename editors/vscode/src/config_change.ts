/**
 * Which configuration changes need a server restart (the server receives its
 * settings as command line arguments). `ngx.trace.server` is applied by the
 * language client itself.
 */

export interface ConfigurationChangeLike {
  affectsConfiguration(section: string): boolean;
}

export function shouldRestartOnConfigurationChange(e: ConfigurationChangeLike): boolean {
  if (e.affectsConfiguration('dart.sdkPath')) {
    return true;
  }
  if (!e.affectsConfiguration('ngx')) {
    return false;
  }
  return (
    e.affectsConfiguration('ngx.server') ||
    e.affectsConfiguration('ngx.dartSdkPath') ||
    e.affectsConfiguration('ngx.log') ||
    e.affectsConfiguration('ngx.suppressDiagnosticCodes') ||
    e.affectsConfiguration('ngx.diagnostics') ||
    e.affectsConfiguration('ngx.suggest')
  );
}
