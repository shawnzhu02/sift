// Sift: reports every URL change (including History API changes made by
// single-page apps) to the native router, and gives site scripts a hide helper.
(function () {
  if (window.__siftCommon) return;
  window.__siftCommon = true;

  var last = null;
  function report() {
    var href = location.href;
    if (href === last) return;
    last = href;
    try {
      window.webkit.messageHandlers.sift.postMessage({ type: 'url', href: href });
    } catch (e) {}
  }

  ['pushState', 'replaceState'].forEach(function (name) {
    var original = history[name];
    history[name] = function () {
      var result = original.apply(this, arguments);
      report();
      return result;
    };
  });
  window.addEventListener('popstate', report);
  window.addEventListener('hashchange', report);
  // Fallback for any change the hooks miss.
  setInterval(report, 400);

  // Page background color, so the app can paint the status bar and home
  // indicator strips to match the page.
  var lastColor = null;
  function opaque(c) {
    return c && c !== 'transparent' && !/rgba\([^)]*,\s*0\)$/.test(c);
  }
  function pageColor() {
    var metas = document.querySelectorAll('meta[name="theme-color"]');
    for (var i = 0; i < metas.length; i++) {
      var media = metas[i].getAttribute('media');
      if (!media || window.matchMedia(media).matches) {
        var c = metas[i].getAttribute('content');
        if (c) return c.trim();
      }
    }
    var els = [document.body, document.documentElement];
    for (var j = 0; j < els.length; j++) {
      if (!els[j]) continue;
      var bg = getComputedStyle(els[j]).backgroundColor;
      if (opaque(bg)) return bg;
    }
    return null;
  }
  function reportColor() {
    var c = pageColor();
    if (!c || c === lastColor) return;
    lastColor = c;
    try {
      window.webkit.messageHandlers.sift.postMessage({ type: 'color', value: c });
    } catch (e) {}
  }
  document.addEventListener('DOMContentLoaded', reportColor);
  window.addEventListener('load', reportColor);
  setInterval(reportColor, 1000);

  window.__siftHide = function (el) {
    if (el && el.style) el.style.setProperty('display', 'none', 'important');
  };

  // Helpers for the site scripts.

  // Hides every element matching `selector` whose own short text is one of
  // `phrases` (lower case), or is a label that starts with one ("suggested
  // for you", "promoted by Acme"). A longer line or one with punctuation is
  // somebody's own words ("Popular opinion: ...") and stays. With
  // `container`, hides the nearest ancestor matching it instead (the whole
  // post or block). A container that is the page itself, or much taller than
  // the screen (a whole feed), is left alone and only the label goes.
  function block(el, container) {
    var node = container && el.closest(container);
    if (!node || node.matches('main, body, [role="main"]') || node.querySelector('main, [role="main"]')) return el;
    return node.getBoundingClientRect().height > window.innerHeight * 3 ? el : node;
  }
  window.__siftHideLabeled = function (selector, phrases, container) {
    document.querySelectorAll(selector).forEach(function (el) {
      if (el.children.length > 2) return;
      var t = (el.textContent || '').trim().toLowerCase();
      if (!t || t.length > 60) return;
      for (var i = 0; i < phrases.length; i++) {
        var label = t.indexOf(phrases[i] + ' ') === 0 &&
          (el.closest('h1, h2, h3, h4, h5, [role="heading"]') || (t.length <= phrases[i].length + 12 && !/[:!?.,;"]/.test(t)));
        if (t === phrases[i] || label) {
          window.__siftHide(block(el, container));
          return;
        }
      }
    });
  };

  // "Open app" buttons and links, on any site.
  var APP_PROMPTS = ['open app', 'open in app', 'use the app', 'use app', 'get the app', 'get app',
    'continue in app', 'view in app', 'open the app', 'switch to the app'];
  window.__siftHideAppPrompts = function () {
    document.querySelectorAll('a, button, [role="button"]').forEach(function (el) {
      var t = (el.textContent || '').trim().toLowerCase();
      if (t && t.length < 24 && APP_PROMPTS.indexOf(t) !== -1) window.__siftHide(el);
    });
  };

  // The site's own bar fixed to the bottom of the screen, found from links it
  // holds. Never a bar with a text box in it (a message composer).
  window.__siftHideBottomBar = function (linkSelector) {
    var vh = window.innerHeight;
    document.querySelectorAll(linkSelector).forEach(function (a) {
      for (var node = a.parentElement; node && node !== document.body; node = node.parentElement) {
        var position = getComputedStyle(node).position;
        if (position !== 'fixed' && position !== 'sticky') continue;
        var rect = node.getBoundingClientRect();
        if (rect.bottom >= vh - 2 && rect.height < vh * 0.25 &&
            !node.querySelector('textarea, [contenteditable="true"], [role="textbox"]')) {
          window.__siftHide(node);
        }
        break;
      }
    });
  };

  // Runs fn now and again whenever the page adds content (at most every
  // 400 ms, so typing and scrolling stay smooth).
  window.__siftWatch = function (fn) {
    var queued = false;
    function run() {
      queued = false;
      try { fn(); } catch (e) {}
    }
    function queue() {
      if (queued) return;
      queued = true;
      setTimeout(run, 400);
    }
    queue();
    new MutationObserver(queue).observe(document, { childList: true, subtree: true });
  };
})();
