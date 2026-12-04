// Sift: Snapchat filters that CSS can't express: blocks found by their label.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_snapchat) return;
  window.__sift_snapchat = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    if (has('no-spotlight')) {
      labeled('h2, h3, span', ['spotlight', 'trending on spotlight'], 'section, aside');
    }
    if (has('no-stories')) {
      labeled('h2, h3, span', ['stories', 'discover'], 'section, aside');
    }
  }

  window.__siftWatch(sweep);
})();
