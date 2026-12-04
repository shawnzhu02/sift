// Sift: Facebook filters that CSS can't express: sponsored and suggested posts, and shelves found by their label.
// Each part follows its Settings switch via window.__siftHas('no-...').
(function () {
  if (window.__sift_facebook) return;
  window.__sift_facebook = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };
  var labeled = window.__siftHideLabeled;

  function sweep() {
    window.__siftHideAppPrompts();

    var POST = 'article, [role="article"], [data-mcomponent="MContainer"][data-type="vscroller"] > div, [data-pagelet^="FeedUnit"], section';

    // Suggested and sponsored off.
    if (has('no-suggested')) {
      labeled('span, a, h3, h4', ['sponsored', 'suggested for you', 'people you may know', 'suggested groups', 'suggested pages',
        'recommended post'], POST);
    }
    if (has('no-reels')) {
      labeled('span, h2, h3', ['reels', 'reels and short videos'], POST);
    }
    if (has('no-stories')) {
      labeled('span, h2, h3', ['stories'], POST);
    }
  }

  window.__siftWatch(sweep);
})();
