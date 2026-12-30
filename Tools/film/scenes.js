'use strict';
const G = 'position:absolute;';
// ---------- 1. Word for word
const HOOK = '눈치 보지 말고 먼저 들어가세요!', HOOK_EN = "Don't feel like you have to stay, go ahead and head out!";
const A = {
  init() {
    this.e = el('scene light', stage); this.w = el('o', this.e);
    const K = 50, P = K / 14, L = 226;
    this.css = `font-size:${K}px;line-height:66px;font-weight:600;letter-spacing:-.02em`;
    this.typed = new Typed(this.w, 0, 0, this.css);
    this.typed.t.style.cssText = 'text-decoration-thickness:2.5px;text-underline-offset:9px';
    this.typed.c.style.cssText = 'width:4px;height:58px;margin:0 -4px 0 0;vertical-align:-12px;border-radius:2px';
    this.s = new Sentence(HOOK, HOOK_EN, { from: .1, to: 1.95, skip: 6, seed: 5, gain: .9 });
    this.gloss = el('o', this.w, `Don't look at eyes and go in first!`); this.glossCss = `font-size:${K}px;line-height:66px;font-weight:600;letter-spacing:-.02em`;
    this.gloss.style.cssText = this.glossCss + ';color:#98989D';
    this.strike = el('o', this.w); this.strike.style.cssText = 'height:4px;border-radius:2px;background:#1D1D1F;transform-origin:0 50%';
    this.glossWidth = widthOf("Don't look at eyes and go in first!", this.glossCss);
    this.holder = el('o', this.w); put(this.holder, 0, 0, P);
    this.panel = new Typing(this.holder, HOOK_EN, -13, 92 / P, { come: 3.0, ready: 3.0, take: 4.2, home: 0, scale: 1, gain: 1.1 });
    this.panel.home = (92 - 0) / P - 18 + 10;
    this.caption = new Caption(this.e, '#1D1D1F', [{ t: 2.1, end: 2.94, text: 'Word for word.' }, { t: 3.0, end: 4.72, stay: true, text: 'What you meant.' }]);
    this.caption.e.style.left = L - 6 + 'px';
    const view = (s, sy, grow = 0) => ({ x: 0, y: 33, sx: L, sy, s, grow });
    this.camera = new Camera([
      { t: 0, ...view(2.12, 520, .014) }, { t: 2.45, move: .5, ...view(1.9, 330, .008) },
      { t: 3.32, move: .44, ...view(1.0, 400, .012), ease: bezier(.5, 0, .1, 1) }, { t: 4.62, move: .5, ...view(1.2, 470) },
    ]);
    sound(2.1, 'gloss', .8); sound(2.7, 'strike', .8); fast(2.9, 3.2, 8); fast(4.2, 4.5, 6);
  },
  draw(t) {
    show(this.e, t < 4.8); if (t >= 4.8) return;
    look(this.w, this.camera.at(t));
    const done = t >= 4.2, [last, caret] = this.s.isTyping(t);
    this.typed.set(done ? HOOK_EN : this.s.at(t), !done, done ? blinking(t, 4.2) : caret);
    const a = quint(span(t, 2.08, 2.48)), gone = inOut(span(t, 2.84, 3.08)), y = 104;
    show(this.gloss, a > 0 && gone < 1);
    this.gloss.style.opacity = a * (1 - gone); this.gloss.style.transform = `translate(0px,${y + lerp(24, 0, a) + 50 * gone}px) rotate(${2.5 * gone}deg)`;
    const p = inOut(span(t, 2.66, 2.86)); show(this.strike, p > 0 && gone < 1);
    this.strike.style.width = (this.glossWidth + 12) * p + 'px'; this.strike.style.opacity = 1 - gone;
    this.strike.style.transform = `translate(-6px,${y + 33 + 50 * gone}px) rotate(${2.5 * gone}deg)`;
    this.panel.draw(t); this.caption.draw(t);
  },
};

// ---------- 2. Type Korean. Send English.
const B = {
  init() {
    this.e = el('scene black', stage);
    const line = text => { const l = el('o big', this.e); l.style.cssText = `font-size:236px;color:#F5F5F7;top:0`; l.innerHTML = [...text].map(c => `<span style="display:inline-block;transform-origin:50% 90%">${c === ' ' ? '&nbsp;' : c}</span>`).join(''); l.w = widthOf(text, 'font-size:236px;font-weight:600;letter-spacing:-.035em'); return l; };
    this.one = line('Type Korean.'); this.two = line('Send English.');
    this.holder = el('o dark', this.e); this.key = el('key', this.holder, `<div class="off">${icon('return')}</div><div class="on">${icon('return')}</div>`);
    this.key.style.cssText = G + 'left:-13px;top:-11px';
    this.key.querySelector('.on').style.background = 'var(--green)';
    sound(4.8, 'drop'); sound(5.7, 'ready', .9); sound(6.0, 'return', 1.3);
    fast(4.8, 5.15, 8); fast(5.95, 6.35, 8);
  },
  draw(t) {
    show(this.e, t >= 4.8 && t < 7.2); if (t < 4.8 || t >= 7.2) return;
    const grow = 1 + .012 * (t - 4.8);
    const letters = (l, from, to, y) => {
      l.style.transform = `translate(${960 - l.w / 2 * grow}px,${y}px) scale(${grow})`;
      [...l.children].forEach((c, i) => {
        const a = spring(t - from - i * .014, .42, .22), b = inOut(span(t, to + i * .008, to + i * .008 + .2));
        c.style.transform = `translateY(${lerp(200, 0, a) - 210 * b}px) rotate(${lerp(9, 0, a) - 5 * b}deg)`;
        c.style.opacity = clamp((t - from - i * .014) / .1) * (1 - b);
      });
    };
    letters(this.one, 4.8, 5.97, 276); letters(this.two, 6.0, 99, 276);
    const on = t >= 5.7, [grey, green] = this.key.children; grey.style.opacity = on ? 0 : 1; green.style.opacity = on ? 1 : 0;
    const pop = spring(t - 4.95, .4, .25) * (on ? lerp(.9, 1, spring(t - 5.7, .34, .3)) : 1), press = 1 - .15 * span(t, 5.88, 5.98) * (1 - spring(t - 6.0, .3, .35));
    put(this.holder, 960, 770, 8 * pop * press); show(this.holder, t > 4.95);
  },
};

// ---------- 3. The apps
const LIGHTS = '<div class="lights"><b></b><b></b><b></b></div>';
const p = (x, y, text, css = '', cls = '') => `<div class="p ${cls}" style="left:${x}px;top:${y}px;${css}">${text}</div>`;
const face = (x, y, d, text) => `<div class="face" style="left:${x}px;top:${y}px;width:${d}px;height:${d}px;line-height:${d}px;font-size:${d * .42}px">${text}</div>`;
const CHAT = '혹시 시간 되실 때 이거 한번 봐주실 수 있을까요?', CHAT_EN = 'Could you take a look at this when you get a chance?';
const MAIL = '교수님, 내일 잠깐 찾아봬도 될까요?', MAIL_EN = 'Professor, would it be alright if I stopped by for a bit tomorrow?';
const CREW = '야 오늘 끝나고 한잔 ㄱ?', CREW_EN = "Yo, drinks after we're done today?";
const CODE = '이 함수 너무 길어. 적당히 나눠줘', CODE_EN = 'This function is too long. Break it up where it makes sense';
const PAPER = { x: 400, y: 560 };
const C = {
  init() {
    this.e = el('scene', stage); el('desk', this.e); this.w = el('', this.e); this.w.id = 'world';
    this.low = el('', this.w); this.low.style.cssText = 'position:absolute;left:0;top:0';
    const win = (x, y, w, h, html, dark, parent = this.w) => { const s = el('winshade', parent); s.style.cssText = `left:${x}px;top:${y}px;width:${w}px;height:${h}px`; const e = el('win' + (dark ? ' d' : ''), parent, html); e.style.cssText = s.style.cssText; return e; };
    // A chat with a colleague
    const people = [['M', 'Mina Park', 'The draft is in the folder'], ['D', 'Design team', 'New icons are up'], ['L', 'Prof. Lee', 'See you on Thursday'], ['F', 'Friday crew', 'That was a long week'], ['H', 'Mom', 'Did you eat?']];
    const chat = win(0, 0, 720, 450, `<div style="${G}left:0;top:0;bottom:0;width:204px;background:#F5F5F7"></div>${LIGHTS}
      <div style="${G}left:8px;top:48px;width:188px;height:48px;border-radius:9px;background:#E4E4E8"></div>` +
      people.map(([c, n, s], i) => face(17, 56 + i * 54, 32, c) + p(58, 54 + i * 54, n, 'font-size:13px', 'b6') + p(58, 71 + i * 54, s, 'font-size:12px', 'g')).join('') +
      `<div class="line" style="left:204px;right:0;top:44px"></div>` + p(224, 13, 'Mina Park', 'font-size:14px', 'b6') +
      p(0, 78, 'Today 9:41', 'left:204px;right:0;text-align:center;font-size:11px', 'g') + face(222, 108, 28, 'M') +
      `<div class="bub" style="left:260px;top:106px">Morning! How is the proposal going?</div><div class="bub me" style="right:20px;top:156px">Almost done. I just put it in our folder.</div>
      <div class="bub" id="fine" style="left:260px;top:206px">Nice, that was quick.</div>${face(222, 208, 28, 'M')}
      <div class="box" style="left:220px;right:16px;top:398px;height:36px"></div>`);
    this.field = new Typed(chat, 236, 406); this.sent = el('bub me', chat, CHAT_EN); this.sent.style.cssText = 'right:20px;top:256px;transform-origin:100% 100%';
    this.placeholder = el('p g', chat, 'Message'); this.placeholder.style.cssText = 'left:236px;top:406px;font-size:14px;line-height:20px';
    // A letter to a professor
    const mail = win(800, 0, 720, 450, LIGHTS + p(0, 12, 'Re: Thesis outline', 'left:0;right:0;text-align:center;font-size:14px', 'b6') + `<div class="line" style="left:0;right:0;top:44px"></div>` +
      face(28, 68, 36, 'L') + p(76, 66, 'Prof. Lee', 'font-size:14px', 'b6') + p(76, 85, 'to me', 'font-size:12px', 'g') + p(0, 68, 'Yesterday', 'left:auto;right:28px;font-size:12px', 'g') +
      p(76, 122, 'The outline reads well. I left a few comments on the\nsecond chapter, mostly about the experiments.', 'font-size:14px;line-height:22px') +
      p(76, 184, 'My office hours are on Tuesday and Thursday.', 'font-size:14px;line-height:22px') + p(76, 222, 'Lee', 'font-size:14px;line-height:22px') +
      `<div class="box" style="left:28px;right:28px;top:300px;height:134px;border-radius:12px"></div>` + p(48, 316, 'To: Prof. Lee', 'font-size:12.5px', 'g') + `<div class="line" style="left:48px;right:48px;top:346px"></div>`, true);
    this.mail = new Typed(mail, 48, 366);
    // Friends
    const crew = win(1600, 0, 720, 450, LIGHTS + p(0, 12, 'Friday crew', 'left:0;right:0;text-align:center;font-size:14px', 'b6') + `<div class="line" style="left:0;right:0;top:44px"></div>` +
      p(0, 66, '6:02 PM', 'left:0;right:0;text-align:center;font-size:11px', 'g') +
      face(28, 100, 28, 'J') + p(66, 88, 'Jun', 'font-size:11px', 'g') + `<div class="bub" style="left:66px;top:106px">That was a long week</div>` +
      face(28, 160, 28, 'S') + p(66, 148, 'Sora', 'font-size:11px', 'g') + `<div class="bub" style="left:66px;top:166px">I am never doing that again</div>` +
      `<div class="bub me" style="right:28px;top:218px">We made it though</div>` + face(28, 276, 28, 'J') + p(66, 264, 'Jun', 'font-size:11px', 'g') + `<div class="bub" style="left:66px;top:282px">So what now?</div>
      <div class="box" style="left:28px;right:28px;top:398px;height:36px"></div>`);
    this.crew = new Typed(crew, 48, 406);
    // A coding agent
    const mono = 'font-size:12.5px;line-height:21px';
    const code = win(1200, 560, 720, 450, LIGHTS + p(0, 12, 'agent · ~/api', 'left:0;right:0;text-align:center;font-size:13px', 'b6 mono') + `<div class="line" style="left:0;right:0;top:44px"></div>` +
      p(28, 62, '› Why is handle_request() so slow?', mono, 'mono') +
      p(28, 104, '· Read src/handler.py, 412 lines\n· Ran the tests, 48 passed', mono, 'mono g') +
      p(28, 162, 'It opens a new connection for every row. I moved that out of\nthe loop. The page now takes 90 ms, before 1.4 s.', mono, 'mono') +
      p(28, 222, '  - for row in rows:\n  -     db = connect()\n  + db = connect()\n  + for row in rows:', mono, 'mono g') +
      `<div class="line" style="left:20px;right:20px;top:384px"></div><div class="line" style="left:20px;right:20px;top:430px"></div>` + p(28, 397, '›', mono, 'mono g'), true, this.low);
    this.code = new Typed(code, 48, 397, 'font-size:13px;color:#EBEBED;'); this.code.e.classList.add('mono');
    // A paper
    const before = 'On prompts from the training domain, speculative decoding is 2.4 times faster than decoding with the target model alone. On prompts from outside of it, the speedup falls to 1.3. ';
    const marked = 'We attribute this gap largely to the fact that the draft model, being trained on the same corpus, is confident precisely where the target model is not, so speculative decoding helps least exactly when it is needed most.';
    const after = ' Figure 3 shows how often each token of a draft is accepted, by its distance from the last token that the target model has verified. The curves separate after the second token.';
    const more = 'We also vary the length of the draft. Longer drafts pay off as long as the two models agree, and cost more than they save as soon as they do not. A fixed length is therefore never the best choice across domains.';
    this.paper = win(PAPER.x, PAPER.y, 720, 450, `<div style="${G}left:0;right:0;top:0;height:44px;background:#F7F7F9"></div><div style="${G}left:0;right:0;top:44px;bottom:0;background:#E6E6E9"></div>
      <div style="${G}left:36px;right:36px;top:44px;bottom:0;background:#fff;box-shadow:0 0 12px rgba(0,0,0,.07)"></div>${LIGHTS}` +
      p(0, 12, 'draft-models.pdf', 'left:0;right:0;text-align:center;font-size:13px', 'b6') + p(0, 12, '6 / 14', 'left:auto;right:18px;font-size:12px', 'g') +
      `<div class="hls"></div><div class="paper" lang="en" style="left:86px;top:66px;width:548px;font-size:17px;font-weight:700;line-height:24px;text-align:left">4.2&ensp;Where the speedup goes</div>
      <div class="paper" lang="en" style="left:86px;top:100px;width:548px">${before}<span class="marked">${marked}</span>${after}</div>
      <div class="paper" lang="en" style="left:86px;top:270px;width:548px">${more}</div>`, false, this.low);
    const home = this.paper.getBoundingClientRect();
    const pieces = new Map();
    for (const r of this.paper.querySelector('.marked').getClientRects()) { const y = Math.round(r.top - home.top + (r.height - 20) / 2), q = pieces.get(y) ?? [1e9, 0]; pieces.set(y, [Math.min(q[0], r.left), Math.max(q[1], r.right)]); }
    this.rows = [...pieces].map(([y, [a, b]]) => ({ x: a - home.left, y, w: b - a }));
    this.hls = this.rows.map(r => { const h = el('hl', this.paper.querySelector('.hls')); h.style.cssText = `left:${r.x}px;top:${r.y}px;height:20px`; return h; });
    // What is typed
    this.chat = new Sentence(CHAT, CHAT_EN, { from: 0, to: 1, skip: STATES[CHAT].length });
    this.mailS = new Sentence(MAIL, MAIL_EN, { from: 9.52, to: 10.02, skip: STATES[MAIL].length - 8, seed: 3, gain: .8, pan: -.1 });
    this.crewS = new Sentence(CREW, CREW_EN, { from: 11.34, to: 11.84, skip: STATES[CREW].length - 8, seed: 8, gain: .8, pan: .1 });
    // Baro
    const line = 20 + 8;
    this.p1 = new Typing(this.w, CHAT_EN, 236 - 13, 406 + line, { come: -1, ready: -1, take: 8.4 });
    this.p2 = new Typing(this.w, MAIL_EN, 800 + 48 - 13, 366 + line, { come: 9.2, ready: 10.2, take: 13.8, dark: true, gain: .95 });
    this.p3 = new Typing(this.w, CREW_EN, 1600 + 48 - 13, 406 + line, { come: 11.0, ready: 12.0, take: 13.8, gain: .95 });
    this.p4 = new Typing(this.low, CODE_EN, 1200 + 48 - 13, 560 + 397 + line, { come: 12.4, ready: 13.0, take: 13.8, dark: true, gain: 0, scale: 13 / 14 });
    sound(9.0, 'send'); sound(9.0, 'return', .8);
    // The reading window
    this.r = new Reading(this.w, PAPER.x + 86 - 16, PAPER.y + this.rows.at(-1).y + 20 + 8);
    // The camera
    const [kx, ky] = this.p1.keyMiddle, on = (x, y, s = 2.6, sy = 556) => ({ x, y, sx: 360, sy, s });
    this.camera = new Camera([
      { t: 7.2, x: kx, y: ky, sx: 960, sy: 770, s: 8 },
      { t: 8.05, move: .85, ...on(236, 416), ease: bezier(.5, 0, .1, 1), grow: .006 },
      { t: 9.74, move: .44, ...on(848, 376), ease: inOut5, dip: .2, grow: .008 },
      { t: 11.54, move: .44, ...on(1648, 416), ease: inOut5, dip: .2, grow: .008 },
      { t: 13.5, move: .6, x: 1255, y: 505, sx: 960, sy: 440, s: .765, ease: bezier(.5, 0, .1, 1), grow: -.012 },
      { t: 15.0, move: .85, x: PAPER.x + 86, y: PAPER.y + 100, sx: 340, sy: 128, s: 2.26, ease: bezier(.6, 0, .15, 1), grow: .004 },
    ]);
    fast(7.2, 7.95, 10); fast(9.34, 9.7, 16); fast(11.14, 11.5, 16); fast(12.92, 13.42, 12); fast(14.2, 14.9, 12); fast(8.4, 8.65, 4); fast(9.0, 9.3, 4); fast(13.8, 14.1, 4);
    sound(7.2, 'zoom', 1, { dur: .7 }); sound(9.4, 'whip', 1, { pan: .5 }); sound(11.2, 'whip', 1, { pan: .5 }); sound(12.95, 'zoom', .8, { dur: .5 }); sound(14.25, 'zoom', .8, { dur: .6 });
    this.scrim = el('scrim', this.e);
    this.caption = new Caption(this.e, '#1D1D1F', [
      { t: 7.75, end: 13.0, text: 'To your' }, { t: 7.8, end: 9.42, after: 'To your ', text: 'team.' }, { t: 9.5, end: 11.22, after: 'To your ', text: 'professor.' }, { t: 11.3, end: 13.0, after: 'To your ', text: 'friends.' },
      { t: 13.2, end: 14.25, text: 'Every tone.' }, { t: 13.62, end: 14.27, after: 'Every tone. ', text: 'Every app.' },
      { t: 14.85, end: 16.12, text: 'Highlight English.' }, { t: 16.2, end: 17.3, text: 'Read Korean.' }, { t: 17.4, end: 19.2, stay: true, text: 'Hard terms, explained.' },
    ]);
    // The mouse
    const first = this.rows[0], last = this.rows.at(-1), X = PAPER.x, Y = PAPER.y;
    this.start = [X + first.x, Y + first.y + 10]; this.finish = [X + last.x + last.w, Y + last.y + 11];
    const [fx, fy] = this.finish;
    this.mouse = new Pointer(this.w, [
      { t: 14.5, x: this.start[0] + 60, y: this.start[1] + 210 }, { t: 14.98, x: this.start[0], y: this.start[1] }, { t: 15.02, x: this.start[0], y: this.start[1] },
      { t: 15.72, x: fx, y: fy, ease: inOut }, { t: 15.86, x: fx, y: fy }, { t: 16.3, x: fx + 46, y: fy - 6 }, { t: 18.12, x: fx + 46, y: fy - 6 }, { t: 18.56, x: this.r.x + 7.5, y: this.r.y + 8.5, ease: inOut }, { t: 19.2, x: this.r.x + 7.5, y: this.r.y + 8.5 },
    ], [[15.0, 15.74], [18.72, 18.84]], 1.2);
    sound(15.0, 'down', .6); sound(15.74, 'up', .6); sound(18.72, 'down', .7); sound(18.84, 'up', .7);
  },
  draw(t) {
    show(this.e, t >= 7.2 && t < 19.2); if (t < 7.2 || t >= 19.2) return;
    look(this.w, this.camera.at(t));
    // Seen from further away, the wall of windows leans back a little
    const lean = quint(span(t, 12.9, 13.6)) * (1 - inOut(span(t, 14.15, 14.85))), sway = t - 13.6;
    if (lean > 0) this.w.style.transform = `translate(960px,470px) perspective(2300px) rotateX(${(26 - 1.5 * sway) * lean}deg) rotateY(${(-17 + 3 * sway) * lean}deg) rotateZ(${(6 - .8 * sway) * lean}deg) translate(-960px,-470px) ` + this.w.style.transform;
    const rise = quint(span(t, 12.86, 13.6)); show(this.low, rise > 0); this.low.style.transform = `translateY(${lerp(260, 0, rise)}px)`;
    // Chat
    const taken = t >= 8.4, sent = t >= 9.0;
    this.field.set(sent ? '' : taken ? CHAT_EN : CHAT, !taken, sent ? blinking(t, 9.0) : taken ? blinking(t, 8.4) : blinking(t, 7.2));
    show(this.placeholder, sent); show(this.sent, sent);
    const up = spring(t - 9.0, .36, .2);
    this.sent.style.transform = `translateY(${lerp(142, 0, up)}px)`; this.sent.style.opacity = span(t, 9.0, 9.08);
    // Mail, friends, code
    const all = t >= 13.8, [m, mc] = this.mailS.isTyping(t), [c, cc] = this.crewS.isTyping(t);
    this.mail.set(all ? MAIL_EN : this.mailS.at(t), !all, mc); this.crew.set(all ? CREW_EN : this.crewS.at(t), !all, cc);
    this.code.set(all ? CODE_EN : CODE, !all, 1);
    for (const p of [this.p1, this.p2, this.p3, this.p4]) p.draw(t);
    // The highlight follows the mouse
    const [mx, my] = this.mouse.at(Math.min(t, 15.74)), n = this.rows.length;
    const row = t < 15.0 ? -1 : clamp(Math.floor((my - PAPER.y - this.rows[0].y) / 20), 0, n - 1);
    this.hls.forEach((h, i) => { const r = this.rows[i], x = mx - PAPER.x; h.style.width = (i < row ? r.w : i > row ? 0 : clamp(x - r.x, 0, r.w)) + 'px'; });
    this.r.draw(t); this.mouse.draw(t, t >= 14.5);
    this.scrim.style.opacity = span(t, 14.75, 15.0); this.caption.draw(t);
  },
};
class Reading extends Glass {
  constructor(parent, x, y) {
    super(parent, { reading: true }); this.x = x; this.y = y; this.words.style.width = '542px'; this.size(600, 150);
    const text = '이 차이는 상당 부분 draft 모델 때문이라고 본다. 같은 코퍼스로 학습했는데, 하필 target 모델이 확신하지 못하는 지점에서 draft 모델은 확신을 보인다. 그래서 speculative decoding은 가장 필요한 순간에 가장 도움이 안 된다.';
    this.words.innerHTML = text.split(' ').map(w => `<span>${w} </span>`).join('');
    this.spans = [...this.words.children];
    const terms = [['speculative decoding', '작은 모델이 토큰을 미리 뽑아 두면 큰 모델이 검증해 생성 속도를 높이는 기법'], ['draft 모델', '큰 모델(target)이 검증할 토큰을 먼저 제안하는 작은 모델']];
    const column = Math.ceil(widthOf(terms[0][0], 'font-size:12px;font-weight:600')) + 14;
    this.rule = el('rule', this.e); this.rule.style.cssText = 'left:16px;width:568px;top:90px';
    this.terms = terms.map(([a, b], i) => { const e = el('term', this.e, `<b>${a}</b><span style="left:${column}px">${b}</span>`); e.style.cssText = `left:16px;top:${98 + i * 20}px`; return e; });
    show(this.key, false); show(this.copy, true); this.copy.style.transform = 'translate(566px,116px)';
    this.box0 = this.spans.map(w => this.box(w));
    sound(16.05, 'open', .6); sound(17.0, 'term', .5); sound(17.2, 'term', .5, { n: 1 }); sound(18.36, 'hover', .5); sound(18.86, 'close', .8);
  }
  box(s) { const a = s.getBoundingClientRect(), b = this.words.getBoundingClientRect(); return { x: 16 + a.left - b.left, y: 12 + a.top - b.top, w: a.width, h: a.height }; }
  draw(t) {
    const come = 16.05, gone = 18.86; show(this.e, t >= come && t < gone + .2); if (t < come || t >= gone + .2) return;
    const b = away(span(t, gone, gone + .18)), a = clamp((t - come) / .12) * (1 - b), s = lerp(.94, 1, spring(t - come)) * (1 - .05 * b);
    this.opacity(a); put(this.e, this.x, this.y, s);
    // The words come in as they do from the model, a few at a time
    const n = Math.floor(span(t, 16.2, 16.95) * this.spans.length / 2) * 2 + (t >= 16.95 ? 1 : 0);
    this.spans.forEach((w, i) => { w.style.opacity = i < n ? 1 : 0; });
    const last = n ? this.box0[n - 1] : { x: 15, y: 12, w: 0 };
    show(this.cursor, t < 17.2); this.cursor.style.transform = `translate(${last.x + last.w - (n ? 2 : 0)}px,${last.y + 3.5}px)`;
    this.terms.forEach((e, i) => { const q = out(span(t, 17.0 + i * .2, 17.2 + i * .2)); e.style.opacity = q * (1 - b); e.style.transform = `translateY(${lerp(5, 0, q)}px)`; });
    this.rule.style.opacity = span(t, 16.95, 17.1) * (1 - b);
    this.copy.style.opacity = a * span(t, 17.0, 17.2);
    this.copy.children[1].style.opacity = 0;
    // The button on the corner
    const x = spring(t - 18.36, .3, .32); show(this.close, t >= 18.36);
    const press = 1 - .12 * span(t, 18.72, 18.78);
    this.close.style.opacity = clamp((t - 18.36) / .1) * (1 - b);
    this.close.style.transform = `translate(${3.8 - 10}px,${3.8 - 10}px) scale(${lerp(.4, 1, x) * press})`; this.close.style.transformOrigin = '50% 50%';
  }
}
class Pointer {
  constructor(parent, keys, presses = [], size = 1) {
    this.e = el('pointer', parent); this.e.style.cssText = `width:28px;height:40px;background-image:url(${ART.arrow.url})`; this.keys = keys; this.presses = presses; this.size = size;
  }
  at(t) {
    const i = Math.max(0, this.keys.findLastIndex(k => t >= k.t)), a = this.keys[i], b = this.keys[i + 1];
    if (!b) return [a.x, a.y];
    const p = (b.ease ?? inOut)(span(t, a.t, b.t)); return [lerp(a.x, b.x, p), lerp(a.y, b.y, p)];
  }
  draw(t, on) {
    show(this.e, on); if (!on) return;
    const [x, y] = this.at(t); let s = this.size;
    for (const [a, b] of this.presses) s *= 1 - .1 * span(t, a - .02, a + .05) * (1 - span(t, b, b + .1));
    this.e.style.opacity = span(t, this.keys[0].t, this.keys[0].t + .15); put(this.e, x - 4 * s, y - 2 * s, s);
  }
}
// ---------- 4. The models, and no connection
const PLANE = '지금 비행기 안이에요. 도착하면 연락드릴게요!', PLANE_EN = "I'm on a plane right now. I'll reach out once I arrive!";
const D = {
  init() {
    this.e = el('scene black', stage);
    this.w = el('o', this.e);
    // The menu bar
    this.bar = el('bar', this.w, `<div style="left:-200px;width:1500px;top:0;height:24px;background:rgba(255,255,255,.07)"></div>
      <div class="item" style="left:633px;top:2px;width:30px;height:20px;border-radius:5px;background:rgba(255,255,255,.2)"></div>
      <div style="left:638px;top:4.5px;width:20px;height:15px;border-radius:3.5px;background:#EDEDEE;color:#1C1C1E;font-size:11.5px;font-weight:700;line-height:14.5px;text-align:center">바</div>` +
      `<div class="wifi" style="left:714px;top:5.5px;width:17px;height:13px"></div><div class="nowifi" style="left:714px;top:4px;width:17px;height:16px"></div>
      <div class="battery" style="left:677px;top:6.5px;width:22px;height:11px"></div>
      <span style="left:748px;top:3.5px;line-height:17px;white-space:pre">Wed Dec 30  9:41 AM</span>`);
    const symbol = (cls, name) => { const e = this.bar.querySelector('.' + cls); e.innerHTML = icon(name); e.firstChild.style.cssText += 'left:0;top:0;width:100%;height:100%'; return e; };
    this.wifi = symbol('wifi', 'wifi'); this.nowifi = symbol('nowifi', 'wifi.slash'); symbol('battery', 'battery.75percent');
    this.item = this.bar.querySelector('.item');
    // The menu, row by row as in the app
    const rows = [['Translate while typing', 5.5, 'on'], ['Translate highlighted text', 29.5, 'on'], ['In PDFs and web pages too', 53.5, 'on in'], ['Explain technical terms', 77.5, 'on in'], 107,
      ['Other languages become Korean', 112.5, 'on'], ['Other languages become English', 136.5, ''], 166, ['Translated by', 171.5, 'off'], ['Claude Opus 5.6: the most natural', 195.5, 'on in'],
      ['Gemini Helium: a little quicker', 219.5, 'in'], ['Hy-MT3 7B on this Mac: private, works offline', 243.5, 'in'], 273, ['Return or Tab inserts the translation', 278.5, 'off'], ['Esc keeps the original', 302.5, 'off'],
      ['↑ or ↓ switches the last word between 해 and go', 326.5, 'off'], 356, ['Baro 2.1', 361.5, 'off']];
    this.menu = el('menu', this.w); this.menu.style.height = '391px'; this.menuAt = [527, 26]; this.rows = [];
    for (const r of rows) {
      if (typeof r === 'number') { el('sep', this.menu).style.top = r + 'px'; continue; }
      const e = el('row ' + r[2].replace('on', ''), this.menu, `${r[2].startsWith('on') ? icon('checkmark.menu') : ''}<span>${r[0]}</span>`); e.style.top = r[1] + 'px';
      if (!r[2].includes('off')) this.rows.push([e, r[1]]);
    }
    // What the menu offers, in words
    this.lines = [['Claude.', 19.22, 355], ['Gemini.', 19.8, 495], ['Or your own Mac.', 20.4, 635]].map(([text, t, y]) => {
      const box = el('o', this.e); box.style.cssText = `left:140px;top:${y - 14}px;width:960px;height:160px;overflow:hidden`; const word = el('o big', box, text); word.style.cssText = 'font-size:120px;line-height:150px'; return { word, t, text };
    });
    // A letter, written on a plane
    this.letter = el('', this.w); this.letter.style.cssText = 'position:absolute;left:0;top:0';
    const css = 'left:232px;top:74px;width:640px;height:276px', s = el('winshade', this.letter); s.style.cssText = css + ';box-shadow:0 20px 60px rgba(0,0,0,.5)';
    const mail = el('win d', this.letter, LIGHTS + p(0, 12, 'New message', 'left:0;right:0;text-align:center;font-size:14px', 'b6') + `<div class="line" style="left:0;right:0;top:44px"></div>` +
      p(28, 57, 'To:  <span style="color:#EBEBED">Sam Carter</span>', 'font-size:13px', 'g') + `<div class="line" style="left:28px;right:28px;top:84px"></div>`); mail.style.cssText = css;
    this.field = new Typed(mail, 28, 106);
    this.s = new Sentence(PLANE, PLANE_EN, { from: 22.22, to: 22.62, skip: STATES[PLANE].length - 6, seed: 4, gain: .8 });
    this.glass = new Typing(this.letter, PLANE_EN, 232 + 28 - 13, 74 + 106 + 28, { come: 22.2, ready: 22.8, dark: true, note: 'Letsur cannot be reached, using Hy-MT3 7B on this Mac', noteAt: 22.24 });
    const start = { x: 0, y: 0, sx: 0, sy: 0, s: 2.1, grow: .005 };
    this.camera = new Camera([{ t: 19.2, ...start }, { t: 21.6, move: .32, x: 722.5, y: 12, sx: 960, sy: 540, s: 20, ease: bezier(.5, 0, .1, 1) }, { t: 22.24, move: .4, x: 114, y: 0, sx: 0, sy: 0, s: 2.4, ease: bezier(.6, 0, .1, 1), grow: .012 }]);
    fast(21.28, 21.55, 12); fast(21.86, 22.18, 12); sound(19.2, 'drop', .7); sound(19.22, 'open', .4); sound(19.8, 'tick', .7); sound(20.4, 'tick', .7, { n: 1 });
    sound(21.28, 'zoom', .8, { dur: .3 }); sound(21.6, 'off', 1); sound(21.84, 'zoom', .6, { dur: .32 });
    this.caption = new Caption(this.e, '#F5F5F7', [{ t: 22.16, end: 99, stay: true, text: 'Offline?' }, { t: 22.8, end: 99, stay: true, after: 'Offline? ', text: 'It keeps working.' }]);
    this.mouse = new Pointer(this.w, [{ t: 19.05, x: 648, y: 13 }, { t: 19.22, x: 648, y: 13 }, { t: 19.52, x: 668, y: 235, ease: inOut }, { t: 19.68, x: 668, y: 235 }, { t: 19.86, x: 668, y: 259 }, { t: 20.28, x: 668, y: 259 }, { t: 20.46, x: 668, y: 283 }]);
  },
  draw(t) {
    show(this.e, t >= 19.2 && t < 24); if (t < 19.2 || t >= 24) return;
    look(this.w, this.camera.at(t));
    const gone = span(t, 21.22, 21.36), open = spring(t - 19.2, .3, .16);
    show(this.menu, gone < 1); this.menu.style.opacity = clamp((t - 19.18) / .08) * (1 - gone);
    this.menu.style.transformOrigin = '30% 0'; this.menu.style.transform = `translate(${this.menuAt[0]}px,${this.menuAt[1]}px) scale(${lerp(.96, 1, open)})`;
    this.item.style.opacity = gone < 1 ? 1 : 0;
    const [, my] = this.mouse.at(t), y = my - this.menuAt[1];
    for (const [e, top] of this.rows) e.style.background = y >= top && y < top + 24 ? 'rgba(255,255,255,.17)' : 'none';
    this.mouse.draw(t, t < 21.36); if (gone > 0) this.mouse.e.style.opacity = 1 - gone;
    // The words: white while the mouse is on their row
    this.lines.forEach((l, i) => {
      const next = this.lines[i + 1]?.t ?? 99, a = quint(span(t, l.t, l.t + .45)), b = inOut(span(t, 21.14 + i * .03, 21.32 + i * .03)), dim = inOut(span(t, next, next + .18));
      l.word.style.transform = `translateY(${lerp(150, 0, a) - 150 * b}px) rotate(${lerp(4, 0, a)}deg)`; l.word.style.opacity = (1 - b) * (t >= l.t ? 1 : 0);
      const g = Math.round(lerp(245, 108, dim)); l.word.style.color = `rgb(${g},${g},${g + 2})`;
    });
    // The connection goes
    const off = t >= 21.6, kick = Math.exp(-(t - 21.6) * 16);
    show(this.wifi, !off); show(this.nowifi, off); if (off) this.nowifi.style.transform = `scale(${1 + .16 * kick})`; this.nowifi.style.opacity = lerp(1, .5, span(t, 21.66, 21.8));
    show(this.letter, t >= 21.6);
    const [, c] = this.s.isTyping(t); this.field.set(this.s.at(t) || STATES[PLANE][STATES[PLANE].length - 7], true, c);
    this.glass.draw(t); this.caption.draw(t);
  },
};

// ---------- 5. Baro
const E = {
  init() {
    this.e = el('scene light', stage);
    const K = 270, css = `font-size:${K}px;line-height:${K * 1.2}px;font-weight:600;letter-spacing:-.035em`, P = 4;
    this.wide = widthOf('바로', css); this.left = 960 - this.wide / 2; this.top = 268;
    this.typed = new Typed(this.e, this.left, this.top, css);
    this.typed.t.style.cssText = `text-decoration-thickness:${K / 24}px;text-underline-offset:${K * .19}px`; this.typed.c.style.cssText = 'display:none';
    this.caret = el('o', this.e); this.caret.style.cssText = `width:12px;height:${K * 1.02}px;border-radius:6px;background:var(--ink)`;
    this.times = [24.3, 24.5, 24.7, 24.9]; this.widths = STATES['바로'].map(s => widthOf(s, css)); this.times.forEach((t, i) => sound(t, 'key', 1.15, { n: i }));
    const roll = text => { const e = el('o big', this.e); e.style.cssText = css + ``; e.innerHTML = [...text].map(c => `<span style="display:inline-block;transform-origin:50% 90%">${c}</span>`).join(''); return e; };
    this.old = roll('바로'); this.name = roll('Baro'); this.nameWide = widthOf('Baro', css);
    this.holder = el('o', this.e); put(this.holder, this.left, this.top + K * 1.2 + 34, P);
    this.glass = new Typing(this.holder, 'Right away', -13, 0, { come: 25.2, ready: 25.2, take: 25.8, home: -18 });
    this.tag = el('o', this.e, 'Right away'); this.tag.style.cssText = 'font-size:68px;line-height:84px;letter-spacing:-.02em;color:#6E6E73';
    this.small = el('o', this.e, 'Baro for Mac. The translations are real, the waiting is shortened.'); this.small.style.cssText = 'font-size:24px;line-height:30px;color:#98989D;letter-spacing:-.005em';
    this.smallWide = widthOf(this.small.textContent, 'font-size:24px;letter-spacing:-.005em');
    sound(25.8, 'chord'); this.P = P; this.K = K;
    this.tagWide = widthOf('Right away', 'font-size:68px;letter-spacing:-.02em;font-weight:500');
    fast(25.8, 26.1, 6);
  },
  draw(t) {
    show(this.e, t >= 24); if (t < 24) return;
    const n = this.times.filter(x => x <= t).length, sent = t >= 25.8, K = this.K;
    show(this.typed.e, !sent); this.typed.set(n ? STATES['바로'][n - 1] : '', true, 0);
    show(this.old, sent && t < 26.2); show(this.name, sent);
    const letters = (e, left, move) => { e.style.transform = `translate(${left}px,${this.top}px)`; [...e.children].forEach((c, i) => move(c, i)); };
    letters(this.old, this.left, (c, i) => { const b = inOut(span(t, 25.78 + i * .02, 25.98 + i * .02)); c.style.transform = `translateY(${-K * .6 * b}px) rotate(${-5 * b}deg)`; c.style.opacity = 1 - b; });
    letters(this.name, 960 - this.nameWide / 2, (c, i) => { const a = spring(t - 25.82 - i * .03, .45, .2); c.style.transform = `translateY(${lerp(K * .5, 0, a)}px) rotate(${lerp(8, 0, a)}deg)`; c.style.opacity = clamp((t - 25.82 - i * .03) / .1); });
    // The caret that has been there from the first second
    const from = this.left + (n ? this.widths[n - 1] : 0) + 8, to = 960 + this.nameWide / 2 + 14, last = n ? this.times[n - 1] : 24;
    this.caret.style.transform = `translate(${lerp(from, to, settle(span(t, 25.8, 26.15)))}px,${this.top + K * .07}px)`;
    this.caret.style.opacity = sent ? blinking(t, 26.3) : blinking(t, last);
    this.glass.draw(t); if (sent) { show(this.glass.words, false); this.glass.opacity(1 - span(t, 25.8, 25.9)); }
    // The words leave the glass and stay
    const q = settle(span(t, 25.8, 26.2)), s0 = 14 * this.P / 68; show(this.tag, sent);
    const x0 = this.left, y0 = this.top + K * 1.2 + 34 + 8 * this.P + (20 * this.P - 84 * s0) / 2;
    this.tag.style.fontWeight = Math.round(lerp(400, 500, q));
    this.tag.style.transform = `translate(${lerp(x0, 960 - this.tagWide / 2, q)}px,${lerp(y0, this.top + K * 1.2 + 62, q)}px) scale(${lerp(s0, 1, q)})`;
    const o = out(span(t, 26.5, 27.0)); this.small.style.opacity = o; put(this.small, 960 - this.smallWide / 2, lerp(996, 988, o));
  },
};

const SCENES = [A, B, C, D, E];
for (const s of SCENES) s.init();
function seek(t) { for (const s of SCENES) s.draw(t); return 1; }
const sounds = () => JSON.stringify({ end: END, sounds: SOUNDS.sort((a, b) => a.t - b.t), fast: FAST });
seek(0);
// How many pictures a frame needs so that its motion blur looks smooth: one for every 4 pixels that anything moves
function blur(a, b) {
  let n = 1;
  for (const [from, to, k] of FAST) if (b > from && a < to) n = Math.max(n, k);
  const s = a < 4.8 ? A : a >= 7.2 && a < 19.2 ? C : a >= 19.2 && a < 24 ? D : null;
  if (s) {
    const [x0, y0, s0] = s.camera.at(a), [x1, y1, s1] = s.camera.at(b);
    for (const [u, v] of [[-960, -540], [960, -540], [-960, 540], [960, 540]]) n = Math.max(n, Math.hypot((x0 + u / s0 - x1) * s1 - u, (y0 + v / s0 - y1) * s1 - v) / 4);
  }
  return Math.min(72, Math.ceil(n));
}
