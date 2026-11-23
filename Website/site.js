// Multisway landing page: small progressive enhancements. The page works without this file.
//
// 1. Clips play only while on screen, never on their own when the visitor prefers reduced
//    motion, and get a pause/play button once a clip file has actually loaded.
//    The hero clip autoplays; the feature clips load only when they scroll into view.
// 2. "Watch the tour" links open the promo in a dialog instead of navigating to the MP4.
// 3. The waitlist form explains that it isn't connected yet instead of submitting,
//    until it has an action attribute (see the TODO in index.html).

(() => {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const clips = Array.from(document.querySelectorAll('video[data-clip]'));
  const state = new Map();

  const icons =
    '<svg class="icon-pause" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">' +
    '<rect x="3.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/>' +
    '<rect x="9.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/></svg>' +
    '<svg class="icon-play" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">' +
    '<path d="M5 2.9v10.2c0 .6.7 1 1.2.6l7.4-5.1a.75.75 0 0 0 0-1.2L6.2 2.3c-.5-.4-1.2 0-1.2.6z" fill="currentColor"/></svg>';

  function update(video) {
    const s = state.get(video);
    if (s.wantsPlay && s.visible) {
      video.play().catch(() => {}); // A missing clip file rejects; the poster stays visible.
    } else {
      video.pause();
      if (s.visible && video.preload === 'none') {
        video.preload = 'metadata'; // Learn whether the clip exists, so the play button can appear.
        video.load();
      }
    }
    if (s.button) {
      s.button.dataset.state = s.wantsPlay ? 'playing' : 'paused';
      s.button.setAttribute('aria-label', s.wantsPlay ? 'Pause clip' : 'Play clip');
    }
  }

  function addButton(video) {
    const s = state.get(video);
    if (s.button) return;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'clip-toggle';
    button.innerHTML = icons;
    button.addEventListener('click', () => {
      s.wantsPlay = !s.wantsPlay;
      s.userChose = true;
      update(video);
    });
    video.after(button);
    s.button = button;
    update(video);
  }

  for (const video of clips) {
    state.set(video, { wantsPlay: !reduceMotion.matches, visible: false, userChose: false, button: null });
    if (reduceMotion.matches) {
      video.removeAttribute('autoplay');
      video.pause();
    }
    if (video.readyState >= 1) {
      addButton(video);
    } else {
      video.addEventListener('loadedmetadata', () => addButton(video), { once: true });
    }
  }

  reduceMotion.addEventListener('change', () => {
    for (const video of clips) {
      const s = state.get(video);
      if (!s.userChose) {
        s.wantsPlay = !reduceMotion.matches;
        update(video);
      }
    }
  });

  if ('IntersectionObserver' in window) {
    const observer = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        state.get(entry.target).visible = entry.isIntersecting;
        update(entry.target);
      }
    }, { rootMargin: '200px 0px', threshold: 0 });
    clips.forEach((video) => observer.observe(video));
  } else {
    clips.forEach((video) => {
      state.get(video).visible = true;
      update(video);
    });
  }

  const dialog = document.getElementById('tour-dialog');
  if (dialog && typeof dialog.showModal === 'function') {
    const tour = dialog.querySelector('video');
    document.querySelectorAll('[data-tour]').forEach((link) => {
      link.addEventListener('click', (event) => {
        event.preventDefault();
        dialog.showModal();
        tour.play().catch(() => {}); // Started by the visitor's click; the clip is silent.
      });
    });
    dialog.addEventListener('close', () => tour.pause());
    dialog.addEventListener('click', (event) => {
      if (event.target === dialog) dialog.close(); // A click on the backdrop.
    });
  }

  const form = document.getElementById('waitlist-form');
  if (form && !form.hasAttribute('action')) {
    form.addEventListener('submit', (event) => {
      event.preventDefault();
      form.querySelector('.form-status').textContent =
        'Thanks! The waitlist isn’t connected yet, so nothing was sent. This is a preview of the page.';
    });
  }
})();
