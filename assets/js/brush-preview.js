/*
 * Brushstroke ideas for the hero: a review aid for the preview sites only.
 *
 * It does nothing unless the page is served from a preview host
 * (preview-*.jodidaniel.com) or a local build, so the launched site never
 * shows it. Remove this file and its <script> tag in _layouts/home.html once
 * a brush idea is chosen (or none is).
 *
 * ?brush=<idea>&paint=<color> picks one from a link; the choice is also kept
 * in the URL as it changes, so the address bar can be shared.
 * The ideas come from the "brushstroke tops" mockups.
 */
(function () {
    var host = window.location.hostname;
    if (!/^preview-[a-z0-9-]+\.jodidaniel\.com$/.test(host) && host !== 'localhost' && host !== '127.0.0.1') { return; }

    var hero = document.getElementById('about');
    var h1 = hero && hero.querySelector('.masthead h1');
    if (!h1) { return; }

    var reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    var SVGNS = 'http://www.w3.org/2000/svg';

    var IDEAS = [
        { id: 'none', label: 'No brush' },
        { id: 'swipe', label: 'Swipe' },
        { id: 'underline', label: 'Underline' },
        { id: 'circle', label: 'Photo circle' },
        { id: 'paint', label: 'Paint it yourself' }
    ];
    var PAINTS = [
        { id: 'teal', c: '#2c6e62', label: 'Teal' },
        { id: 'blue', c: '#1e4a6d', label: 'Prussian blue' },
        { id: 'indigo', c: '#3b4a7a', label: 'Indigo' },
        { id: 'aubergine', c: '#5a3558', label: 'Aubergine' },
        { id: 'ochre', c: '#c4923a', label: 'Ochre', ink: true },
        { id: 'verdigris', c: '#7fa79d', label: 'Verdigris', ink: true }
    ];

    var css = [
        '.bp-panel{position:fixed;left:1rem;bottom:1rem;z-index:50;max-width:calc(100vw - 2rem);background:#fff;color:var(--ink);border:2px solid var(--ink);border-radius:1rem;padding:.55rem .7rem;font:600 .82rem/1.2 var(--body-font);box-shadow:0 6px 24px rgba(14,31,27,.18)}',
        '.bp-panel[data-open=false] .bp-body{display:none}',
        '.bp-top{display:flex;align-items:center;justify-content:space-between;gap:.75rem}',
        '.bp-top b{font-weight:800}',
        '.bp-top small{font-weight:600;color:var(--muted)}',
        '.bp-toggle{font:inherit;border:0;background:none;color:inherit;cursor:pointer;padding:.15rem .3rem;text-decoration:underline}',
        '.bp-row{display:flex;flex-wrap:wrap;gap:.35rem;margin-top:.5rem}',
        '.bp-row button{font:inherit;border:1.5px solid var(--ink);border-radius:99px;background:#fff;color:var(--ink);padding:.3rem .7rem;cursor:pointer}',
        '.bp-row button[aria-pressed=true]{background:var(--ink);color:#fff}',
        '.bp-sw button{width:1.6rem;height:1.6rem;padding:0;border:0;background:var(--c);outline-offset:2px}',
        '.bp-sw button[aria-pressed=true]{background:var(--c);outline:2.5px solid var(--ink)}',
        '.bp-paint{fill:none;stroke:var(--bp-paint);stroke-linecap:round;stroke-dasharray:1;stroke-dashoffset:1}',
        '.bp-go .bp-paint{animation:bp-paint var(--d,1.4s) cubic-bezier(.6,.05,.3,1) var(--w,.1s) forwards}',
        '@keyframes bp-paint{to{stroke-dashoffset:0}}',
        '.bp-still .bp-paint{stroke-dashoffset:0;animation:none}',
        /* swipe: one stroke behind each word, the name in the paper color */
        '.bp-swipe .masthead h1 .w{position:relative;isolation:isolate;width:max-content}',
        '.bp-swipe .masthead h1 .w+.w{margin-top:.06em}',
        '.bp-swipe .masthead h1{color:var(--bp-on);margin-bottom:.14em}',
        '.bp-swipe .bp-s{position:absolute;left:-.14em;top:-.02em;width:calc(100% + .34em);height:1.02em;z-index:-1;overflow:visible}',
        /* underline: one long stroke under the name */
        '.bp-u{display:block;width:min(100%,34rem);height:clamp(1.4rem,3vw,2.4rem);margin-top:.55rem;overflow:visible}',
        /* circle: an open loop drawn round the photo */
        '.bp-circle .plate{position:relative}',
        '.bp-c{position:absolute;left:-11%;top:-8%;width:122%;height:116%;pointer-events:none;overflow:visible}',
        /* paint it yourself */
        '.bp-paintme #about{position:relative;touch-action:pan-y;cursor:crosshair;-webkit-user-select:none;user-select:none}',
        '.bp-paintme #about .hero-field{position:relative;z-index:1}',
        '.bp-cv{position:absolute;inset:0;width:100%;height:100%;z-index:0;pointer-events:none}',
        '.bp-hint{display:inline-block;margin-top:.75rem;font-weight:600;font-size:.9rem;color:var(--muted)}',
        '@media (max-width:760px){.bp-panel{left:.5rem;right:.5rem;bottom:.5rem}}'
    ].join('\n');
    var style = document.createElement('style');
    style.textContent = css;
    document.head.appendChild(style);

    /* Rough edges, so a stroke reads as paint and not as a vector line. */
    var defs = document.createElementNS(SVGNS, 'svg');
    defs.setAttribute('width', '0');
    defs.setAttribute('height', '0');
    defs.setAttribute('aria-hidden', 'true');
    defs.style.position = 'absolute';
    defs.innerHTML = '<defs>' +
        '<filter id="bp-rough" filterUnits="userSpaceOnUse" x="-300" y="-300" width="1600" height="720"><feTurbulence type="fractalNoise" baseFrequency="0.018 0.09" numOctaves="3" seed="7" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="22"/></filter>' +
        '<filter id="bp-rough2" filterUnits="userSpaceOnUse" x="-300" y="-300" width="1600" height="720"><feTurbulence type="fractalNoise" baseFrequency="0.012 0.11" numOctaves="3" seed="23" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="30"/></filter>' +
        '<filter id="bp-rough3" filterUnits="userSpaceOnUse" x="-50" y="-50" width="200" height="200"><feTurbulence type="fractalNoise" baseFrequency="0.05" numOctaves="3" seed="4" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="6"/></filter>' +
        '</defs>';
    document.body.appendChild(defs);

    function stroke(cls, viewBox, filter, d, width, extra) {
        var s = document.createElementNS(SVGNS, 'svg');
        s.setAttribute('class', 'bp-added ' + cls);
        s.setAttribute('viewBox', viewBox);
        s.setAttribute('preserveAspectRatio', 'none');
        s.setAttribute('aria-hidden', 'true');
        s.setAttribute('focusable', 'false');
        s.innerHTML = '<g filter="url(#' + filter + ')"><path class="bp-paint" pathLength="1" d="' + d + '" stroke-width="' + width + '"' + (extra || '') + '/></g>';
        return s;
    }

    var root = document.documentElement;
    var state = { brush: 'none', paint: 'teal' };
    var params = new URLSearchParams(window.location.search);
    if (IDEAS.some(function (i) { return i.id === params.get('brush'); })) { state.brush = params.get('brush'); }
    if (PAINTS.some(function (p) { return p.id === params.get('paint'); })) { state.paint = params.get('paint'); }

    var painter = null;

    function clear() {
        Array.prototype.forEach.call(document.querySelectorAll('.bp-added'), function (el) { el.parentNode.removeChild(el); });
        root.classList.remove('bp-swipe', 'bp-underline', 'bp-circle', 'bp-paintme', 'bp-go', 'bp-still');
        if (painter) { painter.stop(); painter = null; }
    }

    function apply() {
        clear();
        var p = PAINTS.filter(function (x) { return x.id === state.paint; })[0];
        root.style.setProperty('--bp-paint', p.c);
        root.style.setProperty('--bp-on', p.ink ? 'var(--ink)' : '#fff');
        var b = state.brush;
        if (b === 'swipe') {
            root.classList.add('bp-swipe');
            var paths = ['M30 60 C 260 34, 640 86, 970 50', 'M970 58 C 700 84, 320 30, 30 62'];
            Array.prototype.forEach.call(h1.querySelectorAll('.w'), function (w, i) {
                var s = stroke('bp-s', '0 0 1000 120', i % 2 ? 'bp-rough2' : 'bp-rough', paths[i % 2], 118, ' style="--w:' + (0.1 + i * 0.55) + 's;--d:.9s"');
                w.insertBefore(s, w.firstChild);
            });
        } else if (b === 'underline') {
            root.classList.add('bp-underline');
            h1.parentNode.insertBefore(stroke('bp-u', '0 0 1000 60', 'bp-rough2', 'M20 34 C 280 14, 620 52, 980 26', 34), h1.nextSibling);
        } else if (b === 'circle') {
            var plate = hero.querySelector('.plate');
            if (plate) {
                root.classList.add('bp-circle');
                plate.appendChild(stroke('bp-c', '0 0 100 100', 'bp-rough3', 'M62 4 C 90 6, 99 30, 98 52 C 97 80, 78 97, 50 97 C 20 97, 3 78, 3 50 C 3 22, 22 3, 52 3 C 58 3, 64 4, 70 6', 2.4, ' style="--d:1.6s"'));
            }
        } else if (b === 'paint') {
            root.classList.add('bp-paintme');
            painter = paintYourself(p.c);
        }
        if (reduce) { root.classList.add('bp-still'); } else {
            void root.offsetWidth;
            root.classList.add('bp-go');
        }
        sync();
    }

    function paintYourself(color) {
        var cv = document.createElement('canvas');
        cv.className = 'bp-added bp-cv';
        cv.setAttribute('aria-hidden', 'true');
        hero.insertBefore(cv, hero.firstChild);
        var hint = document.createElement('span');
        hint.className = 'bp-added bp-hint';
        hint.textContent = 'Drag across the top to paint.';
        h1.parentNode.appendChild(hint);
        var cx = cv.getContext('2d'), last = null, timer = null, n = 0;
        var palette = [color].concat(PAINTS.filter(function (x) { return x.c !== color; }).slice(0, 2).map(function (x) { return x.c; }));
        function size() { var r = hero.getBoundingClientRect(), d = Math.min(window.devicePixelRatio || 1, 2); cv.width = r.width * d; cv.height = r.height * d; cx.setTransform(d, 0, 0, d, 0, 0); }
        function blob(x, y, c, w) { cx.fillStyle = c; for (var i = 0; i < 5; i++) { cx.beginPath(); cx.ellipse(x + (Math.random() - 0.5) * w * 0.5, y + (Math.random() - 0.5) * w * 0.7, w * (0.35 + Math.random() * 0.3), w * (0.22 + Math.random() * 0.22), Math.random() * 3, 0, 7); cx.fill(); } }
        function seg(a, b, c, w) { var dd = Math.hypot(b.x - a.x, b.y - a.y), st = Math.max(1, Math.round(dd / 5)); for (var i = 0; i <= st; i++) { blob(a.x + (b.x - a.x) * i / st, a.y + (b.y - a.y) * i / st, c, w); } }
        function pos(e) { var r = cv.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top }; }
        function intro() {
            clearInterval(timer); size();
            var r = hero.getBoundingClientRect(), nr = h1.getBoundingClientRect();
            var w = Math.max(16, nr.height * 0.06), ny = nr.bottom - r.top + w * 0.7, x0 = nr.left - r.left - w, len = Math.max(nr.width * 1.05, 200);
            var t = 0, prev = null;
            function at(tt) { return { x: x0 + len * tt, y: ny + nr.height * 0.035 * Math.sin(tt * 5.5) }; }
            if (reduce) { for (t = 0; t <= 1; t += 0.01) { var q = at(t); if (prev) { seg(prev, q, color, w); } prev = q; } return; }
            timer = setInterval(function () { var q = at(t); if (prev) { seg(prev, q, color, w); } prev = q; t += 0.025; if (t > 1) { clearInterval(timer); } }, 16);
        }
        function down(e) { if (e.target.closest('a,button')) { return; } last = pos(e); n++; }
        function move(e) {
            if (!last || (e.pointerType === 'mouse' && !e.buttons)) { if (e.pointerType === 'mouse') { last = null; } return; }
            var q = pos(e); seg(last, q, palette[(n - 1) % palette.length], Math.max(18, hero.clientWidth * 0.03)); last = q;
        }
        function up() { last = null; }
        hero.addEventListener('pointerdown', down);
        hero.addEventListener('pointermove', move);
        ['pointerup', 'pointercancel', 'pointerleave'].forEach(function (t) { hero.addEventListener(t, up); });
        window.addEventListener('resize', intro);
        intro();
        return {
            stop: function () {
                clearInterval(timer);
                hero.removeEventListener('pointerdown', down);
                hero.removeEventListener('pointermove', move);
                ['pointerup', 'pointercancel', 'pointerleave'].forEach(function (t) { hero.removeEventListener(t, up); });
                window.removeEventListener('resize', intro);
            }
        };
    }

    /* The control. Built with DOM calls, no markup strings. */
    var panel = document.createElement('div');
    panel.className = 'bp-panel';
    panel.setAttribute('role', 'region');
    panel.setAttribute('aria-label', 'Brush ideas (preview only)');
    panel.setAttribute('data-open', window.matchMedia('(max-width: 760px)').matches ? 'false' : 'true');
    var top = document.createElement('div');
    top.className = 'bp-top';
    var title = document.createElement('span');
    var tb = document.createElement('b'); tb.textContent = 'Brush ideas ';
    var ts = document.createElement('small'); ts.textContent = 'preview only';
    title.appendChild(tb); title.appendChild(ts);
    var toggle = document.createElement('button');
    toggle.type = 'button';
    toggle.className = 'bp-toggle';
    top.appendChild(title); top.appendChild(toggle);
    var body = document.createElement('div');
    body.className = 'bp-body';
    var ideaRow = document.createElement('div');
    ideaRow.className = 'bp-row';
    ideaRow.setAttribute('role', 'group');
    ideaRow.setAttribute('aria-label', 'Brush idea');
    var paintRow = document.createElement('div');
    paintRow.className = 'bp-row bp-sw';
    paintRow.setAttribute('role', 'group');
    paintRow.setAttribute('aria-label', 'Paint color');
    IDEAS.forEach(function (i) {
        var btn = document.createElement('button');
        btn.type = 'button'; btn.textContent = i.label; btn.dataset.brush = i.id;
        btn.addEventListener('click', function () { state.brush = i.id; apply(); });
        ideaRow.appendChild(btn);
    });
    PAINTS.forEach(function (p) {
        var btn = document.createElement('button');
        btn.type = 'button'; btn.dataset.paint = p.id; btn.title = p.label;
        btn.setAttribute('aria-label', p.label);
        btn.style.setProperty('--c', p.c);
        btn.addEventListener('click', function () { state.paint = p.id; apply(); });
        paintRow.appendChild(btn);
    });
    var replay = document.createElement('button');
    replay.type = 'button'; replay.textContent = 'Replay';
    replay.addEventListener('click', apply);
    ideaRow.appendChild(replay);
    body.appendChild(ideaRow); body.appendChild(paintRow);
    panel.appendChild(top); panel.appendChild(body);
    toggle.addEventListener('click', function () {
        panel.setAttribute('data-open', panel.getAttribute('data-open') === 'true' ? 'false' : 'true');
        sync();
    });
    document.body.appendChild(panel);

    function sync() {
        var open = panel.getAttribute('data-open') === 'true';
        toggle.textContent = open ? 'Hide' : 'Show';
        toggle.setAttribute('aria-expanded', String(open));
        Array.prototype.forEach.call(ideaRow.querySelectorAll('[data-brush]'), function (b) { b.setAttribute('aria-pressed', String(b.dataset.brush === state.brush)); });
        Array.prototype.forEach.call(paintRow.querySelectorAll('button'), function (b) { b.setAttribute('aria-pressed', String(b.dataset.paint === state.paint)); });
        var u = new URL(window.location.href);
        u.searchParams.set('brush', state.brush);
        u.searchParams.set('paint', state.paint);
        window.history.replaceState(window.history.state, '', u);
    }

    /* The name's dot waits for the web font; draw once the page has settled. */
    if (document.fonts && document.fonts.ready) { document.fonts.ready.then(apply, apply); } else { apply(); }
})();
