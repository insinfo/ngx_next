import 'dart:io';

/// The Chrome binary: `--chrome`, `$CHROME_EXECUTABLE` or the usual install
/// locations (as `benchmark/runtime/browser.dart` finds it). Null when none
/// is found; Playwright's own Chromium (`dart run playwright install
/// chromium`, kept in its cache directory, never in the repository) is used
/// then.
String? findChrome([String? option]) {
  if (option != null && option.isNotEmpty) return option;
  final env = Platform.environment['CHROME_EXECUTABLE'];
  if (env != null && env.isNotEmpty) return env;
  final candidates = Platform.isMacOS
      ? [
          '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
          '/Applications/Chromium.app/Contents/MacOS/Chromium',
        ]
      : Platform.isWindows
          ? [
              r'C:\Program Files\Google\Chrome\Application\chrome.exe',
              r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
            ]
          : ['/usr/bin/google-chrome', '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser'];
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}

/// Chrome flags that make rendering reproducible across runs: no GPU
/// rasterization differences, sRGB, grayscale antialiasing, no hinting
/// changes, no scrollbars.
const List<String> reproducibleRenderingFlags = [
  '--force-color-profile=srgb',
  '--disable-lcd-text',
  '--font-render-hinting=none',
  '--disable-gpu',
  '--hide-scrollbars',
  '--disable-partial-raster',
  '--disable-skia-runtime-opts',
  '--disable-font-subpixel-positioning',
];
