// Sift: TikTok filters that CSS can't express: its bottom bar, found from the links inside it.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_tiktok) return;
  window.__sift_tiktok = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    if (has('no-nav')) {
      window.__siftHideBottomBar('a[href="/foryou"], a[href="/following"], a[href="/explore"], a[href="/friends"]');
    }
    // Explore off: "You may like" and "Suggested accounts" blocks.
    if (has('no-explore')) {
      labeled('h2, h3, p, span', ['you may like', 'suggested accounts', 'trending', 'discover'], 'section, aside, [class*="Container"]');
    }
  }

  window.__siftWatch(sweep);
})();
