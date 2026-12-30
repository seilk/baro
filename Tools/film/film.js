'use strict';
// Baro's launch film. Everything is a function of the time: seek(t) draws the frame at t seconds.
const END = 28.8;  // 48 beats of 0.6 s

// ---------- Helpers
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
const lerp = (a, b, p) => a + (b - a) * p;
const span = (t, a, b) => clamp((t - a) / (b - a));
const out = p => 1 - (1 - p) ** 3, quint = p => 1 - (1 - p) ** 5;
const inOut = p => p < .5 ? 4 * p ** 3 : 1 - (2 - 2 * p) ** 3 / 2;
const inOut5 = p => p < .5 ? 16 * p ** 5 : 1 - (2 - 2 * p) ** 5 / 2;
function bezier(x1, y1, x2, y2) {
  const f = (a, b, u) => 3 * a * u * (1 - u) ** 2 + 3 * b * u * u * (1 - u) + u ** 3;
  return p => { let lo = 0, hi = 1; for (let i = 0; i < 24; i++) { const m = (lo + hi) / 2; f(x1, x2, m) < p ? lo = m : hi = m; } return f(y1, y2, (lo + hi) / 2); };
}
const settle = bezier(.2, .9, .3, 1), away = bezier(.4, 0, .6, 1);  // Baro's own curves
// As CASpringAnimation(perceptualDuration:bounce:)
function spring(t, duration = .3, bounce = .18) {
  if (t <= 0) return 0;
  const w = 2 * Math.PI / duration, z = 1 - bounce, d = w * Math.sqrt(Math.max(1e-6, 1 - z * z));
  return 1 - Math.exp(-z * w * t) * (Math.cos(d * t) + z * w / d * Math.sin(d * t));
}
function random(seed) { return () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296; }; }
const stage = document.getElementById('stage');
function el(cls, parent, html = '') { const e = document.createElement('div'); e.className = cls; e.innerHTML = html; parent.append(e); return e; }
const put = (e, x, y, s = 1) => { e.style.transform = `translate(${x}px,${y}px) scale(${s})`; };
const show = (e, on) => { e.style.display = on ? '' : 'none'; };
const icon = name => `<i style="-webkit-mask-image:url(${ART[name].url})"></i>`;
const ruler = el('o', document.body); ruler.style.visibility = 'hidden';
function widthOf(text, css = 'font-size:14px') { ruler.style.cssText = 'visibility:hidden;white-space:pre;' + css; ruler.textContent = text; return ruler.getBoundingClientRect().width; }
const SOUNDS = [];
const sound = (t, kind, gain = 1, more = {}) => SOUNDS.push({ t: +t.toFixed(4), kind, gain, ...more });
const FAST = [];  // where things move so fast that they need motion blur
const fast = (a, b, n = 12) => FAST.push([a, b, n]);

// ---------- Typing
// The moments of all keys between two times, a little uneven, as hands are
function keyTimes(n, a, b, seed) {
  const r = random(seed), w = Array.from({ length: n }, () => .72 + .56 * r());
  let s = 0; const c = w.map(x => s += x);
  return c.map(x => a + (b - a) * (n < 2 ? 0 : (x - c[0]) / (s - c[0])));
}
class Typed {
  constructor(parent, x, y, css = '') {
    this.e = el('typed', parent, '<span class="t"></span><span class="c"></span>');
    this.e.style.cssText += `left:${x}px;top:${y}px;${css}`;
    [this.t, this.c] = this.e.children;
  }
  set(text, isMarked, caret) { this.t.textContent = text; this.t.className = isMarked ? 't m' : 't'; this.c.style.opacity = caret; }
}
const blinking = (t, since) => t < since + .45 ? 1 : ((t - since - .45) % 1.06 < .5 ? 0 : 1);
// What the field shows: the sentence key by key, then the English, then nothing
class Sentence {
  // skip: so many keys were pressed before the film gets here
  constructor(korean, english, { from, to, skip = 0, seed = 1, gain = 1, pan = 0 }) {
    this.states = STATES[korean]; this.korean = korean; this.english = english; this.skip = skip; this.from = from;
    this.times = keyTimes(this.states.length - skip, from, to, seed);
    this.times.forEach((t, i) => sound(t, this.states[skip + i].endsWith(' ') ? 'space' : 'key', gain, { pan, n: i }));
    this.last = to;
  }
  at(t) { const n = this.skip + this.times.filter(x => x <= t).length; return n ? this.states[n - 1] : ''; }
  isTyping(t) { const l = this.times.filter(x => x <= t).at(-1) ?? this.from; return [l, blinking(t, l)]; }
}

// ---------- The window
class Glass {
  constructor(parent, { dark = false, reading = false } = {}) {
    this.e = el('glass ' + (reading ? 'reading' : 'typing') + (dark ? ' dark' : ''), parent);
    for (const n of ['shade', 'pane', 'words', 'cursor', 'key', 'copy', 'note', 'close']) this[n] = el(n, this.e);
    this.key.innerHTML = `<div class="off">${icon('return')}</div><div class="on">${icon('return')}</div>`;
    this.copy.innerHTML = icon('square.on.square') + icon('checkmark').replace('<i', '<i class="tick"');
    this.close.innerHTML = icon('xmark');
    show(this.copy, false); show(this.close, false); show(this.note, false);
  }
  size(w, h) {
    for (const p of [this.shade, this.pane]) { p.style.width = w + 'px'; p.style.height = h + 'px'; }
    [this.w, this.h] = [w, h];
  }
  opacity(o) { for (const p of [this.shade, this.pane, this.words, this.cursor, this.key, this.note, this.copy]) p.style.opacity = o; this.faded = o; }
}
// How a text breaks into lines on the glass
function lines(text, cls = 'typing') {
  const g = el('glass ' + cls, document.body), w = el('words', g); g.style.visibility = 'hidden'; w.textContent = text;
  if (cls === 'reading') w.style.width = '542px';
  const range = document.createRange(); range.selectNodeContents(w);
  const rects = [...range.getClientRects()], rows = [...new Set(rects.map(r => Math.round(r.top)))].length;
  const width = Math.max(...rects.map(r => r.right)) - w.getBoundingClientRect().left; g.remove();
  return { rows, width: Math.ceil(width) };
}
// The typing window. come: first key; ready: the English is there; take: Return; esc: closed.
class Typing extends Glass {
  constructor(parent, english, x, y, { come, ready, take = 1e9, dark = false, note = null, noteAt = null, home = 20, scale = 1, press = true, gain = 1 }) {
    super(parent, { dark });
    Object.assign(this, { english, x, y, come, ready, take, home, landing: scale, press });
    const l = lines(english); this.rows = l.rows; this.full = l.width + 56;
    this.words.textContent = english; this.noteAt = noteAt ?? ready; this.noteText = note;
    if (note) { this.note.innerHTML = icon('icloud.slash') + `<span>${note}</span>`; this.noteWidth = widthOf(note, 'font-size:11px') + 24; this.note.style.width = this.noteWidth + 'px'; this.note.style.height = '15px'; }
    if (come > 0) sound(come, 'open', .5 * gain);
    if (ready > 0) sound(ready, 'ready', gain);
    if (take < 1e8) sound(take, 'return', gain);
  }
  // Where the middle of the key is
  get keyMiddle() { return [this.x + this.full - 20, this.y + (this.rows - 1) * 20 + 18]; }
  draw(t) {
    const end = this.take + .3;
    show(this.e, t >= this.come && t < end);
    if (t < this.come || t >= end) return;
    const open = spring(t - this.come), grown = settle(span(t, this.ready, this.ready + .22)), isReady = t >= this.ready;
    const noted = this.noteText ? settle(span(t, this.noteAt, this.noteAt + .22)) : 0;
    const wide = this.noteText ? Math.max(this.full, this.noteWidth + 56) : this.full;
    let w = lerp(this.noteText ? lerp(56, this.noteWidth + 56, noted) : 56, wide, grown), h = lerp(36, this.rows * 20 + 16, grown) + noted * 19;
    this.size(w, h);
    this.words.style.clipPath = `inset(0 ${Math.max(0, this.full - 56 - (w - 46))}px 0 0)`;
    show(this.words, isReady);
    show(this.cursor, !isReady);
    this.cursor.style.transform = 'translate(13px,10px)';
    const line = this.noteText && noted > 0 ? h - 7.5 - 7 : h - 18;
    put(this.key, w - 33, line - 11);
    if (this.noteText) { show(this.note, noted > 0); this.note.style.transform = `translate(13px,${h - 8 - 14}px)`; this.note.style.clipPath = `inset(0 ${Math.max(0, this.noteWidth - (w - 50))}px 0 0)`; }
    this.opacity(clamp((t - this.come) / .12));
    if (this.noteText) this.note.style.opacity = noted;
    if (isReady) this.words.style.opacity = span(t, this.ready, this.ready + .15);
    this.cursor.style.opacity = ((t - this.come) % 1.1) < .6 ? 1 : 0;
    // The key
    const [off, on] = this.key.children;
    on.style.opacity = isReady ? 1 : 0; off.style.opacity = isReady ? 0 : 1;
    let k = isReady ? lerp(.86, 1, spring(t - this.ready)) : 1;
    if (this.press) k *= 1 - .14 * span(t, this.take - .1, this.take - .02) * (1 - out(span(t, this.take, this.take + .12)));
    this.key.firstElementChild.parentNode.style.transform += ` translate(${13 * (1 - k)}px,${11 * (1 - k)}px) scale(${k})`;
    // Opening out of the upper left corner, and landing on the text
    let s = lerp(.94, 1, open), x = this.x, y = this.y;
    if (t >= this.take) {
      const p = settle(span(t, this.take, this.take + .24)), o = 1 - away(span(t, this.take + .08, this.take + .28));
      s = lerp(1, this.landing, p);
      x = lerp(this.x, this.x + 13 - 13 * this.landing, p);
      y = lerp(this.y, this.y - this.home - 18 * this.landing, p);
      this.opacity(o); if (this.noteText) this.note.style.opacity = o;
      if (isReady) this.words.style.opacity = o;
    }
    put(this.e, x, y, s);
  }
}

// ---------- The camera
// Views of the world: the point (x, y) of it is at (sx, sy) on the screen, s times as large
class Camera {
  constructor(keys) { this.keys = keys; }
  static center(v) { return [v.x + (960 - v.sx) / v.s, v.y + (540 - v.sy) / v.s, v.s]; }
  at(t) {
    let i = this.keys.findLastIndex(k => t >= k.t); i = Math.max(0, i);
    const k = this.keys[i], a = Camera.center(k), next = this.keys[i + 1];
    if (!next || !next.move || t < next.t - next.move) return this.drift(a, t, k);
    const from = this.drift(a, next.t - next.move, k), to = Camera.center(next), p = (next.ease ?? inOut)(span(t, next.t - next.move, next.t));
    return this.between(from, this.drift(to, t, next), p, next.dip ?? 0);
  }
  drift([x, y, s], t, k) { return [x, y, s * (1 + (k.grow ?? 0) * (t - k.t))]; }
  between([x0, y0, s0], [x1, y1, s1], p, dip) {
    if (Math.abs(s0 / s1 - 1) < .06) return [lerp(x0, x1, p), lerp(y0, y1, p), lerp(s0, s1, p) * (1 - dip * Math.sin(Math.PI * p))];
    // A zoom around the one point that stays where it is
    const s = Math.exp(lerp(Math.log(s0), Math.log(s1), p)), fx = (x0 * s0 - x1 * s1) / (s0 - s1), fy = (y0 * s0 - y1 * s1) / (s0 - s1);
    return [fx - (fx - x0) * s0 / s, fy - (fy - y0) * s0 / s, s];
  }
}
const look = (e, [x, y, s]) => { e.style.transform = `translate(${960 - x * s}px,${540 - y * s}px) scale(${s})`; };

// ---------- Captions
// The first part stays, the rest rolls over to the next
class Caption {
  constructor(parent, color, items) {
    this.e = el('cap', parent); this.e.style.color = color; this.items = items;
    for (const c of items) {
      c.box = el('clip', this.e); c.word = el('', c.box); c.word.textContent = c.text;
      c.box.style.left = (c.after ? widthOf(c.after, 'font-size:88px;font-weight:600;letter-spacing:-.034em') : 0) + 'px';
    }
  }
  draw(t) {
    for (const c of this.items) {
      const on = t >= c.t && t < c.end + .25; show(c.box, on); if (!on) continue;
      const a = c.cut ? 1 : quint(span(t, c.t, c.t + .42)), b = c.stay ? 0 : inOut(span(t, c.end - .06, c.end + .16));
      c.word.style.transform = `translateY(${lerp(105, 0, a) - 105 * b}px) rotate(${lerp(4, 0, a)}deg)`;
      c.word.style.opacity = clamp(a * 1.6) * (1 - b);
    }
  }
}
