(() => {
  'use strict';

  const params = new URLSearchParams(location.search);
  const clamp01 = (v) => Math.min(1, Math.max(0, v));
  const fixedP = params.has('p') ? clamp01(parseFloat(params.get('p')) || 0) : null;
  const screenshot = params.get('screenshot') === '1';
  const reduced =
    params.get('reducedMotion') === '1' ||
    window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const finePointer = window.matchMedia('(pointer: fine)').matches;

  // Transition windows on the global scroll progress p.
  const T1 = [0.30, 0.40];
  const T2 = [0.62, 0.72];

  const stage = document.getElementById('stage');
  const chrome = document.getElementById('site-chrome');
  const loader = document.getElementById('stage-loader');

  const scenes = [1, 2, 3].map((n) => {
    const root = document.getElementById('scene' + n);
    return {
      root,
      scene: root.querySelector('.z-scene'),
      mid: root.querySelector('.z-mid'),
      near: root.querySelector('.z-near'),
    };
  });
  const coverCopy = document.querySelector('.cover-copy');
  const copy2 = document.querySelector('.copy-s2');
  const copy3 = document.querySelector('.copy-s3');

  // Pointer parallax state (fine pointers only, never in screenshot/reduced).
  let px = 0, py = 0, tx = 0, ty = 0;
  if (finePointer && !reduced && !screenshot) {
    addEventListener('pointermove', (e) => {
      tx = (e.clientX / innerWidth - 0.5) * 2;
      ty = (e.clientY / innerHeight - 0.5) * 2;
    }, { passive: true });
  }

  const seg = (p, a, b) => clamp01((p - a) / (b - a));
  const ease = (t) => t * t * (3 - 2 * t);

  function setLayer(el, tyPct, extraX, extraY, scale) {
    el.style.transform =
      `translate3d(${extraX.toFixed(2)}px, calc(${tyPct.toFixed(3)}% + ${extraY.toFixed(2)}px), 0) scale(${scale})`;
  }

  function render(p) {
    chrome.classList.toggle('visible', p > 0.02);

    // Scene windows: [activeStart, activeEnd]
    const win = [
      [0, T1[1]],
      [T1[0], T2[1]],
      [T2[0], 1],
    ];
    // Continuous one-way camera tilt: scenes form a vertical strip and the
    // stage window glides from one band to the next inside each transition
    // window, so the incoming scene's top rows enter from the frame's bottom
    // edge while the outgoing scene's bottom rows leave at the top.
    let camPos;
    if (p <= T1[0]) camPos = 0;
    else if (p <= T1[1]) camPos = ease(seg(p, T1[0], T1[1]));
    else if (p <= T2[0]) camPos = 1;
    else if (p <= T2[1]) camPos = 1 + ease(seg(p, T2[0], T2[1]));
    else camPos = 2;

    scenes.forEach((s, i) => {
      const [a, b] = win[i];
      const off = i - camPos;
      const active = Math.abs(off) < 0.999;
      s.root.style.visibility = active ? 'visible' : 'hidden';
      if (!active) return;
      s.root.style.transform = `translate3d(0, ${(off * 100).toFixed(3)}%, 0)`;
      const lp = seg(p, a, b); // local progress across the active window
      const drift = lp - 0.5;
      // Outgoing scenes drift up and settle back as the next scene covers them.
      const out = i < 2 ? ease(seg(p, win[i + 1][0], win[i + 1][1])) : 0;
      // Scene 1's pine frame is biased upward so its lowest needles clear the
      // cover subtitle band at rest.
      const nearBias = i === 0 ? -5.0 : 0;

      const baseScale = 1.14;
      setLayer(s.scene, drift * 3.2 - out * 2.0, -px * 3, -py * 3, baseScale);
      setLayer(s.mid, (0.5 - lp) * 6.5 - out * 4.0, -px * 6, -py * 5, 1.02);
      setLayer(s.near, (0.5 - lp) * 12.0 - out * 7.0 + nearBias, px * 11, py * 8, 1.03);
    });

    // Cover title drifts and fades at its own mid-depth speed.
    const titleT = seg(p, 0, 0.22);
    coverCopy.style.opacity = String(1 - titleT);
    coverCopy.style.transform = `translate3d(0, ${(-7 * titleT).toFixed(2)}%, 0)`;
    coverCopy.style.visibility = titleT >= 1 ? 'hidden' : 'visible';

    // Chapter copy beats.
    const c2 = Math.min(seg(p, 0.44, 0.50), 1 - seg(p, 0.585, 0.635));
    copy2.style.opacity = String(clamp01(c2));
    copy2.style.transform = `translate3d(0, ${((1 - clamp01(c2)) * 4).toFixed(2)}%, 0)`;
    copy2.style.visibility = c2 <= 0 ? 'hidden' : 'visible';

    const c3 = seg(p, 0.78, 0.86);
    copy3.style.opacity = String(c3);
    copy3.style.transform = `translate3d(0, ${((1 - c3) * 4).toFixed(2)}%, 0)`;
    copy3.style.visibility = c3 <= 0 ? 'hidden' : 'visible';
  }

  function currentP() {
    if (fixedP !== null) return fixedP;
    const max = document.documentElement.scrollHeight - innerHeight;
    return max > 0 ? clamp01(window.scrollY / max) : 0;
  }

  let ticking = false;
  function frame() {
    ticking = false;
    px += (tx - px) * 0.06;
    py += (ty - py) * 0.06;
    render(currentP());
    if (finePointer && !reduced && !screenshot && (Math.abs(tx - px) > 0.001 || Math.abs(ty - py) > 0.001)) {
      requestAnimationFrame(frame);
      ticking = true;
    }
  }
  function onScroll() {
    if (!ticking) { ticking = true; requestAnimationFrame(frame); }
  }
  addEventListener('scroll', onScroll, { passive: true });
  addEventListener('resize', onScroll);

  // Deterministic QA hook: publish tight, labeled text boxes for qa_capture.
  function collectQaBoxes() {
    const boxes = [];
    const els = document.querySelectorAll(
      '#stage h1, #stage h2, #stage p, #stage button, .site-chrome button'
    );
    els.forEach((el) => {
      let op = 1;
      let cur = el;
      let hidden = false;
      while (cur && cur.nodeType === 1) {
        const cs = getComputedStyle(cur);
        if (cs.display === 'none' || cs.visibility === 'hidden') { hidden = true; break; }
        op *= parseFloat(cs.opacity || '1');
        cur = cur.parentElement;
      }
      if (hidden || op < 0.25) return;
      const r = el.getBoundingClientRect();
      if (r.width < 4 || r.height < 4 || r.right <= 0 || r.left >= innerWidth ||
          r.bottom <= 0 || r.top >= innerHeight) return;
      const cs = getComputedStyle(el);
      const text = (el.innerText || el.textContent || '').trim().replace(/\s+/g, ' ');
      if (!text) return;
      boxes.push({
        label: el.getAttribute('data-qa-label') ||
          `${el.tagName.toLowerCase()}: ${text.slice(0, 36)}`,
        color: cs.color,
        opacity: op,
        fontSize: parseFloat(cs.fontSize || '16'),
        fontWeight: parseInt(cs.fontWeight || '400', 10) || 400,
        x0: Math.max(0, Math.round(r.left)),
        y0: Math.max(0, Math.round(r.top)),
        x1: Math.min(innerWidth, Math.round(r.right)),
        y1: Math.min(innerHeight, Math.round(r.bottom)),
        allowBusyBg: Boolean(el.closest('.cover-copy')),
      });
    });
    window.__QA_TEXT_BOXES__ = boxes;
  }

  // Warm-decode offscreen layers after boot so reveals do not flash blank.
  function warmDecode() {
    document.querySelectorAll('#stage img').forEach((img) => {
      if (img.decode) img.decode().catch(() => {});
    });
  }

  // Loader gating: Beat-0 (scene 1) layers must be truly decoded.
  function beat0Ready() {
    const imgs = scenes[0].root.querySelectorAll('img');
    return Array.from(imgs).every((img) => img.complete && img.naturalWidth > 0);
  }
  function boot() {
    render(currentP());
    if (screenshot) {
      loader.style.display = 'none';
    } else {
      loader.classList.add('done');
      setTimeout(() => { loader.style.display = 'none'; }, 700);
    }
    warmDecode();
    if (screenshot) {
      Promise.all([document.fonts.ready]).then(() => {
        requestAnimationFrame(() => requestAnimationFrame(() => {
          collectQaBoxes();
          document.body.id = 'screenshot-ready';
        }));
      });
    }
  }
  if (beat0Ready()) {
    boot();
  } else {
    let booted = false;
    const tryBoot = () => { if (!booted && beat0Ready()) { booted = true; boot(); } };
    scenes[0].root.querySelectorAll('img').forEach((img) => {
      img.addEventListener('load', tryBoot);
      img.addEventListener('error', tryBoot);
    });
    setTimeout(() => { if (!booted) { booted = true; boot(); } }, 6000);
  }

  // ---------- interactions ----------
  const dialog = document.getElementById('booking');
  document.querySelectorAll('[data-open-booking]').forEach((btn) => {
    btn.addEventListener('click', () => { if (!dialog.open) dialog.showModal(); });
  });
  document.getElementById('booking-close').addEventListener('click', () => dialog.close());
  document.getElementById('to-top').addEventListener('click', () => {
    window.scrollTo({ top: 0, behavior: reduced ? 'auto' : 'smooth' });
  });

  render(currentP());
})();
