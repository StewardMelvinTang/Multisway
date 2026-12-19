// Multisway landing page: small progressive enhancements. The page works without this file.
//
// 1. Clips play only while on screen, never on their own when the visitor prefers reduced
//    motion, and get a pause/play button once a clip file has actually loaded. They load only
//    when they scroll into view. On a screen that can show more than the small files hold, the
//    clips and the trailer use their 4K files instead (see `sharpen`).
// 2. The trailer gets a large play button and its own controls in place of the browser's: play,
//    a scrubber, the time, sound and full screen. If the player has a data-embed address (see the
//    TODO in index.html), the video is instead swapped for a poster that loads that host's player
//    only on a click, and that player brings its own controls.
// 3. The waitlist form is sent in the background, and the answer shows in the card, so the
//    visitor stays on the page.
// 4. The answers under "Questions" slide open and shut.
// 5. The switch in the footer turns dark mode on or off and remembers the choice.
// 6. The zones behind the title light up under the pointer, and the waitlist card gets a
//    spotlight that follows it.

(() => {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const clips = Array.from(document.querySelectorAll('video[data-clip]'));
  const state = new Map();

  // Posters. The markup names WebP posters sized for a phone: the trailer's 1280 px wide, each
  // clip's 1120. A wide window, or a tablet with a sharp screen, gets the files twice as wide.
  // index.html preloads the trailer poster with this same media query, so keep the two in step.
  const widePosters = window.matchMedia('(min-width: 900px), (min-width: 700px) and (min-resolution: 2dppx)').matches;
  const trailerVideo = document.querySelector('[data-trailer] video');
  if (trailerVideo && widePosters) trailerVideo.setAttribute('poster', 'media/trailer-poster-2560.webp');

  const playPath = 'M5 2.9v10.2c0 .6.7 1 1.2.6l7.4-5.1a.75.75 0 0 0 0-1.2L6.2 2.3c-.5-.4-1.2 0-1.2.6z';
  const icons =
    '<svg class="icon-pause" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">' +
    '<rect x="3.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/>' +
    '<rect x="9.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/></svg>' +
    `<svg class="icon-play" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="${playPath}" fill="currentColor"/></svg>`;
  const bigPlay = `<svg viewBox="0 0 16 16" width="28" height="28" aria-hidden="true"><path d="${playPath}" fill="currentColor"/></svg>`;

  // Light and dark. Each clip is drawn on the page's own background, so it comes in a light and a
  // dark version: <name>-light.mp4 and <name>-dark.mp4, each with its 4K file and poster. The markup
  // names the light ones; this picks the version for the page's theme before a clip first loads, and
  // swaps it in place (same time, still playing) when the theme changes.
  const root = document.documentElement;
  const systemDark = window.matchMedia('(prefers-color-scheme: dark)');
  const isDark = () => (root.dataset.theme ? root.dataset.theme === 'dark' : systemDark.matches);
  function themeClip(video) {
    const name = video.dataset.themed;
    const source = video.querySelector('source');
    if (!name || !source) return;
    const theme = isDark() ? 'dark' : 'light';
    if (video.dataset.shown === theme) return;
    const first = !video.dataset.shown;
    video.dataset.shown = theme;
    const sharp = (source.getAttribute('src') || '').endsWith('-4k.mp4');
    video.dataset.small = `media/${name}-${theme}.mp4`;
    video.dataset.sharp = `media/${name}-${theme}-4k.mp4`;
    video.setAttribute('poster', `media/${name}-${theme}-poster-${widePosters ? 2240 : 1120}.webp`);
    source.setAttribute('src', sharp ? video.dataset.sharp : video.dataset.small);
    if (first || video.readyState === 0) return;
    const at = video.currentTime;
    const playing = !video.paused;
    video.load();
    video.addEventListener('loadedmetadata', () => {
      video.currentTime = at;
      if (playing) video.play().catch(() => {});
    }, { once: true });
  }
  clips.forEach(themeClip);
  const rethemeClips = () => clips.forEach(themeClip);
  systemDark.addEventListener('change', rethemeClips);
  new MutationObserver(rethemeClips).observe(root, { attributes: true, attributeFilter: ['data-theme'] });

  // Sharper files. The markup names files that every browser plays and that suit a phone: the
  // trailer at 1080p and the clips 1440 px wide, in H.264. Each video also names a 4K HEVC file in
  // data-sharp. `sharpen` switches to it when the video is drawn on more pixels than the small
  // file has and the browser says it can decode 4K HEVC smoothly in hardware. Phones (a window
  // under 900 px wide or 600 px tall) and visitors who asked to save data keep the small files. If the 4K file then fails, the video
  // goes back to the small one.
  // It is called just before a video is first played or loaded, never earlier: changing the
  // source needs load(), and load() starts a download even with preload="none".
  const hevc4k = 'video/mp4; codecs="hvc1.2.4.L153.B0"';
  const dpr = () => window.devicePixelRatio || 1;
  let canSharpen = false;
  const sharpAnswer = (async () => {
    try {
      const link = navigator.connection;
      if (link && (link.saveData || /2g$/.test(link.effectiveType || ''))) return;
      if (!window.matchMedia('(min-width: 900px) and (min-height: 600px)').matches) return;
      const info = await navigator.mediaCapabilities.decodingInfo({
        type: 'file',
        video: { contentType: hevc4k, width: 3840, height: 2160, bitrate: 3000000, framerate: 60 },
      });
      canSharpen = Boolean(info.supported && info.smooth && info.powerEfficient);
    } catch {
      canSharpen = false;
    }
  })();
  const sharpened = new WeakSet();
  // `pixels` is how many device pixels wide the video can be shown.
  function sharpen(video, pixels) {
    if (sharpened.has(video)) return;
    sharpened.add(video);
    const source = video.querySelector('source');
    const sharp = video.dataset.sharp;
    if (!canSharpen || !sharp || !source || video.readyState > 0 || video.currentTime > 0) return;
    if (pixels < (Number(video.getAttribute('width')) || 0) * 1.1) return;
    const small = { src: source.getAttribute('src'), type: source.getAttribute('type') };
    const back = () => {
      if (!(source.getAttribute('src') || '').endsWith('-4k.mp4')) return;
      const playing = !video.paused;
      source.setAttribute('src', video.dataset.small || small.src);
      source.setAttribute('type', small.type);
      video.load();
      if (playing) video.play().catch(() => {});
    };
    source.addEventListener('error', back, { once: true });
    video.addEventListener('error', back, { once: true });
    source.setAttribute('src', sharp);
    source.setAttribute('type', hevc4k);
    video.load();
  }

  // The browser picks a clip's file when the page loads, before themeClip runs, and keeps it
  // until load(). themeClip only changes <source> for a clip that hasn't loaded, so pick again
  // here, just before the clip is first played or loaded.
  function pickFile(video) {
    const source = video.querySelector('source');
    if (source && video.readyState === 0 && video.currentSrc && video.currentSrc !== source.src) video.load();
  }

  function update(video) {
    const s = state.get(video);
    if (s.visible) sharpen(video, video.getBoundingClientRect().width * dpr());
    if (s.visible) pickFile(video);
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

  // Watching starts once the browser has said whether it can play the 4K files (a few
  // milliseconds), so a clip never starts loading the small file and then changes its mind.
  sharpAnswer.then(() => {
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
  });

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

    // The time so far counts whole seconds passed; the length is rounded (68.9 s reads 1:09).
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

  // The trailer's chapter tabs, for the video hosted here. A tab jumps to its chapter and plays from
  // there; the current chapter's tab is lit and fills as it plays. Before the first play the source
  // may still change (sharpen() swaps in the 4K file, and its error fallback swaps back), so a jump
  // asked for then is held and made once the file that finally loads knows its length.
  function addChapters(player, video) {
    const strip = player.parentElement.querySelector('.chapters');
    if (!strip) return;
    const tabs = Array.from(strip.querySelectorAll('.chapter'));
    const starts = tabs.map((tab) => Number(tab.dataset.at) || 0);
    const length = () => (Number.isFinite(video.duration) ? video.duration : Number(player.dataset.duration) || 0);
    let current = -1;
    let pending = null;
    let frame = 0;

    function paint() {
      const at = pending ?? video.currentTime;
      let i = 0;
      starts.forEach((from, k) => { if (at + 0.05 >= from) i = k; });
      if (i !== current) {
        current = i;
        tabs.forEach((tab, k) => (k === i ? tab.setAttribute('aria-current', 'true') : tab.removeAttribute('aria-current')));
        // Keep the current tab in view when the strip scrolls (narrow screens), without moving the page.
        const tab = tabs[i];
        const left = tab.offsetLeft - strip.clientWidth / 2 + tab.offsetWidth / 2;
        strip.scrollTo({ left, behavior: reduceMotion.matches ? 'auto' : 'smooth' });
      }
      const end = starts[i + 1] ?? length();
      const share = end > starts[i] ? (at - starts[i]) / (end - starts[i]) : 0;
      tabs[i].style.setProperty('--p', Math.min(1, Math.max(0, share)).toFixed(4));
    }
    function run() {
      paint();
      frame = video.paused || video.ended ? 0 : requestAnimationFrame(run);
    }

    function jump(at) {
      if (video.readyState >= 1) {
        video.currentTime = Math.min(at, Math.max(0, length() - 0.1));
        if (video.paused || video.ended) start();
      } else {
        pending = at;
        start();
      }
      paint();
    }
    video.addEventListener('loadedmetadata', () => {
      if (pending !== null) video.currentTime = pending;
    });
    video.addEventListener('seeked', () => { pending = null; paint(); });
    video.addEventListener('play', () => { if (!frame) run(); });
    for (const name of ['pause', 'ended', 'timeupdate']) video.addEventListener(name, paint);

    tabs.forEach((tab, k) => {
      tab.setAttribute('aria-label', `${tab.textContent.trim()}, from ${Math.floor(starts[k] / 60)}:${String(Math.floor(starts[k] % 60)).padStart(2, '0')}`);
      tab.addEventListener('click', () => jump(starts[k]));
    });
    strip.hidden = false;
    paint();
  }

  // The zone round the trailer lights up and the window settles into it, once, when the trailer
  // first comes into view. Only set up while the trailer is still below the fold, so it never
  // hides something that is already on screen; with Reduce Motion it stays at rest.
  function addSnap(player) {
    const zone = player.closest('.player-wrap');
    if (!zone || reduceMotion.matches || !('IntersectionObserver' in window)) return;
    if (zone.getBoundingClientRect().top < window.innerHeight * 0.85) return;
    zone.dataset.snap = 'ready';
    const watch = new IntersectionObserver((entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return;
      watch.disconnect();
      requestAnimationFrame(() => { zone.dataset.snap = 'done'; });
    }, { threshold: 0.35 });
    watch.observe(zone);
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
      start = () => {
        // The trailer can go full screen, so the screen's width counts, not only the player's.
        sharpen(video, Math.max(video.getBoundingClientRect().width, window.screen.width) * dpr());
        return video.play().catch(() => {});
      };
      button.addEventListener('click', start);
      video.addEventListener('play', () => button.remove(), { once: true });
      video.after(button);
      addControls(player, video, () => start());
      addChapters(player, video);
    }
    addSnap(player);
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
  const themeRow = document.querySelector('.theme-row');
  const themeSwitch = document.querySelector('.theme-switch');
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

  // The beta card: a spotlight under the pointer, and a slight turn towards the pointer (at most 2 degrees).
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

    // Cloudflare Turnstile: the script comes from challenges.cloudflare.com, and only once the
    // visitor starts on the form, so a visit that never touches it loads nothing from elsewhere.
    // worker.js writes the site key into data-sitekey; without one (the local preview) the form
    // goes without a token.
    const siteKey = form.dataset.sitekey || '';
    const slot = form.querySelector('[data-turnstile]');
    let widget = null;
    let loading = null;
    const loadCheck = () => {
      if (!siteKey || !slot) return Promise.resolve(null);
      loading ??= new Promise((resolve) => {
        const script = document.createElement('script');
        script.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
        script.async = true;
        script.addEventListener('load', () => {
          try {
            widget = window.turnstile.render(slot, { sitekey: siteKey, action: 'waitlist', theme: 'auto', appearance: 'interaction-only' });
          } catch {
            widget = null;
          }
          resolve(widget);
        });
        script.addEventListener('error', () => resolve(null));
        document.head.append(script);
      });
      return loading;
    };
    form.addEventListener('focusin', loadCheck, { once: true });
    form.addEventListener('pointerenter', loadCheck, { once: true });

    // The token, once Turnstile has one: it usually does by the time the visitor has typed.
    const tokenFor = async () => {
      if ((await loadCheck()) === null || !window.turnstile) return '';
      for (let i = 0; i < 150; i += 1) {
        const token = window.turnstile.getResponse(widget);
        if (token) return token;
        await new Promise((done) => setTimeout(done, 100));
      }
      return '';
    };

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
        const fields = new FormData(form);
        const token = await tokenFor();
        if (token) fields.set('cf-turnstile-response', token);
        const response = await fetch(form.action, {
          method: 'POST',
          headers: { Accept: 'application/json' },
          body: new URLSearchParams(fields),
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
      // A token works once; a second try needs a fresh one.
      if (!ok && widget !== null && window.turnstile) window.turnstile.reset(widget);
    });
  }
  // The GitHub star count, from this site's own /api/stars (worker.js asks GitHub and keeps the
  // answer for half an hour), so a visitor's browser never contacts GitHub. Without an answer, or
  // below MIN_STARS (a count of 1 or 2 reads as an empty room), the buttons keep their plain label.
  const MIN_STARS = 10;
  const starSlots = document.querySelectorAll('[data-stars]');
  if (starSlots.length && 'fetch' in window) {
    fetch('/api/stars', { headers: { Accept: 'application/json' } })
      .then((response) => (response.ok ? response.json() : null))
      .then((answer) => {
        const stars = answer && answer.stars;
        if (typeof stars !== 'number' || stars < MIN_STARS) return;
        const text = stars < 1000 ? String(stars) : `${(stars / 1000).toFixed(stars < 10000 ? 1 : 0).replace(/\.0$/, '')}k`;
        starSlots.forEach((slot) => {
          slot.textContent = text;
          slot.hidden = false;
          const holder = slot.closest('.gh-button-count');
          if (holder) holder.hidden = false;
        });
      })
      .catch(() => {});
  }
  // The Open source window: its tabs switch like Multisway's own, and Copy puts the commands on
  // the clipboard.
  const oss = document.querySelector('[data-oss]');
  if (oss) {
    const tabs = Array.from(oss.querySelectorAll('[role="tab"]'));
    const choose = (tab, focus) => {
      tabs.forEach((other) => {
        const on = other === tab;
        other.setAttribute('aria-selected', String(on));
        other.tabIndex = on ? 0 : -1;
        document.getElementById(other.getAttribute('aria-controls')).hidden = !on;
      });
      if (focus) tab.focus();
    };
    tabs.forEach((tab, index) => {
      tab.addEventListener('click', () => choose(tab, false));
      tab.addEventListener('keydown', (event) => {
        const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
        if (!step) return;
        event.preventDefault();
        choose(tabs[(index + step + tabs.length) % tabs.length], true);
      });
    });

    // If the clipboard is refused, the commands are selected instead, ready for Command-C.
    const copy = oss.querySelector('[data-copy]');
    if (copy) {
      const selectCommands = () => {
        const range = document.createRange();
        range.selectNodeContents(oss.querySelector('.oss-terminal code'));
        const selection = window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
      };
      copy.addEventListener('click', () => {
        const done = () => {
          copy.dataset.copied = '';
          copy.setAttribute('aria-label', 'Copied');
          clearTimeout(copy.reset);
          copy.reset = setTimeout(() => {
            delete copy.dataset.copied;
            copy.setAttribute('aria-label', 'Copy the commands');
          }, 1600);
        };
        if (navigator.clipboard) navigator.clipboard.writeText(copy.dataset.copy).then(done, selectCommands);
        else selectCommands();
      });
    }
  }
})();
