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
        // "Home" only in the bottom bar: a channel's own Home tab stays.
        var bar = el.matches('ytm-pivot-bar-item-renderer');
        if ((label === 'home' && bar && has('no-home')) || (label === 'shorts' && has('no-shorts'))) hide(el);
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

  // Captions stay the way you left them. Going fullscreen makes iOS and
  // YouTube switch subtitles on by themselves: if they were off before, they
  // are switched back off. If you had them on, they stay on. There is no
  // Settings switch for this; YouTube's own CC button is the control.
  var captionsWanted = false;   // the settled state outside fullscreen
  var captionsSeen = false;     // the newest state, not yet settled
  var captionsSeenAt = 0;
  var enforceUntil = 0;         // keep them off until then (a fullscreen change just happened)
  var wasFullscreen = false;
  var fullscreenChoice = null;  // what you picked yourself while in fullscreen

  function inFullscreen() {
    if (document.fullscreenElement || document.webkitFullscreenElement) return true;
    var videos = document.querySelectorAll('video');
    for (var i = 0; i < videos.length; i++) {
      if (videos[i].webkitDisplayingFullscreen) return true;
    }
    return false;
  }

  function captionsShowing() {
    if (document.querySelector('.ytp-subtitles-button[aria-pressed="true"]')) return true;
    var videos = document.querySelectorAll('video');
    for (var i = 0; i < videos.length; i++) {
      try {
        for (var j = 0; j < videos[i].textTracks.length; j++) {
          if (videos[i].textTracks[j].mode === 'showing') return true;
        }
      } catch (e) {}
    }
    return false;
  }

  function captionsOff() {
    document.querySelectorAll('video').forEach(function (v) {
      try {
        for (var i = 0; i < v.textTracks.length; i++) {
          if (v.textTracks[i].mode === 'showing') v.textTracks[i].mode = 'disabled';
        }
      } catch (e) {}
    });
    var cc = document.querySelector('.ytp-subtitles-button[aria-pressed="true"]');
    if (cc) { try { cc.click(); } catch (e) {} }
  }

  function captionsTick() {
    var now = Date.now();
    var full = inFullscreen();
    if (full !== wasFullscreen) {
      // Entering or leaving fullscreen. A choice made by hand in fullscreen is kept on the way out.
      if (!full && fullscreenChoice !== null) captionsWanted = fullscreenChoice;
      fullscreenChoice = null;
      wasFullscreen = full;
      enforceUntil = now + 2500;
      captionsSeenAt = now;
    }
    var showing = captionsShowing();
    if (now < enforceUntil) {
      if (!captionsWanted && showing) captionsOff();
      return;
    }
    if (full) {
      fullscreenChoice = showing;
      return;
    }
    // Outside fullscreen: a state that has held for a second is your choice.
    if (showing !== captionsSeen) { captionsSeen = showing; captionsSeenAt = now; }
    else if (now - captionsSeenAt > 1000) captionsWanted = showing;
  }

  function watchTracks() {
    document.querySelectorAll('video').forEach(function (v) {
      if (v.__siftTracks) return;
      v.__siftTracks = true;
      try {
        v.textTracks.addEventListener('addtrack', captionsTick);
        v.textTracks.addEventListener('change', captionsTick);
      } catch (e) {}
    });
  }

  ['fullscreenchange', 'webkitfullscreenchange', 'webkitbeginfullscreen', 'webkitendfullscreen',
   'webkitpresentationmodechanged'].forEach(function (name) {
    document.addEventListener(name, function () {
      captionsTick();
      [150, 400, 900, 1600, 2300].forEach(function (ms) { setTimeout(captionsTick, ms); });
    }, true);
  });
  setInterval(captionsTick, 500);

  window.__siftWatch(function () { watchTracks(); sweep(); });
})();
