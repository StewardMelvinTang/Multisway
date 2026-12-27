// Multisway landing page: small progressive enhancements. The page works without this file.
//
// 1. Clips play only while on screen, never on their own when the visitor prefers reduced
//    motion, and get a pause/play button once a clip file has actually loaded. They load only
//    when they scroll into view. On a screen that can show more than the small files hold, the
//    clips and the trailer use their sharper files instead (see `sharpen`).
// 2. The trailer gets a large play button and its own controls in place of the browser's: play,
//    a scrubber, the time, sound and full screen. If the player has a data-embed address (see the
//    comment there in index.html), the video is instead swapped for a poster that loads that host's
//    player only on a click, and that player brings its own controls.
// 3. The answers under "Questions" slide open and shut.
// 4. The switch in the footer turns dark mode on or off and remembers the choice.
// 5. The title is a drawn window layout: its tabs work, and the cells of the grid behind it light
//    up under the pointer.
// 6. The header's tabs mark the section in view, the keycaps go down with the visitor's own keys,
//    and a click on the download button opens a window with what to do next.

(() => {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const clips = Array.from(document.querySelectorAll('video[data-clip]'));
  const state = new Map();

  // The trailer's poster. The markup names the one for a phone; a wide window, or a tablet with a sharp
  // screen, gets the one twice as wide. index.html preloads it with this same media query, so keep
  // the two in step. (The clips' stills are <picture> elements: there the browser does this itself.)
  const trailer = document.querySelector('[data-trailer] video');
  if (trailer && window.matchMedia('(min-width: 900px), (min-width: 700px) and (min-resolution: 2dppx)').matches) {
    trailer.poster = trailer.poster.replace('-1280.', '-2560.');
  }

  const playPath = 'M5 2.9v10.2c0 .6.7 1 1.2.6l7.4-5.1a.75.75 0 0 0 0-1.2L6.2 2.3c-.5-.4-1.2 0-1.2.6z';
  const icons =
    '<svg class="icon-pause" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">' +
    '<rect x="3.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/>' +
    '<rect x="9.5" y="2.5" width="3" height="11" rx="1" fill="currentColor"/></svg>' +
    `<svg class="icon-play" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="${playPath}" fill="currentColor"/></svg>`;
  const bigPlay = `<svg viewBox="0 0 16 16" width="28" height="28" aria-hidden="true"><path d="${playPath}" fill="currentColor"/></svg>`;

  // Sharper files. The markup names files that every browser plays and that suit a phone: the
  // trailer at 1080p and the clips 1440 px wide, in H.264. Each video also names a sharper HEVC file
  // in data-sharp: the clips 2400 px wide, the trailer 2560. `sharpen` switches to it when the video
  // is drawn on more pixels than the small file has and the browser says it can
  // decode 4K HEVC smoothly in hardware. Phones (a window under 900 px wide or 600 px tall) and
  // visitors who asked to save data keep the small files. If the sharp file then fails, or a clip's
  // comes too slowly, the video goes back to the small one.
  // It is called just before a video is first played or loaded, never earlier: changing the
  // source needs load(), and load() starts a download even with preload="none".
  const hevc = 'video/mp4; codecs="hvc1.2.4.L153.B0"';
  const dpr = () => window.devicePixelRatio || 1;
  let canSharpen = false;
  const sharpAnswer = (async () => {
    try {
      const link = navigator.connection;
      if (link && (link.saveData || /2g$/.test(link.effectiveType || ''))) return;
      if (!window.matchMedia('(min-width: 900px) and (min-height: 600px)').matches) return;
      const info = await navigator.mediaCapabilities.decodingInfo({
        type: 'file',
        video: { contentType: hevc, width: 3840, height: 2160, bitrate: 3000000, framerate: 60 },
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
    if (pixels <= (Number(video.getAttribute('width')) || 0)) return;
    const small = { src: source.getAttribute('src'), type: source.getAttribute('type') };
    let playing = false; // Noted here: when a file breaks off, Chrome has paused the video before it says so.
    video.addEventListener('play', () => { playing = true; });
    video.addEventListener('pause', () => { playing = false; });
    const back = () => {
      if (source.getAttribute('src') !== sharp) return;
      const at = video.currentTime;
      const still = video.parentElement.querySelector('picture');
      if (still) still.hidden = false; // A clip shows nothing until the small file has a frame.
      source.setAttribute('src', small.src);
      source.setAttribute('type', small.type);
      video.load();
      if (at) video.currentTime = at; // Kept until the small file is ready, which then goes on from there.
      if (playing) video.play().catch(() => {});
    };
    source.addEventListener('error', back, { once: true });
    video.addEventListener('error', back, { once: true });
    // On a slow line a sharp clip stands still more than it moves. If it runs dry twice or stands for two
    // seconds in all before it has played through once, it goes on with the small file, and the clips after
    // it start with theirs. (The trailer's two files are the same size.)
    if (video.loop) {
      let last = -1;
      let stood = 0; // In quarters of a second. Safari sends no event while it waits, so the time is watched.
      video.addEventListener('waiting', () => { if (video.currentTime) stood += 4; });
      const watch = setInterval(() => {
        const at = video.currentTime;
        if (at < last || source.getAttribute('src') !== sharp) {
          clearInterval(watch);
        } else if (!video.paused && !document.hidden) {
          if (at === last) stood += 1;
          last = at;
          if (stood < 8) return;
          canSharpen = false;
          back();
        }
      }, 250);
    }
    source.setAttribute('src', sharp);
    source.setAttribute('type', hevc);
    video.load();
  }

  function update(video) {
    const s = state.get(video);
    if (s.visible) sharpen(video, video.getBoundingClientRect().width * dpr());
    if (s.wantsPlay && s.visible) {
      video.play().catch((error) => {
        // Refused (an iPhone in Low Power Mode, a browser setting): the visitor starts it, as with Reduce Motion.
        if (error.name !== 'NotAllowedError') return;
        s.wantsPlay = false;
        if (s.button) update(video);
        else addButton(video);
      });
    } else {
      video.pause();
      if (s.visible && video.preload === 'none' && video.readyState === 0) {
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
    // The still over the clip goes once the clip plays and has drawn a frame of its own. (Without frame
    // callbacks the time tells: pause() sends a timeupdate too, before there is a frame.)
    const still = video.parentElement.querySelector('picture');
    const uncover = () => requestAnimationFrame(() => { still.hidden = video.readyState > 0; }); // 0: emptied again meanwhile.
    if (video.requestVideoFrameCallback) video.addEventListener('play', () => video.requestVideoFrameCallback(uncover));
    else video.addEventListener('timeupdate', () => { if (video.currentTime) uncover(); });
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

  // Safari leaves out lazy pictures that haven't loaded when it prints (WebKit bug 224547).
  window.addEventListener('beforeprint', () => {
    document.querySelectorAll('.clip img').forEach((img) => { img.loading = 'eager'; });
  });

  // Watching starts once the browser has said whether it can play the sharp files (a few
  // milliseconds), so a clip never starts loading the small file and then changes its mind.
  sharpAnswer.then(() => {
    if ('IntersectionObserver' in window) {
      const observer = new IntersectionObserver((entries) => {
        for (const entry of entries) {
          state.get(entry.target).visible = entry.isIntersecting;
          update(entry.target);
        }
      }, { rootMargin: '60px 0px', threshold: 0 }); // Several fit on a screen, so none plays far outside it.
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

    // The time so far counts whole seconds passed; the length is rounded (90.6 s reads 1:31).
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
      seek.style.setProperty('--loaded', d ? Math.min(1, loaded / d).toFixed(4) : '0');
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
    // The second click of a double click on the large button, or on the link in the hero, lands here too: it
    // must not stop the film it has just started, nor open full screen.
    let started = 0;
    video.addEventListener('play', () => { started = performance.now(); }, { once: true });
    const justStarted = () => started > 0 && performance.now() - started < 600;
    let lastPointer = 'mouse';
    ui.addEventListener('pointerdown', (event) => { lastPointer = event.pointerType || 'mouse'; });
    ui.addEventListener('click', (event) => {
      if (event.target !== ui || justStarted()) return;
      player.focus({ preventScroll: true });
      if (lastPointer === 'touch' && player.dataset.ui === 'hidden') show();
      else toggle();
    });
    ui.addEventListener('dblclick', (event) => {
      if (event.target === ui && lastPointer !== 'touch' && !justStarted()) toggleFull();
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
      // Before the first play, and with the player out of sight, the keys belong to the page.
      const box = player.getBoundingClientRect();
      if (player.dataset.state === 'idle' || box.bottom < 0 || box.top > window.innerHeight) return;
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
  // may still change (sharpen() swaps in the sharp file, and its error fallback swaps back), so a jump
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
  // first comes into view. Only set up while the trailer is still below the window, so it never moves
  // something the visitor is looking at; with Reduce Motion it stays at rest. The observer's first
  // answer decides: it comes once the page is laid out, while this script can run before the
  // stylesheet has arrived.
  function addSnap(player) {
    const zone = player.closest('.player-wrap');
    if (!zone || reduceMotion.matches || !('IntersectionObserver' in window)) return;
    const watch = new IntersectionObserver((entries) => {
      const now = entries[entries.length - 1];
      if (zone.dataset.snap !== 'ready') {
        if (now.boundingClientRect.top < window.innerHeight) watch.disconnect();
        else zone.dataset.snap = 'ready';
      } else if (now.intersectionRatio >= 0.35) {
        watch.disconnect();
        requestAnimationFrame(() => { zone.dataset.snap = 'done'; });
      }
    }, { threshold: [0, 0.35] });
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
        if (player.dataset.state === 'ended') video.currentTime = 0; // After a jump to the end Safari would play only that.
        // The trailer can go full screen, so the screen's width counts, not only the player's.
        sharpen(video, Math.max(video.getBoundingClientRect().width, window.screen.width) * dpr());
        return video.play().catch(() => {});
      };
      button.addEventListener('click', start);
      video.addEventListener('play', () => button.remove(), { once: true });
      video.after(button);
      // The still stays on top until the film is there: Safari takes the poster away at the first press, before it
      // has a frame, and the film comes out of black in its first eight frames.
      if (video.requestVideoFrameCallback) {
        video.addEventListener('play', () => {
          const still = new Image();
          still.src = video.poster;
          still.alt = '';
          still.className = 'player-still';
          video.after(still);
          const look = (now, frame) => {
            if (frame.mediaTime < 0.13) video.requestVideoFrameCallback(look);
            else still.remove();
          };
          video.requestVideoFrameCallback(look);
        }, { once: true });
      }
      addControls(player, video, () => start());
      addChapters(player, video);
    }
    addSnap(player);
  }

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

  // An address that names a question (multisway.com/#macos-warning) opens its answer. The browser scrolls to it.
  const openNamed = () => {
    const item = location.hash && document.getElementById(location.hash.slice(1));
    if (item && item.matches('.faq details')) item.open = true;
  };
  openNamed();
  window.addEventListener('hashchange', openNamed);
  // On a first visit WebKit sometimes stays at the top, and a browser that is still gliding there can end up beside the
  // place. So once everything is there, the page holds the place the address names for a moment, unless the visitor
  // has moved on already.
  const named = location.hash && document.getElementById(location.hash.slice(1));
  if (named) {
    const moves = ['wheel', 'touchstart', 'keydown', 'pointerdown'];
    let moved = false;
    const note = () => { moved = true; };
    moves.forEach((type) => window.addEventListener(type, note, { passive: true }));
    window.addEventListener('load', () => {
      const end = performance.now() + 700;
      const hold = () => {
        if (!moved) named.scrollIntoView({ behavior: 'instant' });
        if (!moved && performance.now() < end) requestAnimationFrame(hold);
        else moves.forEach((type) => window.removeEventListener(type, note));
      };
      hold();
    }, { once: true });
  }

  // Light or dark. The page is light, whatever the system is set to, until the visitor uses the switch;
  // it keeps their choice (the small script in the page's head applies it before the first paint).
  const root = document.documentElement;
  const isDark = () => root.dataset.theme === 'dark';
  const themeRow = document.querySelector('.theme-row');
  const themeSwitch = document.querySelector('.theme-switch');
  if (themeRow && themeSwitch) {
    const showTheme = () => {
      themeSwitch.setAttribute('aria-checked', String(isDark()));
      document.querySelector('meta[name="theme-color"]').content = isDark() ? '#0B1322' : '#EBE9E7'; // The browser's own bars.
    };
    themeSwitch.addEventListener('click', () => {
      const next = isDark() ? 'light' : 'dark';
      root.dataset.theme = next;
      try { localStorage.setItem('theme', next); } catch { /* Private browsing: the choice lasts for this visit. */ }
      showTheme();
    });
    themeRow.hidden = false;
    showTheme();
  }

  // The title. Its two tab bars work: a press brings that tab's window forward in its zone and makes
  // it the blue one, and a press on a window selects it. The stylesheet moves the blue window;
  // data-moving is there while it does and says which way, so that the side in front leads.
  const board = document.querySelector('.board');
  if (board) {
    const blue = board.querySelector('.board-on');
    const edges = ['--wl', '--wr', '--wt', '--wb', '--tl', '--tr', '--tt'];
    const front = { a: 0, b: 1 };
    let moving = 0;
    const select = (zone, tab) => {
      const from = board.dataset.zone;
      if (zone === from && tab === front[zone]) return;
      const on = zone === from ? tab > front[zone] : zone === 'b';
      // The move starts from where the blue window is now, even in the middle of the opening or of
      // another move: its edges are held there, the opening ends, and then they are let go.
      const now = getComputedStyle(blue);
      edges.map((edge) => [edge, now.getPropertyValue(edge)]).forEach(([edge, at]) => blue.style.setProperty(edge, at));
      board.dataset.rest = '';
      board.dataset.moving = on ? 'on' : 'back';
      void board.offsetWidth;
      edges.forEach((edge) => blue.style.removeProperty(edge));
      front[zone] = tab;
      board.querySelectorAll(`.strip-${zone} .tab[data-tab]`).forEach((other) => other.toggleAttribute('data-front', Number(other.dataset.tab) === tab));
      board.dataset.zone = zone;
      board.style.setProperty(`--${zone}-front`, tab);
      clearTimeout(moving);
      moving = setTimeout(() => { delete board.dataset.moving; }, 500);
    };
    board.addEventListener('click', (event) => {
      const tab = event.target.closest('.tab');
      const words = event.target.closest('.words');
      const picked = window.getSelection();
      if (tab && tab.dataset.zone) select(tab.dataset.zone, Number(tab.dataset.tab));
      else if (words && (picked.isCollapsed || !board.contains(picked.anchorNode))) { // Not at the end of a drag over the words.
        const zone = words.classList.contains('words-a') ? 'a' : 'b';
        select(zone, front[zone]);
      }
    });
    // Quick presses don't select a word, as a double click would.
    board.addEventListener('mousedown', (event) => { if (event.detail > 1) event.preventDefault(); });
    board.addEventListener('animationend', (event) => { if (event.animationName === 'trail') board.dataset.rest = ''; });
  }

  // The words in the two drawings are sized in steps of the grid, to fit the system's font. If they come
  // out larger (text-only zoom, another typeface), --fit on the drawing makes them smaller until they fit
  // their zones again. `room` says how many times larger a piece could be. Sizes are read in whole
  // pixels, so --fit only grows by more than one step; otherwise it could go up and down for ever.
  function keepInside(drawing, pieces, room) {
    if (!drawing || !('ResizeObserver' in window)) return;
    const fit = () => {
      const used = Number(drawing.style.getPropertyValue('--fit')) || 1;
      const next = Math.min(1, Math.floor(Math.min(...pieces.map(room)) * used * 100) / 100);
      if (next > 0 && (next < used || next > used + 0.015)) drawing.style.setProperty('--fit', next);
    };
    const watch = new ResizeObserver(() => requestAnimationFrame(fit));
    pieces.forEach((piece) => watch.observe(piece));
  }
  // The title: every line inside its window, with a quarter of the inset left free on the right.
  keepInside(board, Array.from(document.querySelectorAll('h1 .words > span')), (line) => {
    const pane = line.parentElement;
    return (pane.clientWidth - 1.25 * parseFloat(getComputedStyle(pane).paddingLeft)) / line.offsetWidth;
  });

  // The grid behind the title and round the code window: a canvas over the drawn lines. The cell under the
  // pointer lights up and fades, leaving a short trail. Nothing is drawn while the pointer is still,
  // and not at all on a touch screen or with Reduce Motion.
  function lightCells(area, grid) {
    const canvas = document.createElement('canvas');
    const ctx = canvas.getContext('2d');
    grid.append(canvas);
    const lit = new Map(); // "column,row" -> brightness, 1 down to 0
    let size = { w: 0, h: 0, cell: 40, ratio: 1 };
    let drawing = 0;
    let last = 0;

    const measure = () => {
      const box = grid.getBoundingClientRect();
      const ratio = Math.min(window.devicePixelRatio || 1, 2);
      // The grid is drawn with a background one step wide, so its computed size is the step.
      size = { w: box.width, h: box.height, cell: parseFloat(getComputedStyle(grid).backgroundSize) || 40, ratio };
      canvas.width = Math.round(box.width * ratio);
      canvas.height = Math.round(box.height * ratio);
    };

    const draw = (time) => {
      const passed = Math.min(64, time - last);
      last = time;
      const colour = getComputedStyle(root).getPropertyValue('--grid-lit').trim() || '79, 129, 224';
      ctx.setTransform(size.ratio, 0, 0, size.ratio, 0, 0);
      ctx.clearRect(0, 0, size.w, size.h);
      for (const [key, level] of lit) {
        const [column, row] = key.split(',').map(Number);
        ctx.fillStyle = `rgba(${colour}, ${(0.2 * level).toFixed(3)})`;
        ctx.fillRect(column * size.cell + 1, row * size.cell + 1, size.cell - 1, size.cell - 1);
        const next = level - passed / 900;
        if (next <= 0) lit.delete(key);
        else lit.set(key, next);
      }
      drawing = lit.size ? requestAnimationFrame(draw) : 0;
    };

    area.addEventListener('pointermove', (event) => {
      if (event.pointerType !== 'mouse' || reduceMotion.matches) return;
      if (!size.w) measure();
      const box = grid.getBoundingClientRect();
      lit.set(`${Math.floor((event.clientX - box.left) / size.cell)},${Math.floor((event.clientY - box.top) / size.cell)}`, 1);
      if (!drawing) {
        last = performance.now();
        drawing = requestAnimationFrame(draw);
      }
    });
    // When the grid changes size it is measured again as the pointer next moves; until then nothing is lit
    // and no memory is used.
    const clear = () => {
      lit.clear();
      size.w = 0;
      canvas.width = canvas.height = 0;
    };
    if ('ResizeObserver' in window) new ResizeObserver(clear).observe(grid);
    else window.addEventListener('resize', clear);
  }
  if (window.matchMedia('(hover: hover)').matches && !reduceMotion.matches) {
    document.querySelectorAll('.hero-grid').forEach((grid) => lightCells(grid.closest('section'), grid));
  }

  // The keycaps on the page go down while the same key is held on the visitor's keyboard. Letters
  // are matched by their place on the keyboard: with Option held, Q types another character.
  const caps = new Map();
  const capKeys = { '⇧': 'Shift', '⌃': 'Control', '⌥': 'Alt', '⌘': 'Meta' };
  document.querySelectorAll('kbd i').forEach((cap) => {
    const key = capKeys[cap.textContent] || `Key${cap.textContent}`;
    if (!caps.has(key)) caps.set(key, []);
    caps.get(key).push(cap);
  });
  if (caps.size) {
    const press = (event, down) => {
      const held = caps.get(event.key) || caps.get(event.code);
      if (held) held.forEach((cap) => cap.toggleAttribute('data-down', down));
      // macOS sends no keyup for a letter that is let go while Command is held.
      if (!down && event.key === 'Meta') caps.forEach((list, key) => { if (key.startsWith('Key')) list.forEach((cap) => cap.removeAttribute('data-down')); });
    };
    window.addEventListener('keydown', (event) => press(event, true));
    window.addEventListener('keyup', (event) => press(event, false));
    window.addEventListener('blur', () => caps.forEach((list) => list.forEach((cap) => cap.removeAttribute('data-down'))));
  }

  // The download. The button is a plain link to the file, and nothing here holds that up. After the click a window shows
  // what to do next, and the button says "Download again".
  const started = document.querySelector('.started');
  if (started && typeof started.showModal === 'function') {
    const button = document.querySelector('.get-button');
    const again = started.querySelector('.started-again');
    const move = started.querySelector('.started-move');
    const from = move.querySelector('.started-from');
    const to = move.querySelector('.started-to');
    const fly = move.querySelector('.started-fly');
    const arrow = move.querySelector('canvas');
    const cup = started.querySelector('.cup');

    const down = button.querySelector('.get-arrow').outerHTML;
    const tick = '<svg class="tick" viewBox="0 0 20 20"><path pathLength="1" d="M3.5 10.6l4.3 4.4 8.7-10"/></svg>';
    const sayButton = stackLabels(button, [{ text: 'Download for Mac', icon: down }, { text: 'Download again', icon: down }]);
    const sayAgain = stackLabels(again, [{ text: 'Download again' }, { text: 'Download started', icon: tick, brief: true }]);
    let confirmed;
    again.addEventListener('click', () => {
      sayAgain(1);
      clearTimeout(confirmed);
      confirmed = setTimeout(sayAgain, 4500, 0);
    });

    // The folder's picture and the chalk arrow are made ready as the card comes near, not with the page.
    let ready = false;
    const drawArrow = () => {
      const ctx = arrow.getContext('2d');
      const scale = arrow.width / 196;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.clearRect(0, 0, arrow.width, arrow.height);
      ctx.setTransform(scale, 0, 0, scale, -228 * scale, -108 * scale);
      ctx.fillStyle = getComputedStyle(root).getPropertyValue('--head').trim();
      chalk(ctx, [
        { d: 'M238 186 C242 146 286 120 307 151 C322 180 290 207 279 181 C270 152 328 125 368 145 C389 156 402 170 409 187', width: 5.6 },
        { d: 'M385 181 C394 185 402 188 410 189', width: 5.2 },
        { d: 'M410 190 C412 180 413 171 416 161', width: 5.2 },
      ]);
    };
    const prepare = () => {
      if (ready) return;
      ready = true;
      to.firstElementChild.loading = 'eager';
      drawArrow();
      new MutationObserver(drawArrow).observe(root, { attributes: true, attributeFilter: ['data-theme'] });
    };
    if ('IntersectionObserver' in window) {
      const near = new IntersectionObserver((entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) return;
        near.disconnect();
        prepare();
      }, { rootMargin: '600px 0px' });
      near.observe(button);
    }

    // The icon goes into the folder once, along the arrow.
    let flight = [];
    const land = () => {
      flight.forEach((part) => part.cancel());
      flight = [];
      if (reduceMotion.matches) return;
      // The window is still growing to its full size, so what is measured is scaled back.
      const box = move.getBoundingClientRect();
      const scale = move.offsetWidth / box.width;
      const middle = (element) => {
        const its = element.getBoundingClientRect();
        return { x: (its.left - box.left + its.width / 2) * scale, y: (its.top - box.top + its.height / 2) * scale };
      };
      const a = middle(from);
      const b = middle(to);
      const half = fly.offsetWidth / 2;
      const path = Array.from({ length: 41 }, (_, step) => {
        const t = step / 40;
        const eased = t * t * (3 - 2 * t);
        const x = a.x + (b.x - a.x) * eased - half;
        const y = a.y + (b.y - a.y) * eased - 30 * Math.sin(Math.PI * eased) - half;
        const size = t < 0.8 ? 1 : 1 - ((t - 0.8) / 0.2) * 0.6;
        return { transform: `translate(${x}px, ${y}px) scale(${size})`, opacity: t < 0.9 ? 0.92 : 0.92 * (1 - (t - 0.9) / 0.1) };
      });
      flight = [
        fly.animate(path, { duration: 900, delay: 420 }),
        from.firstElementChild.animate([{ opacity: 0.4 }, { opacity: 0.4, offset: 0.75 }, { opacity: 1 }], { duration: 1180, delay: 420 }),
        to.firstElementChild.animate([{ transform: 'none' }, { transform: 'scale(1.07)', offset: 0.4 }, { transform: 'none' }], { duration: 340, delay: 1220, easing: 'ease-out' }),
      ];
    };

    // The page behind stays where it is: it can't scroll, and it keeps the width its scrollbar took.
    let leaving;
    const open = () => {
      clearTimeout(leaving);
      started.classList.remove('closing');
      if (started.open) return;
      prepare();
      const scrollbar = window.innerWidth - root.clientWidth;
      root.style.overflow = 'hidden';
      if (scrollbar) root.style.paddingRight = `${scrollbar}px`;
      started.showModal();
      started.focus({ preventScroll: true }); // The window itself, so that its title and its text are read out.
      started.scrollTop = 0;
      land();
    };
    const close = () => {
      if (!started.open || started.classList.contains('closing')) return;
      if (reduceMotion.matches) {
        started.close();
        return;
      }
      started.classList.add('closing');
      leaving = setTimeout(() => started.close(), window.innerWidth < 700 ? 180 : 150); // as long as its animation in styles.css
    };
    started.addEventListener('close', () => {
      clearTimeout(leaving);
      started.classList.remove('closing');
      flight.forEach((part) => part.cancel());
      root.style.overflow = '';
      root.style.paddingRight = '';
      button.focus({ preventScroll: true });
    });
    started.addEventListener('cancel', (event) => {
      event.preventDefault();
      close();
    });
    started.querySelector('.started-close').addEventListener('click', close);
    // A press beside the window closes it, but not one that began inside, as when text is selected.
    let pressed;
    started.addEventListener('pointerdown', (event) => { pressed = event.target; });
    started.addEventListener('click', (event) => { if (event.target === started && pressed === started) close(); });
    button.addEventListener('click', () => {
      sayButton(1);
      open();
    });

    // The cup fills and steams once when the pointer reaches it.
    let pouring = false;
    started.querySelector('.started-gift').addEventListener('pointerenter', (event) => {
      if (event.pointerType !== 'mouse' || pouring || reduceMotion.matches) return;
      pouring = true;
      cup.querySelector('.cup-coffee').animate({ transform: ['translateY(10px)', 'translateY(0)'] }, { duration: 480, easing: 'cubic-bezier(0.23, 1, 0.32, 1)' });
      const steam = Array.from(cup.querySelectorAll('.cup-steam'), (line, index) => line.animate(
        { strokeDashoffset: [1, 0] },
        { duration: 380, delay: 260 + index * 90, easing: 'ease-out', fill: 'backwards' },
      ));
      steam[steam.length - 1].onfinish = () => { pouring = false; };
    });
  }

  // Puts several labels into one link, on top of each other, and returns the function that shows one of them. The link's
  // name for screen readers changes only while it doesn't have the focus, so that a click doesn't cut off what is
  // being read. A brief label is never the name.
  function stackLabels(link, labels) {
    link.innerHTML = '<span class="visually-hidden"></span><span class="labels" aria-hidden="true">' +
      `${labels.map(({ text, icon = '' }) => `<span>${icon}${text}</span>`).join('')}</span>`;
    const name = link.firstElementChild;
    const all = Array.from(link.lastElementChild.children);
    let now = 0;
    name.textContent = labels[0].text;
    all[0].toggleAttribute('data-on', true);
    const rename = () => { if (!labels[now].brief && document.activeElement !== link) name.textContent = labels[now].text; };
    link.addEventListener('blur', () => setTimeout(rename));
    return (next) => {
      if (next === now) return;
      const before = all[now];
      const after = all[next];
      now = next;
      all.forEach((label) => {
        label.toggleAttribute('data-on', label === after);
        label.getAnimations({ subtree: true }).forEach((animation) => animation.cancel());
      });
      rename();
      if (reduceMotion.matches) return;
      before.animate({ opacity: [1, 0], visibility: ['visible', 'visible'] }, { duration: 130, easing: 'ease-out' });
      const tick = after.querySelector('.tick path');
      if (!tick) {
        after.animate({ opacity: [0, 1] }, { duration: 220, delay: 90, easing: 'ease-out', fill: 'backwards' });
        return;
      }
      after.animate({ clipPath: ['inset(-20% 100% -20% -6%)', 'inset(-20% -6%)'] }, { duration: 330, delay: 60, easing: 'cubic-bezier(0.6, 0, 0.12, 1)', fill: 'backwards' });
      tick.animate({ strokeDashoffset: [1, 0] }, { duration: 260, delay: 90, easing: 'ease-out', fill: 'backwards' });
    };
  }

  // Chalk lines, grain by grain, as on the disk image's own picture (Scripts/dmg/background.html on main). The random
  // numbers start from a fixed seed, so the arrow is the same every time.
  function chalk(ctx, strokes) {
    const seed = 20261226;
    let state = seed;
    const random = () => {
      state = (state + 0x6D2B79F5) | 0;
      let t = Math.imul(state ^ (state >>> 15), 1 | state);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
    // The board's tooth: smooth noise, `size` units from one point to the next.
    const at = (x, y) => {
      let n = (Math.imul(x, 374761393) + Math.imul(y, 668265263) + seed) | 0;
      n = Math.imul(n ^ (n >>> 13), 1274126177);
      return ((n ^ (n >>> 16)) >>> 0) / 4294967296;
    };
    const blend = (p, q, t) => p + (q - p) * t * t * (3 - 2 * t);
    const tooth = (x, y, size) => {
      const i = Math.floor(x / size);
      const j = Math.floor(y / size);
      const u = x / size - i;
      const v = y / size - j;
      return blend(blend(at(i, j), at(i + 1, j), u), blend(at(i, j + 1), at(i + 1, j + 1), u), v);
    };
    for (const { d, width } of strokes) {
      const line = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      line.setAttribute('d', d);
      const length = line.getTotalLength();
      const phase = random() * 9;
      for (let s = 0; s < length; s += 0.12) {
        const here = line.getPointAtLength(s);
        const ahead = line.getPointAtLength(Math.min(length, s + 0.6));
        const behind = line.getPointAtLength(Math.max(0, s - 0.6));
        const run = Math.hypot(ahead.x - behind.x, ahead.y - behind.y) || 1;
        const across = { x: -(ahead.y - behind.y) / run, y: (ahead.x - behind.x) / run };
        const t = s / length;
        const drift = 1.1 * Math.sin(s / 17 + phase) + 0.5 * Math.sin(s / 6.1 + phase * 2);
        const press = 0.8 + 0.2 * Math.sin(s / 23 + phase) + 0.12 * Math.sin(s / 7 + phase);
        const thick = width * press * Math.min(1, 0.72 + 5 * Math.min(t, 1 - t));
        for (let grain = 0; grain < 9; grain += 1) {
          const edge = random() * 2 - 1;
          const x = here.x + across.x * (drift + (edge * thick) / 2) + (random() - 0.5) * 0.7;
          const y = here.y + across.y * (drift + (edge * thick) / 2) + (random() - 0.5) * 0.7;
          const caught = 0.66 * tooth(x, y, 0.8) + 0.34 * tooth(x + 40, y, 2.4);
          if (caught < 0.31 + 0.24 * edge ** 4 + 0.1 * (1 - press)) continue;
          ctx.globalAlpha = 0.45 + 0.5 * random();
          const size = 0.3 + 0.38 * random();
          ctx.fillRect(x, y, size, size);
        }
      }
    }
  }

  // The name in the bar: a click makes its mark hop. Removing the class and reading a size first
  // lets a second click start the hop again from the beginning.
  document.querySelectorAll('.site-header .brand').forEach((brand) => {
    brand.addEventListener('click', () => {
      brand.classList.remove('is-bouncing');
      void brand.offsetWidth;
      brand.classList.add('is-bouncing');
    });
    brand.addEventListener('animationend', () => brand.classList.remove('is-bouncing'));
  });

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
