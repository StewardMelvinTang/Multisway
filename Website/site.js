// Multisway landing page: small progressive enhancements. The page works without this file.
//
// 1. Clips play only while on screen, never on their own when the visitor prefers reduced
//    motion, and get a pause/play button once a clip file has actually loaded. They load only
//    when they scroll into view.
// 2. The trailer gets a large play button and its own controls in place of the browser's: play,
//    a scrubber, the time, sound and full screen. If the player has a data-embed address (see the
//    TODO in index.html), the video is instead swapped for a poster that loads that host's player
//    only on a click, and that player brings its own controls.
// 3. The waitlist form is sent in the background, and the answer shows in the card, so the
//    visitor stays on the page.
// 4. The answers under "Questions" slide open and shut.
// 5. The switch in the footer turns dark mode on or off and remembers the choice.
// 6. The zones behind the title light up under the pointer, and the "Also built in" cards get a
//    spotlight that follows it.

(() => {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const clips = Array.from(document.querySelectorAll('video[data-clip]'));
  const state = new Map();

  const playPath = 'M5 2.9v10.2c0 .6.7 1 1.2.6l7.4-5.1a.75.75 0 0 0 0-1.2L6.2 2.3c-.5-.4-1.2 0-1.2.6z';
  const icons =
    '<svg class="icon-pause" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">' +
    '<rect x="3.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/>' +
    '<rect x="9.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/></svg>' +
    `<svg class="icon-play" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="${playPath}" fill="currentColor"/></svg>`;
  const bigPlay = `<svg viewBox="0 0 16 16" width="28" height="28" aria-hidden="true"><path d="${playPath}" fill="currentColor"/></svg>`;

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
    if (reduceMotion.matches) video.pause();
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

  // The trailer's controls, for the video hosted here. The <video> keeps its `controls` attribute in
  // the HTML and loses it only once this bar is in place, so without this script the browser's
  // controls remain. `play` starts or resumes the video.
  function addControls(player, video, play) {
    const glyph = (cls, body) => `<svg class="${cls}" viewBox="0 0 16 16" aria-hidden="true">${body}</svg>`;
    const speaker = '<path d="M2.4 6.3h2.2l3-2.5v8.4l-3-2.5H2.4z" fill="currentColor"/>';
    const ui = document.createElement('div');
    ui.className = 'pc';
    ui.innerHTML =
      '<div class="pc-spinner" aria-hidden="true"></div>' +
      '<div class="pc-bar" role="group" aria-label="Trailer controls">' +
        '<button type="button" class="pc-btn pc-play" aria-label="Play">' +
          glyph('g-play', `<path d="${playPath}" fill="currentColor"/>`) +
          glyph('g-pause', '<rect x="3.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/><rect x="9.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/>') +
          glyph('g-replay g-line', '<path d="M3.86 4.53A5.4 5.4 0 1 1 2.68 8.94"/><path d="M2.9 2.1v2.8h2.8"/>') +
        '</button>' +
        '<span class="pc-time" aria-hidden="true"><span class="pc-now">0:00</span><span class="pc-total"></span></span>' +
        '<div class="pc-seek">' +
          '<input type="range" class="pc-range" min="0" max="1000" step="1" value="0" aria-label="Seek">' +
          '<span class="pc-tip" aria-hidden="true">0:00</span>' +
        '</div>' +
        '<div class="pc-sound">' +
          '<button type="button" class="pc-btn pc-mute" aria-label="Mute">' +
            glyph('g-sound g-line', speaker + '<path d="M10.2 5.9a3 3 0 0 1 0 4.2M12 4.2a5.4 5.4 0 0 1 0 7.6"/>') +
            glyph('g-muted g-line', speaker + '<path d="M10.6 6.3l3.2 3.4M13.8 6.3l-3.2 3.4"/>') +
          '</button>' +
          '<input type="range" class="pc-range pc-volume" min="0" max="100" step="5" value="100" aria-label="Volume">' +
        '</div>' +
        '<button type="button" class="pc-btn pc-full" aria-label="Full screen">' +
          glyph('g-full g-line', '<path d="M2.6 6V3.4a.8.8 0 0 1 .8-.8H6M10 2.6h2.6a.8.8 0 0 1 .8.8V6M13.4 10v2.6a.8.8 0 0 1-.8.8H10M6 13.4H3.4a.8.8 0 0 1-.8-.8V10"/>') +
          glyph('g-small g-line', '<path d="M6 2.6v2.6a.8.8 0 0 1-.8.8H2.6M13.4 6h-2.6a.8.8 0 0 1-.8-.8V2.6M10 13.4v-2.6a.8.8 0 0 1 .8-.8h2.6M2.6 10h2.6a.8.8 0 0 1 .8.8v2.6"/>') +
        '</button>' +
      '</div>';

    const bar = ui.querySelector('.pc-bar');
    const playButton = ui.querySelector('.pc-play');
    const now = ui.querySelector('.pc-now');
    const total = ui.querySelector('.pc-total');
    const seekBox = ui.querySelector('.pc-seek');
    const seek = seekBox.querySelector('input');
    const tip = ui.querySelector('.pc-tip');
    const muteButton = ui.querySelector('.pc-mute');
    const volume = ui.querySelector('.pc-volume');
    const fullButton = ui.querySelector('.pc-full');

    // The time so far counts whole seconds passed; the length is rounded (56.9 s reads 0:57).
    const clock = (seconds, round = Math.floor) => {
      const s = Math.max(0, round(seconds + 0.001));
      return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
    };
    // The length is unknown until the file's first bytes arrive; data-duration fills in until then.
    const length = () => (Number.isFinite(video.duration) ? video.duration : Number(player.dataset.duration) || 0);

    let dragging = false; // The scrubber is being moved: don't pull it back to the playing time.
    let frame = 0;
    let shownClock = '';

    function paint() {
      const d = length();
      const at = dragging ? (seek.value / 1000) * d : video.currentTime;
      if (!dragging) seek.value = d ? Math.round((at / d) * 1000) : 0;
      seek.style.setProperty('--p', d ? Math.min(1, at / d).toFixed(4) : '0');
      let loaded = 0;
      for (let i = 0; i < video.buffered.length; i += 1) {
        if (video.buffered.start(i) <= at + 0.25) loaded = Math.max(loaded, video.buffered.end(i));
      }
      seek.style.setProperty('--l', d ? Math.min(1, loaded / d).toFixed(4) : '0');
      const text = video.ended ? clock(d, Math.round) : clock(at);
      if (text !== shownClock) {
        shownClock = text;
        now.textContent = text;
        total.textContent = d ? ` / ${clock(d, Math.round)}` : '';
        seek.setAttribute('aria-valuetext', d ? `${text} of ${clock(d, Math.round)}` : text);
      }
    }
    // Every frame while it plays: `timeupdate` alone comes a few times a second and looks steppy.
    function run() {
      paint();
      frame = video.paused || video.ended ? 0 : requestAnimationFrame(run);
    }

    // Showing and hiding the bar.
    let idleTimer = 0;
    // Keyboard focus in the bar keeps it up; focus left behind by a mouse click does not.
    const mayHide = () =>
      !video.paused && !video.ended && !dragging && !bar.matches(':hover') && !bar.querySelector(':focus-visible');
    function show(wait = 2400) {
      player.dataset.ui = 'shown';
      clearTimeout(idleTimer);
      if (!video.paused && !video.ended) {
        idleTimer = setTimeout(() => {
          if (mayHide()) player.dataset.ui = 'hidden';
          else show();
        }, wait);
      }
    }

    function sync() {
      const state = video.ended ? 'ended' : video.paused ? (player.dataset.state === 'idle' ? 'idle' : 'paused') : 'playing';
      player.dataset.state = state;
      playButton.setAttribute('aria-label', state === 'playing' ? 'Pause' : state === 'ended' ? 'Play again' : 'Play');
      if (state === 'playing' && !frame) run();
      paint();
      show();
    }

    const toggle = () => {
      if (video.paused || video.ended) play();
      else video.pause();
    };
    // A host that ignores Range requests gives a video that can't be seeked: asking anyway would
    // send it back to the start, so such a seek is dropped and the scrubber returns to its place.
    const seekTo = (seconds) => {
      if (!Number.isFinite(video.duration)) return;
      const to = Math.min(Math.max(0, seconds), video.duration);
      let reachable = false;
      for (let i = 0; i < video.seekable.length; i += 1) {
        if (to >= video.seekable.start(i) - 0.05 && to <= video.seekable.end(i) + 0.05) reachable = true;
      }
      if (reachable) video.currentTime = to;
      paint();
    };
    const setVolume = (level) => {
      const v = Math.min(1, Math.max(0, level));
      video.volume = v;
      video.muted = v === 0;
    };
    // The arrow keys: up while muted brings the sound back, down while muted changes nothing.
    const nudgeVolume = (step) => {
      if (!video.muted) setVolume(video.volume + step);
      else if (step > 0) {
        if (video.volume === 0) video.volume = 0.1;
        video.muted = false;
      }
    };
    const toggleMute = () => {
      if (video.muted && video.volume === 0) video.volume = 0.5;
      video.muted = !video.muted;
    };
    function syncSound() {
      const silent = video.muted || video.volume === 0;
      player.toggleAttribute('data-muted', silent);
      muteButton.setAttribute('aria-label', silent ? 'Unmute' : 'Mute');
      const level = silent ? 0 : video.volume;
      volume.value = Math.round(level * 100);
      volume.style.setProperty('--p', level.toFixed(2));
      volume.setAttribute('aria-valuetext', `${Math.round(level * 100)}%`);
    }

    // Full screen: the whole player where the browser allows it, so this bar comes along; on an
    // iPhone only the video itself can go full screen, with the system's controls.
    const fullElement = () => document.fullscreenElement || document.webkitFullscreenElement || null;
    const enterFull = player.requestFullscreen || player.webkitRequestFullscreen;
    const toggleFull = () => {
      if (fullElement()) {
        (document.exitFullscreen || document.webkitExitFullscreen).call(document);
      } else if (enterFull) {
        const asked = enterFull.call(player);
        if (asked && asked.catch) asked.catch(() => {});
      } else if (video.webkitEnterFullscreen) {
        video.webkitEnterFullscreen();
      }
    };
    function syncFull() {
      const full = fullElement() === player;
      player.toggleAttribute('data-full', full);
      fullButton.setAttribute('aria-label', full ? 'Exit full screen' : 'Full screen');
      show();
    }
    if (!enterFull && !video.webkitEnterFullscreen) fullButton.hidden = true;

    playButton.addEventListener('click', toggle);
    muteButton.addEventListener('click', toggleMute);
    fullButton.addEventListener('click', toggleFull);
    volume.addEventListener('input', () => setVolume(volume.value / 100));

    seek.addEventListener('input', () => {
      dragging = true;
      seekTo((seek.value / 1000) * length());
    });
    // `change` ends a drag, but it doesn't come when the thumb is let go where it started, or
    // after a cancelled touch, so letting go and losing focus end it too.
    const endDrag = () => {
      if (!dragging) return;
      dragging = false;
      paint();
      show();
    };
    for (const name of ['change', 'pointerup', 'pointercancel', 'blur']) seek.addEventListener(name, endDrag);
    seekBox.addEventListener('pointermove', (event) => {
      const box = seek.getBoundingClientRect();
      const share = Math.min(1, Math.max(0, (event.clientX - box.left - 7) / Math.max(1, box.width - 14)));
      tip.textContent = clock(share * length());
      tip.style.left = `${7 + share * (box.width - 14)}px`;
    });

    // A click on the picture plays or pauses, and a double click goes full screen. On a touch
    // screen the first tap only brings the bar back.
    let lastPointer = 'mouse';
    ui.addEventListener('pointerdown', (event) => { lastPointer = event.pointerType || 'mouse'; });
    ui.addEventListener('click', (event) => {
      if (event.target !== ui) return;
      player.focus({ preventScroll: true });
      if (lastPointer === 'touch' && player.dataset.ui === 'hidden') show();
      else toggle();
    });
    ui.addEventListener('dblclick', (event) => {
      if (event.target === ui && lastPointer !== 'touch') toggleFull();
    });

    player.addEventListener('pointermove', () => show());
    player.addEventListener('pointerleave', (event) => {
      if (event.pointerType === 'mouse') show(700);
    });
    player.addEventListener('focusin', () => show());

    // Keys, while focus is in the player: Space or K play and pause, the arrows seek and set the
    // volume, M mutes, F is full screen. Space on a button is left alone: it already clicks it.
    player.addEventListener('keydown', (event) => {
      if (event.metaKey || event.ctrlKey || event.altKey) return;
      const key = event.key.toLowerCase();
      const onButton = event.target instanceof HTMLButtonElement;
      const onVolume = event.target === volume;
      if (key === 'k' || (key === ' ' && !onButton)) toggle();
      else if (key === 'm') toggleMute();
      else if (key === 'f') toggleFull();
      else if (key === 'arrowleft' && !onVolume) seekTo(video.currentTime - 5);
      else if (key === 'arrowright' && !onVolume) seekTo(video.currentTime + 5);
      else if (key === 'arrowup' && !onVolume) nudgeVolume(0.1);
      else if (key === 'arrowdown' && !onVolume) nudgeVolume(-0.1);
      else if (key === 'home' && !onVolume) seekTo(0);
      else if (key === 'end' && !onVolume) seekTo(video.duration);
      else return;
      event.preventDefault();
      show();
    });

    for (const name of ['play', 'pause', 'ended', 'seeked', 'loadedmetadata', 'durationchange']) {
      video.addEventListener(name, sync);
    }
    video.addEventListener('timeupdate', paint);
    video.addEventListener('progress', paint);
    video.addEventListener('volumechange', syncSound);
    video.addEventListener('waiting', () => player.setAttribute('data-waiting', ''));
    for (const name of ['playing', 'canplay', 'pause', 'ended', 'seeked']) {
      video.addEventListener(name, () => player.removeAttribute('data-waiting'));
    }
    document.addEventListener('fullscreenchange', syncFull);
    document.addEventListener('webkitfullscreenchange', syncFull);

    // The first play is started by the large button, which then goes away, or by the link in the
    // hero. Either way focus would be left outside the player and Space would scroll the page, so
    // it moves into the player (without scrolling) and the keys work from the start.
    video.addEventListener('play', () => {
      if (!player.contains(document.activeElement)) player.focus({ preventScroll: true });
    }, { once: true });

    player.tabIndex = -1;
    player.dataset.state = video.paused ? 'idle' : 'playing';
    video.after(ui);
    video.controls = false;
    syncSound();
    sync();
  }

  // The trailer. `start` plays it, wherever it is hosted.
  const player = document.querySelector('[data-trailer]');
  let start = null;
  if (player) {
    const video = player.querySelector('video');
    const embed = (player.dataset.embed || '').trim();
    if (embed) {
      // Hosted elsewhere: show the poster, and load the host's player only when asked to.
      const facade = document.createElement('button');
      facade.type = 'button';
      facade.className = 'player-facade';
      facade.setAttribute('aria-label', 'Play the trailer');
      if (video && video.poster) facade.style.backgroundImage = `url("${video.poster}")`;
      facade.innerHTML = `<span class="player-play">${bigPlay}</span>`;
      start = () => {
        if (!facade.isConnected) return;
        const frame = document.createElement('iframe');
        frame.src = embed + (embed.includes('?') ? '&' : '?') + 'autoplay=1';
        frame.title = 'Multisway trailer';
        frame.allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen';
        facade.replaceWith(frame);
      };
      facade.addEventListener('click', start);
      if (video) video.replaceWith(facade);
      else player.prepend(facade);
      // Say where it plays from, in one small line under the player: the host may set cookies
      // once its player loads.
      let host = '';
      try { host = new URL(embed, location.href).hostname.replace(/^www\./, ''); } catch { host = ''; }
      if (host) {
        const note = document.createElement('p');
        note.className = 'player-note';
        note.append(`Plays from ${host}, which may set cookies.`);
        const watch = (player.dataset.watch || '').trim();
        if (watch) {
          const link = document.createElement('a');
          link.href = watch;
          link.textContent = 'Open it there';
          note.append(' ', link, '.');
        }
        (player.closest('.player-wrap') || player).after(note);
      }
    } else if (video) {
      // Hosted here: a large play button over the poster until the video first plays, and the
      // page's own controls from then on.
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'player-play';
      button.setAttribute('aria-label', 'Play the trailer');
      button.innerHTML = bigPlay;
      start = () => video.play().catch(() => {});
      button.addEventListener('click', start);
      video.addEventListener('play', () => button.remove(), { once: true });
      video.after(button);
      addControls(player, video, () => start());
    }
  }

  // "Watch the trailer" scrolls to it and starts it (the click allows sound).
  document.querySelectorAll('[data-play-trailer]').forEach((link) => {
    link.addEventListener('click', (event) => {
      if (!player || !start) return;
      event.preventDefault();
      player.scrollIntoView({ behavior: reduceMotion.matches ? 'auto' : 'smooth', block: 'center' });
      start();
    });
  });

  // Questions: slide an answer open or shut. `open` stays set until an answer has finished
  // closing, so .is-closing tells the stylesheet to turn the arrow back at once. With Reduce
  // Motion, or without this script, the <details> open and close on their own.
  document.querySelectorAll('.faq details').forEach((item) => {
    const summary = item.querySelector('summary');
    const answer = item.querySelector('.faq-answer');
    if (!summary || !answer || !answer.animate) return;
    let run = null;
    summary.addEventListener('click', (event) => {
      if (reduceMotion.matches) return;
      event.preventDefault();
      const closing = item.open && !item.classList.contains('is-closing');
      // Start from where the answer is now, which is part-way if this click interrupts a slide.
      const from = item.open ? answer.getBoundingClientRect().height : 0;
      const fromOpacity = item.open ? Number(getComputedStyle(answer).opacity) : 0;
      if (run) run.cancel();
      item.open = true;
      item.classList.toggle('is-closing', closing);
      const full = answer.scrollHeight;
      const to = closing ? 0 : full;
      const share = full ? Math.abs(to - from) / full : 1;
      const slide = answer.animate(
        { height: [`${from}px`, `${to}px`], opacity: [fromOpacity, closing ? 0 : 1] },
        { duration: 140 + 180 * share, easing: 'cubic-bezier(0.2, 0, 0, 1)', fill: 'forwards' }
      );
      run = slide;
      slide.onfinish = () => {
        if (closing) {
          item.open = false;
          item.classList.remove('is-closing');
        }
        slide.cancel(); // Back to the stylesheet's own height, so the answer reflows with the page.
        if (run === slide) run = null;
      };
    });
  });

  // Light or dark. Until the visitor uses the switch, the page follows the system; afterwards it
  // keeps their choice (the small script in the page's head applies it before the first paint).
  const root = document.documentElement;
  const themeRow = document.querySelector('.theme-row');
  const themeSwitch = document.querySelector('.theme-switch');
  const systemDark = window.matchMedia('(prefers-color-scheme: dark)');
  const isDark = () => (root.dataset.theme ? root.dataset.theme === 'dark' : systemDark.matches);
  if (themeRow && themeSwitch) {
    const showTheme = () => themeSwitch.setAttribute('aria-checked', String(isDark()));
    themeSwitch.addEventListener('click', () => {
      const next = isDark() ? 'light' : 'dark';
      root.dataset.theme = next;
      try { localStorage.setItem('theme', next); } catch { /* Private browsing: the choice lasts for this visit. */ }
      showTheme();
    });
    systemDark.addEventListener('change', showTheme);
    themeRow.hidden = false;
    showTheme();
  }

  // The zones behind the title. A canvas over the drawn grid: the zone under the pointer lights
  // up and fades, leaving a short trail. Nothing is drawn while the pointer is still, and not at
  // all on a touch screen or with Reduce Motion.
  const hero = document.querySelector('.hero');
  const grid = document.querySelector('.hero-grid');
  if (hero && grid && window.matchMedia('(hover: hover)').matches && !reduceMotion.matches) {
    const canvas = document.createElement('canvas');
    const ctx = canvas.getContext('2d');
    grid.append(canvas);
    const lit = new Map(); // "column,row" -> brightness, 1 down to 0
    let size = { w: 0, h: 0, cell: 64, ratio: 1 };
    let drawing = 0;
    let last = 0;

    const measure = () => {
      const box = grid.getBoundingClientRect();
      const ratio = Math.min(window.devicePixelRatio || 1, 2);
      size = { w: box.width, h: box.height, cell: parseFloat(getComputedStyle(grid).getPropertyValue('--cell')) || 64, ratio };
      canvas.width = Math.round(box.width * ratio);
      canvas.height = Math.round(box.height * ratio);
    };
    // The drawn lines are centred on the page, so column 0 starts half a cell left of centre.
    const columnAt = (x) => Math.floor((x - size.w / 2) / size.cell + 0.5);

    const draw = (time) => {
      const passed = Math.min(64, time - last);
      last = time;
      const colour = getComputedStyle(root).getPropertyValue('--grid-lit').trim() || '106, 155, 242';
      ctx.setTransform(size.ratio, 0, 0, size.ratio, 0, 0);
      ctx.clearRect(0, 0, size.w, size.h);
      for (const [key, level] of lit) {
        const [column, row] = key.split(',').map(Number);
        const x = size.w / 2 + (column - 0.5) * size.cell;
        const y = row * size.cell;
        ctx.fillStyle = `rgba(${colour}, ${(0.15 * level).toFixed(3)})`;
        ctx.strokeStyle = `rgba(${colour}, ${(0.525 * level).toFixed(3)})`;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        if (ctx.roundRect) ctx.roundRect(x + 3, y + 3, size.cell - 5, size.cell - 5, 9);
        else ctx.rect(x + 3, y + 3, size.cell - 5, size.cell - 5);
        ctx.fill();
        ctx.stroke();
        const next = level - passed / 900;
        if (next <= 0) lit.delete(key);
        else lit.set(key, next);
      }
      drawing = lit.size ? requestAnimationFrame(draw) : 0;
    };

    hero.addEventListener('pointermove', (event) => {
      if (event.pointerType !== 'mouse') return;
      if (!size.w) measure();
      const box = grid.getBoundingClientRect();
      const key = `${columnAt(event.clientX - box.left)},${Math.floor((event.clientY - box.top) / size.cell)}`;
      lit.set(key, 1);
      if (!drawing) {
        last = performance.now();
        drawing = requestAnimationFrame(draw);
      }
    });
    window.addEventListener('resize', measure);
  }

  // The spotlight on the "Also built in" cards: tell each card where the pointer is over it.
  document.querySelectorAll('.mini').forEach((card) => {
    card.addEventListener('pointermove', (event) => {
      const box = card.getBoundingClientRect();
      card.style.setProperty('--mx', `${event.clientX - box.left}px`);
      card.style.setProperty('--my', `${event.clientY - box.top}px`);
    });
  });

  // The beta card: the same spotlight, and a slight turn towards the pointer (at most 2 degrees).
  // Not on a touch screen or with Reduce Motion.
  const betaCard = document.querySelector('.waitlist');
  if (betaCard && window.matchMedia('(hover: hover)').matches && !reduceMotion.matches) {
    const stage = betaCard.parentElement;
    stage.addEventListener('pointermove', (event) => {
      if (event.pointerType !== 'mouse') return;
      const box = stage.getBoundingClientRect();
      const x = (event.clientX - box.left) / box.width - 0.5;
      const y = (event.clientY - box.top) / box.height - 0.5;
      betaCard.classList.add('is-tilting');
      betaCard.style.setProperty('--ry', `${(x * 4).toFixed(2)}deg`);
      betaCard.style.setProperty('--rx', `${(-y * 4).toFixed(2)}deg`);
      betaCard.style.setProperty('--mx', `${event.clientX - box.left}px`);
      betaCard.style.setProperty('--my', `${event.clientY - box.top}px`);
    });
    stage.addEventListener('pointerleave', () => {
      betaCard.classList.remove('is-tilting');
      betaCard.style.setProperty('--rx', '0deg');
      betaCard.style.setProperty('--ry', '0deg');
    });
  }

  // The name in the bar: a click makes its icon hop. Removing the class and reading a size first
  // lets a second click start the hop again from the beginning.
  document.querySelectorAll('.site-header .brand').forEach((brand) => {
    brand.addEventListener('click', () => {
      brand.classList.remove('is-bouncing');
      void brand.offsetWidth;
      brand.classList.add('is-bouncing');
    });
    brand.addEventListener('animationend', () => brand.classList.remove('is-bouncing'));
  });

  // The waitlist: send the form in the background and show the answer in the card. If the request
  // can't be made at all, the message says so and the form stays usable.
  const form = document.getElementById('waitlist-form');
  if (form && window.fetch) {
    const status = form.querySelector('.form-status');
    const button = form.querySelector('button[type="submit"]');
    const label = button.textContent;
    const failed = 'That didn’t go through. Please try again in a moment.';

    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      if (form.dataset.state === 'sending') return;
      form.dataset.state = 'sending';
      button.disabled = true;
      button.textContent = 'Joining…';
      status.textContent = '';

      let ok = false;
      let message = failed;
      try {
        const response = await fetch(form.action, {
          method: 'POST',
          headers: { Accept: 'application/json' },
          body: new URLSearchParams(new FormData(form)),
        });
        const answer = await response.json();
        ok = response.ok && answer.ok === true;
        if (answer.message) message = answer.message;
      } catch {
        // Offline, or the answer wasn't JSON: keep the general message.
      }

      button.disabled = false;
      button.textContent = label;
      form.dataset.state = ok ? 'joined' : 'error';
      status.textContent = message;
    });
  }
})();
