// Sift: Threads filters that CSS can't express: its bottom bar and suggested blocks, found from their links and labels.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_threads) return;
  window.__sift_threads = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    if (has('no-nav')) {
      window.__siftHideBottomBar('a[href="/search"], a[href="/activity"]');
    }
    // For you off: "Suggested for you" blocks.
    if (has('no-foryou')) {
      labeled('span, h2, h3', ['suggested for you', 'threads to follow', 'popular'], 'section, [data-pressable-container="true"]');
    }
  }

  window.__siftWatch(sweep);
})();
