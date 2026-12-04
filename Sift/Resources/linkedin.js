// Sift: LinkedIn filters that CSS can't express: promoted and suggested posts, found by their label.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_linkedin) return;
  window.__sift_linkedin = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    // Suggested and promoted off: posts and blocks labelled so.
    if (has('no-suggested')) {
      labeled('span, p, h2, h3', ['promoted', 'suggested', 'people you may know', 'recommended for you', 'jobs recommended for you',
        'add to your feed', 'more profiles for you', 'people also viewed'],
        'article, [data-id], [data-urn], .feed-shared-update-v2, li.feed-item, section, aside');
    }

    if (has('no-nav')) {
      window.__siftHideBottomBar('a[href*="/mynetwork"], a[href*="/notifications"], a[href*="/jobs"]');
    }
  }

  window.__siftWatch(sweep);
})();
