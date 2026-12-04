// Sift: Pinterest filters that CSS can't express: related pins and its bottom bar, found from their labels and links.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_pinterest) return;
  window.__sift_pinterest = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    if (has('no-related')) {
      labeled('h2, h3, span', ['more to explore', 'more like this', 'you might also like', 'more ideas'], 'section, [data-test-id*="related" i]');
    }
    if (has('no-shopping')) {
      labeled('h2, h3, span', ['shop the look', 'shop similar', 'products'], 'section, [data-test-id*="shop" i]');
    }
    if (has('no-nav')) {
      window.__siftHideBottomBar('a[href="/search/"], a[href^="/notifications"], a[href^="/inbox"]');
    }
  }

  window.__siftWatch(sweep);
})();
