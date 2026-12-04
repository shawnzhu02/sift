// Sift: Twitch filters that CSS can't express: recommended shelves and its bottom bar, found from their labels and links.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_twitch) return;
  window.__sift_twitch = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    // Home off: recommended shelves that also show on channel pages.
    if (has('no-home')) {
      labeled('h2, h3, p', ['recommended', 'live channels we think', 'channels we think', 'viewers also watch', 'recommended for you'],
        'section, [class*="shelf" i]');
    }
    if (has('no-nav')) {
      window.__siftHideBottomBar('a[href="/directory"], a[href="/directory/following"], a[href="/search"]');
    }
  }

  window.__siftWatch(sweep);
})();
