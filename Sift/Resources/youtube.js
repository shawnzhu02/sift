// Sift: YouTube filters that CSS can't express. Hides items by text and links,
// keeps autoplay off, and (in following-only Shorts mode) collects the Shorts
// your subscriptions posted. Each part follows its Settings switch via
// window.__siftHas('no-...').
(function () {
  if (window.__siftYouTube) return;
  window.__siftYouTube = true;

  var hide = window.__siftHide;
  var has = window.__siftHas || function () { return false; };

  // Containers for one video tile, in the order to try.
  var TILE = [
    'ytm-rich-item-renderer',
    'ytm-video-with-context-renderer',
    'ytm-compact-video-renderer',
    'ytm-media-item',
    'ytm-shorts-lockup-view-model',
    'ytm-shorts-lockup-view-model-v2',
    'ytm-reel-item-renderer',
  ].join(',');

  // Whole sections that hold Shorts.
  var SHELF = [
    'ytm-reel-shelf-renderer',
    'ytm-rich-section-renderer',
    'grid-shelf-view-model',
  ].join(',');

  function onWatchPage() {
    return location.pathname === '/watch';
  }

  // Short ids linked on the page, in page order.
  function shortIds() {
    var ids = [];
    document.querySelectorAll('a[href^="/shorts/"]').forEach(function (a) {
      var m = /^\/shorts\/([A-Za-z0-9_-]+)/.exec(a.getAttribute('href') || '');
      if (m && ids.indexOf(m[1]) === -1) ids.push(m[1]);
    });
    return ids;
  }

  // A channel page whose Subscribe button says you're subscribed.
  function subscribedChannel() {
    var btn = document.querySelector(
      'ytm-subscribe-button-renderer button, yt-subscribe-button-view-model button, .c4-tabbed-header-subscribe button'
    );
    if (!btn) return false;
    var label = ((btn.getAttribute('aria-label') || '') + ' ' + (btn.textContent || '')).toLowerCase();
    return label.indexOf('unsubscribe') !== -1 || label.indexOf('subscribed') !== -1;
  }

  var lastSent = '';
  function collectClips() {
    if (!has('clips-following')) return;
    var path = location.pathname;
    var followedPage =
      path.indexOf('/feed/subscriptions') === 0 ||
      (/\/shorts\/?$/.test(path) && path.indexOf('/shorts') !== 0 && subscribedChannel());
    if (!followedPage) return;
    var ids = shortIds();
    var key = ids.join(',');
    if (!ids.length || key === lastSent) return;
    lastSent = key;
    try {
      window.webkit.messageHandlers.sift.postMessage({ type: 'clips', ids: ids });
    } catch (e) {}
  }

  function sweep() {
    collectClips();

    if (has('no-shorts')) {
      // Any link to a Short: hide its tile (or its shelf).
      document.querySelectorAll('a[href^="/shorts/"]').forEach(function (a) {
        hide(a.closest(SHELF) || a.closest(TILE) || a);
      });
      // Shelves titled Shorts.
      document.querySelectorAll(SHELF).forEach(function (el) {
        var title = el.querySelector('h2, h3, .shelf-header-layout-wiz__title, .reel-shelf-title-wrapper');
        if (title && (title.textContent || '').trim().toLowerCase() === 'shorts') hide(el);
      });
    }

    // Bottom bar and chip/tab items named Home or Shorts.
    document.querySelectorAll('ytm-pivot-bar-item-renderer, yt-tab-shape, ytm-chip-cloud-chip-renderer')
      .forEach(function (el) {
        var label = (el.textContent || '').trim().toLowerCase();
        if ((label === 'home' && has('no-home')) || (label === 'shorts' && has('no-shorts'))) hide(el);
      });

    // "Watch in YouTube app" pop-up: close it (or hide it if there's no close button).
    document.querySelectorAll('dialog, .dialog-container, ytm-mealbar-promo-renderer').forEach(function (d) {
      var text = (d.textContent || '').toLowerCase();
      if (text.indexOf('youtube app') === -1 && text.indexOf('open app') === -1) return;
      var close = d.querySelector('button[aria-label="Close"], [aria-label="Close"] button, button[aria-label*="lose"]');
      if (close && !close.__siftClicked) {
        close.__siftClicked = true;
        close.click();
      } else {
        hide(d.closest('.dialog-container') || d);
      }
    });

    if (onWatchPage()) {
      if (has('no-upnext')) {
        // Everything after the video's own info and comments is recommendations.
        document.querySelectorAll(
          'ytm-single-column-watch-next-results-renderer ytm-item-section-renderer'
        ).forEach(function (section) {
          if (section.querySelector('ytm-comment-section-renderer, ytm-comments-entry-point-header-renderer')) return;
          if (section.querySelector('ytm-video-with-context-renderer, ytm-compact-video-renderer, ytm-media-item, ytm-reel-shelf-renderer')) {
            hide(section);
          }
        });
      }

      // Autoplay toggle: make YouTube's own switch match Sift's, once per
      // page. (Turning Sift's switch back on must turn YouTube's back on too.)
      var want = has('no-autoplay') ? 'true' : 'false';
      var toggle = document.querySelector(
        '.ytm-autonav-toggle-button-container button[aria-pressed="' + want + '"], ' +
        '.ytp-autonav-toggle-button[aria-checked="' + want + '"]'
      );
      if (toggle && !toggle.__siftSet) {
        toggle.__siftSet = true;
        toggle.click();
      }
    }
  }

  // Autoplay off: when a video ends, stay on the page.
  document.addEventListener('ended', function (e) {
    if (!has('no-autoplay')) return;
    if (e.target && e.target.tagName === 'VIDEO' && onWatchPage()) {
      try { e.target.pause(); } catch (err) {}
    }
  }, true);

  // Captions switch off: going fullscreen makes iOS and YouTube switch subtitles on by themselves.
  // Turn every text track off, and press YouTube's CC button back if it's on.
  function captionsOff() {
    if (!has('no-captions')) return;
    document.querySelectorAll('video').forEach(function (v) {
      try {
        for (var i = 0; i < v.textTracks.length; i++) {
          var track = v.textTracks[i];
          if (track.mode !== 'disabled') track.mode = 'disabled';
        }
        if (!v.__siftTracks) {
          v.__siftTracks = true;
          // Tracks YouTube adds later (or fullscreen adds) are switched off as they appear.
          v.textTracks.addEventListener('addtrack', captionsOff);
          v.textTracks.addEventListener('change', captionsOff);
        }
      } catch (e) {}
    });
    var cc = document.querySelector('.ytp-subtitles-button[aria-pressed="true"]');
    if (cc) { try { cc.click(); } catch (e) {} }
  }
  ['fullscreenchange', 'webkitfullscreenchange', 'webkitbeginfullscreen', 'webkitendfullscreen',
   'webkitpresentationmodechanged', 'play', 'loadedmetadata'].forEach(function (name) {
    document.addEventListener(name, function () { captionsOff(); setTimeout(captionsOff, 400); }, true);
  });

  window.__siftWatch(function () { captionsOff(); sweep(); });
})();
