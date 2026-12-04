// Sift: X filters that CSS can't express: keeping Home on Following, and blocks found by their label.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_x) return;
  window.__sift_x = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    // For you off: Home stays on the Following tab, and the For you tab goes.
    if (has('no-foryou') && location.pathname === '/home') {
      var tabs = document.querySelectorAll('[data-testid="ScrollSnap-List"] [role="tab"], nav[role="navigation"] [role="tab"]');
      for (var i = 0; i < tabs.length; i++) {
        var label = (tabs[i].textContent || '').trim().toLowerCase();
        if (label === 'for you') {
          hide(tabs[i].closest('[role="presentation"]') || tabs[i]);
        } else if (label === 'following' && tabs[i].getAttribute('aria-selected') !== 'true' && !tabs[i].__siftPicked) {
          tabs[i].__siftPicked = true;
          tabs[i].click();
        }
      }
    }

    // Who to follow and ads off.
    if (has('no-suggested')) {
      labeled('h2 span, [data-testid="cellInnerDiv"] h2', ['who to follow', 'you might like', 'creators for you', 'discover more'],
        '[data-testid="cellInnerDiv"]');
    }

    if (has('no-explore')) {
      labeled('h2 span', ["what's happening", 'trending now', 'trends for you'], '[data-testid="cellInnerDiv"], section, aside');
    }
  }

  window.__siftWatch(sweep);
})();
