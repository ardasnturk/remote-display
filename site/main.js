// Language, theme, latest version, copy buttons, the hero scene and the motion shared by the page.
(function () {
  'use strict';

  // ---- Configuration -------------------------------------------------------
  // Public repository with the code, the release DMGs and the Homebrew cask.
  var REPO = window.PH_REPO;
  // --------------------------------------------------------------------------

  var RELEASES_URL = 'https://github.com/' + REPO + '/releases';
  var calm = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var keyPrefix = window.PH_SITE + '-';

  var store = {
    get: function (k) { try { return localStorage.getItem(keyPrefix + k); } catch (e) { return null; } },
    set: function (k, v) { try { localStorage.setItem(keyPrefix + k, v); } catch (e) {} }
  };

  // ---- Language ------------------------------------------------------------
  // English lives in the HTML; the other languages in i18n/<lang>.js.
  var en = { 'dl.mac.version': 'Latest: {v}', 'copied': 'Copied' };
  var lang = 'en';
  var select = document.getElementById('lang-select');

  document.querySelectorAll('[data-i18n]').forEach(function (el) {
    en[el.getAttribute('data-i18n')] = el.innerHTML;
  });
  document.querySelectorAll('[data-i18n-attr]').forEach(function (el) {
    el.getAttribute('data-i18n-attr').split(';').forEach(function (pair) {
      var p = pair.split(':');
      en[p[1]] = el.getAttribute(p[0]);
    });
  });
  en['meta.title'] = document.title;
  en['meta.description'] = document.querySelector('meta[name="description"]').content;

  function t(key) {
    var dict = lang === 'en' ? en : (window.PH_STRINGS[lang] || {});
    return dict[key] != null ? dict[key] : en[key];
  }

  // Wraps the words of the headline so they can rise in one after the other.
  // CJK headlines have no spaces, so they rise as one piece per text run.
  function splitWords(el) {
    var i = 0;
    function wrap(node) {
      Array.prototype.slice.call(node.childNodes).forEach(function (child) {
        if (child.nodeType === 1) { if (child.tagName !== 'WBR' && child.tagName !== 'BR') wrap(child); return; }
        if (child.nodeType !== 3) return;
        var frag = document.createDocumentFragment();
        child.textContent.split(/(\s+)/).forEach(function (part) {
          if (!part) return;
          if (/^\s+$/.test(part)) { frag.appendChild(document.createTextNode(' ')); return; }
          var span = document.createElement('span');
          span.className = 'word';
          span.style.setProperty('--i', i++);
          span.textContent = part;
          frag.appendChild(span);
        });
        node.replaceChild(frag, child);
      });
    }
    wrap(el);
  }

  function applyLang(next) {
    lang = window.PH_STRINGS[next] || next === 'en' ? next : 'en';
    document.documentElement.lang = lang;
    select.value = lang;
    document.querySelectorAll('[data-i18n]').forEach(function (el) {
      el.innerHTML = t(el.getAttribute('data-i18n'));
      if (el.hasAttribute('data-split')) splitWords(el);
    });
    document.querySelectorAll('[data-i18n-attr]').forEach(function (el) {
      el.getAttribute('data-i18n-attr').split(';').forEach(function (pair) {
        var p = pair.split(':');
        el.setAttribute(p[0], t(p[1]));
      });
    });
    document.title = t('meta.title');
    document.querySelector('meta[name="description"]').content = t('meta.description');
    renderVersion();
  }

  // Other languages load on demand; the first one was chosen in <head>.
  function loadLang(next, done) {
    if (next === 'en' || window.PH_STRINGS[next]) { done(); return; }
    var script = document.createElement('script');
    script.src = 'i18n/' + next + '.js';
    script.onload = done;
    document.head.appendChild(script);
  }

  select.addEventListener('change', function () {
    var next = select.value;
    store.set('lang', next);
    // Keep a ?lang= in the address bar in step, so reloads and shared links match.
    var url = new URL(location.href);
    if (url.searchParams.has('lang')) { url.searchParams.set('lang', next); history.replaceState(null, '', url); }
    loadLang(next, function () { applyLang(next); });
  });

  // ---- Theme ---------------------------------------------------------------
  // Navy is the default whatever the system prefers; light is a saved choice.
  var root = document.documentElement;
  document.getElementById('theme-toggle').addEventListener('click', function () {
    if (root.dataset.theme === 'light') { delete root.dataset.theme; store.set('theme', ''); }
    else { root.dataset.theme = 'light'; store.set('theme', 'light'); }
  });

  // ---- Latest version ------------------------------------------------------
  // The button always opens the latest release; the label shows its version once GitHub answers.
  var latestVersion = null;
  function renderVersion() {
    var el = document.getElementById('dmg-version');
    el.textContent = latestVersion ? t('dl.mac.version').replace('{v}', latestVersion) : '';
  }
  if (window.fetch) {
    fetch('https://api.github.com/repos/' + REPO + '/releases/latest', { headers: { Accept: 'application/vnd.github+json' } })
      .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
      .then(function (rel) {
        latestVersion = (rel.tag_name || '').replace(/^v/, '') || null;
        renderVersion();
      })
      .catch(function () { /* no label, the link still works */ });
  }

  // ---- TestFlight QR -------------------------------------------------------
  // The link next to it stays the way to join on the device itself.
  var qrBox = document.getElementById('tf-qr');
  if (qrBox && window.QRCode) {
    new window.QRCode(qrBox, {
      text: qrBox.getAttribute('data-url'), width: 256, height: 256,
      colorDark: '#0b1220', colorLight: '#ffffff', correctLevel: window.QRCode.CorrectLevel.M
    });
    // The library adds a title tooltip; the container already has an aria-label.
    qrBox.removeAttribute('title');
    var qrImg = qrBox.querySelector('img');
    if (qrImg) qrImg.alt = '';
  } else if (qrBox) {
    qrBox.hidden = true;
  }

  // ---- Copy buttons --------------------------------------------------------
  document.querySelectorAll('[data-copy]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var text = document.getElementById(btn.getAttribute('data-copy')).textContent;
      var done = function () {
        btn.textContent = t('copied');
        setTimeout(function () { btn.textContent = t('copy'); }, 1600);
      };
      if (navigator.clipboard) navigator.clipboard.writeText(text).then(done, function () {});
    });
  });

  applyLang(window.PH_LANG);

  // ---- Reveal on scroll ----------------------------------------------------
  var reveals = document.querySelectorAll('.rv');
  if ('IntersectionObserver' in window && !calm) {
    var revealer = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (!e.isIntersecting) return;
        e.target.classList.add('in');
        revealer.unobserve(e.target);
      });
    }, { rootMargin: '0px 0px -8% 0px', threshold: .08 });
    reveals.forEach(function (el) {
      // Neighbours in a row arrive one after the other.
      var siblings = Array.prototype.filter.call(el.parentNode.children, function (c) { return c.classList.contains('rv'); });
      el.style.setProperty('--rd', Math.min(siblings.indexOf(el), 5) * 70 + 'ms');
      revealer.observe(el);
    });
  } else {
    reveals.forEach(function (el) { el.classList.add('in'); });
  }

  // ---- Scroll: progress bar, nav, setup line -------------------------------
  var nav = document.querySelector('.nav');
  var bar = document.getElementById('progress');
  var steps = document.getElementById('steps');
  var ticking = false;

  function onScroll() {
    ticking = false;
    var y = window.scrollY;
    var vh = window.innerHeight;
    var max = document.documentElement.scrollHeight - vh;
    bar.style.transform = 'scaleX(' + (max > 0 ? y / max : 0) + ')';
    nav.classList.toggle('scrolled', y > 24);
    var box = steps.getBoundingClientRect();
    var p = Math.min(1, Math.max(0, (vh * .85 - box.top) / (vh * .5)));
    steps.style.setProperty('--p', calm ? 1 : p);
  }
  function requestScroll() {
    if (ticking) return;
    ticking = true;
    requestAnimationFrame(onScroll);
  }
  window.addEventListener('scroll', requestScroll, { passive: true });
  window.addEventListener('resize', requestScroll);
  onScroll();

  // ---- Hero scene: overview, tap, a window full screen, ⌘2, the next window ----
  var stage = document.getElementById('stage');
  if (calm) {
    stage.classList.add('s-w1');
  } else {
    var scene = [
      [2600, ''],
      [650, 'tapping'],
      [3400, 's-w1'],
      [1100, 's-w1 toast'],
      [3400, 's-w2'],
      [900, '']
    ];
    var at = 0;
    var timer = null;
    var play = function () {
      var step = scene[at];
      stage.className = 'stage' + (step[1] ? ' ' + step[1] : '');
      at = (at + 1) % scene.length;
      timer = setTimeout(tick, step[0]);
    };
    // Pauses while the hero is off screen or the tab is hidden.
    var tick = function () {
      timer = null;
      var r = stage.getBoundingClientRect();
      if (document.hidden || r.bottom < 0 || r.top > window.innerHeight) { timer = setTimeout(tick, 800); return; }
      play();
    };
    play();

    // The devices lean towards the pointer.
    if (window.matchMedia('(hover: hover)').matches) {
      document.querySelector('.hero').addEventListener('pointermove', function (e) {
        var r = stage.getBoundingClientRect();
        var x = (e.clientX - r.left) / r.width - .5;
        var y = (e.clientY - r.top) / r.height - .5;
        stage.style.setProperty('--ry', (-6 + x * 7).toFixed(2) + 'deg');
        stage.style.setProperty('--rx', (3 - y * 5).toFixed(2) + 'deg');
      });
    }
  }

  // ---- Spotlight on the tiles ----------------------------------------------
  document.querySelectorAll('[data-spot]').forEach(function (el) {
    el.addEventListener('pointermove', function (e) {
      var r = el.getBoundingClientRect();
      el.style.setProperty('--x', e.clientX - r.left + 'px');
      el.style.setProperty('--y', e.clientY - r.top + 'px');
    });
  });
})();
