// Sift: Reddit filters that CSS can't express: promoted posts and recommendation blocks found by their label.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_reddit) return;
  window.__sift_reddit = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    // Always hidden: posts marked Promoted.
    labeled('span, faceplate-tracker', ['promoted'], 'article, shreddit-post, shreddit-ad-post');

    // Popular and All off: "Popular communities" and "Trending" blocks.
    if (has('no-popular')) {
      labeled('h2, h3, span', ['popular communities', 'trending today', 'popular near you'], 'aside, section, faceplate-tracker');
    }
  }

  window.__siftWatch(sweep);
})();
