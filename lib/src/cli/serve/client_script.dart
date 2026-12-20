// The dev client injected into HTML pages served by `ngx serve`. It is a
// plain script served from `/__ngx/client.js`; the application itself has
// no dependency on it, and production builds never contain it.

/// URL path of the dev client script.
const String devClientPath = '/__ngx/client.js';

/// URL path of the Server-Sent Events endpoint.
const String devEventsPath = '/__ngx/events';

/// Inserts the dev client `<script>` into [html]: before `</head>` if
/// present, otherwise after the opening `<body ...>`, otherwise at the start.
/// [buildId] lets the client tell whether the page is stale.
String injectDevClient(String html, String buildId) {
  final tag = '<script src="$devClientPath?b=${Uri.encodeQueryComponent(buildId)}" async></script>';
  if (html.contains(devClientPath)) return html;
  final lower = html.toLowerCase();
  final head = lower.indexOf('</head>');
  if (head >= 0) return '${html.substring(0, head)}$tag${html.substring(head)}';
  final body = lower.indexOf('<body');
  if (body >= 0) {
    final end = lower.indexOf('>', body);
    if (end >= 0) return '${html.substring(0, end + 1)}$tag${html.substring(end + 1)}';
  }
  return '$tag$html';
}

/// Events: `hello` {buildId, diagnostics}, `reload` {reason}, `css` {path,
/// version}, `hot` {buildId, modules, version}, `errors` {diagnostics}, `ok` {}.
const String devClientScript = r'''
(function () {
  'use strict';
  if (window.__ngxDevClient) return;
  window.__ngxDevClient = true;

  var script = document.currentScript;
  var pageBuild = null;
  if (script && script.src) {
    var m = /[?&]b=([^&]*)/.exec(script.src);
    if (m) pageBuild = decodeURIComponent(m[1]);
  }
  var OVERLAY = '__ngx_error_overlay';

  function el(tag, style, text) {
    var e = document.createElement(tag);
    if (style) e.setAttribute('style', style);
    if (text != null) e.textContent = text;
    return e;
  }

  function hideErrors() {
    var o = document.getElementById(OVERLAY);
    if (o) o.remove();
  }

  function showErrors(list) {
    hideErrors();
    if (!list || !list.length) return;
    var root = el('div',
      'position:fixed;inset:0;z-index:2147483647;overflow:auto;background:rgba(20,20,24,.94);' +
      'color:#eee;font:13px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;padding:24px;');
    root.id = OVERLAY;
    var head = el('div', 'display:flex;justify-content:space-between;align-items:center;margin-bottom:16px;');
    var errors = list.filter(function (d) { return d.severity === 'error'; }).length;
    head.appendChild(el('div', 'font-size:16px;color:#ff6b6b;font-weight:bold;',
      'ngx serve: ' + errors + ' compile error' + (errors === 1 ? '' : 's')));
    var close = el('button', 'background:none;border:1px solid #666;color:#eee;cursor:pointer;padding:2px 10px;', 'Close');
    close.onclick = hideErrors;
    head.appendChild(close);
    root.appendChild(head);
    list.forEach(function (d) {
      var box = el('div', 'margin:0 0 16px;padding:12px;border-left:3px solid ' +
        (d.severity === 'error' ? '#ff6b6b' : '#f0c674') + ';background:rgba(255,255,255,.04);');
      var loc = el('div', 'color:#8abeb7;', (d.location ? d.location + ' ' : '') + '[' + d.source + ']');
      box.appendChild(loc);
      box.appendChild(el('div', 'white-space:pre-wrap;margin-top:4px;',
        d.severity + (d.code ? ' ' + d.code : '') + ': ' + d.message));
      if (d.context) box.appendChild(el('pre', 'margin:8px 0 0;color:#aaa;white-space:pre;overflow:auto;', d.context));
      root.appendChild(box);
    });
    (document.body || document.documentElement).appendChild(root);
  }

  function swapCss(path, version) {
    var links = document.querySelectorAll('link[rel~="stylesheet"]');
    var found = false;
    for (var i = 0; i < links.length; i++) {
      var link = links[i];
      var url = new URL(link.href, location.href);
      if (url.origin !== location.origin || url.pathname !== path) continue;
      found = true;
      url.searchParams.set('ngx_v', String(version));
      var next = link.cloneNode();
      next.href = url.pathname + url.search;
      next.onload = next.onerror = (function (old) { return function () { old.remove(); }; })(link);
      link.parentNode.insertBefore(next, link.nextSibling);
    }
    if (!found) location.reload();
  }

  // Hot module replacement. The page keeps the modules it runs; the new version
  // of the generated ones is loaded next to them, with the same modules of
  // the application, and gives its definitions to the running ones (see
  // `replaceMetadata`).
  var hot = Promise.resolve();
  function hotUpdate(d) {
    var replace = window.ngxReplaceMetadata;
    if (!replace) return Promise.reject(new Error('the application is not running'));
    // The modules of DDC are not those of the browser: its bootstrap loads them.
    var load = window.ngxModuleVersions || function (path, version) {
      return Promise.all([import(path), import(path + '?ngx_v=' + version)]);
    };
    return Promise.all(d.modules.map(function (path) { return load(path, d.version); })).then(function (versions) {
      versions.forEach(function (v) {
        Object.keys(v[1]).forEach(function (library) {
          var from = v[0][library], to = v[1][library];
          Object.getOwnPropertyNames(to).forEach(function (name) {
            if (!/NgDef$/.test(name)) return;
            if (!from || !(name in from)) throw new Error(name + ' is new');
            replace(from[name], to[name]);
          });
        });
      });
      if (!window.ngxApplyReplacements()) throw new Error('a component cannot be updated in place');
      pageBuild = d.buildId;
      hideErrors();
    });
  }

  function connect() {
    var es = new EventSource('/__ngx/events');
    es.addEventListener('hello', function (e) {
      var d = JSON.parse(e.data);
      if (pageBuild !== null && d.buildId !== pageBuild) { location.reload(); return; }
      pageBuild = d.buildId;
      if (d.diagnostics && d.diagnostics.length) showErrors(d.diagnostics); else hideErrors();
    });
    es.addEventListener('reload', function () { location.reload(); });
    es.addEventListener('hot', function (e) {
      var d = JSON.parse(e.data);
      // In order: one update may still be loading when the next one arrives.
      hot = hot.then(function () { return hotUpdate(d); }).catch(function (error) {
        console.warn('ngx serve: reloading the page:', error);
        location.reload();
      });
    });
    es.addEventListener('css', function (e) { var d = JSON.parse(e.data); swapCss(d.path, d.version); });
    es.addEventListener('errors', function (e) { showErrors(JSON.parse(e.data).diagnostics); });
    es.addEventListener('ok', function (e) {
      var d = JSON.parse(e.data);
      if (d && d.buildId) pageBuild = d.buildId;
      hideErrors();
    });
  }
  connect();
})();
''';
