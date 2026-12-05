// MAIN-world detection script (port of shell-browser/src/app/detect-angular.ts).
//
// Plain JS on purpose: it must run in the page's own JS world (to see
// `window.__ngx_devtools__` / `window.ng`), and a dart2js program injected
// there would share globals with the inspected app's own Dart runtime. It is
// ~50 lines with no logic worth compiling.
(function () {
  'use strict';
  function strip(url) {
    var q = url.indexOf('?');
    if (q > -1) url = url.substring(0, q);
    var h = url.indexOf('#');
    if (h > -1) url = url.substring(0, h);
    return url;
  }
  var href = strip(window.location.href);
  var source = 'angular-devtools-detect-angular-' + href;
  var destination = 'angular-devtools-content-script-' + href;
  var timeout = null;

  function detect() {
    var ngx = window.__ngx_devtools__;
    var ng = window.ng;
    var hasNgDebug = typeof ng === 'object' && ng !== null &&
        (typeof ng.getComponent === 'function' || typeof ng.probe === 'function');
    var root = document.querySelector('[ng-version]');
    var version = ngx ? String(ngx.version || '0.0.0') : (root ? root.getAttribute('ng-version') : null);
    var isAngular = !!ngx || !!version;
    var major = version ? parseInt(String(version).split('.')[0], 10) : NaN;
    var detection = {
      isIvy: !!ngx || (!!root && typeof root.__ngContext__ !== 'undefined'),
      isAngular: isAngular,
      isDebugMode: isAngular && (ngx ? ngx.devMode !== false : hasNgDebug),
      // ngx_next speaks the protocol of the Angular version it ports.
      isSupportedAngularVersion: !!ngx || (isAngular && (major >= 12 || major === 0)),
      isAngularDevTools: true,
      // ngx extension only: an in-app backend will answer the handshake.
      ngxBackend: !!ngx,
    };
    window.postMessage(detection, '*');
    window.postMessage({
      source: source,
      topic: 'detectAngular',
      args: [detection],
      __ignore_ng_zone__: true,
      __NG_DEVTOOLS_EVENT__: true,
    }, '*');
    timeout = setTimeout(detect, 1000);
  }

  window.addEventListener('message', function (e) {
    var d = e.data;
    if (e.source === window && d && d.source === destination && d.topic === 'backendInstalled') {
      clearTimeout(timeout);
    }
  });
  detect();
})();
