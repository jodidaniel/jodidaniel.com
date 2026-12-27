/*
 * Color sets for the section bands: a review aid for the preview sites only.
 *
 * It does nothing unless the page is served from a preview host
 * (preview-*.jodidaniel.com) or a local build, so the launched site never
 * shows it. Each set is a block of --band-* values in assets/css/dot.css
 * (`html[data-colors=<id>]`); "paint" is the stylesheet's default.
 *
 * ?colors=<id> picks a set from a link. Choosing one keeps it in the address
 * bar and in every link to another page of the site, so a shared link opens
 * the same colors on the home page and on /work/, /career/, /built/ and
 * /writing/. Remove this file and its include (_includes/color-sets.html)
 * once a set is chosen.
 */
(function () {
    var host = window.location.hostname;
    if (!/^preview-[a-z0-9-]+\.jodidaniel\.com$/.test(host) && host !== 'localhost' && host !== '127.0.0.1') { return; }

    var SETS = [
        { id: 'paint', label: 'Paint', note: 'ochre, Prussian blue, viridian', sw: ['#c4923a', '#1e4a6d', '#2c6e62', '#efe6ee', '#7fa79d'] },
        { id: 'sea', label: 'Sea', note: 'slate, sea glass, deep teal', sw: ['#b7cdd0', '#23405a', '#3b6470', '#e7eef1', '#8fb0b8'] },
        { id: 'earth', label: 'Earth', note: 'olive, ochre, umber', sw: ['#c4923a', '#6b6a3a', '#7a5236', '#e8ebdc', '#aba270'] },
        { id: 'quiet', label: 'Quiet', note: 'pale fields, colored headings', sw: ['#f4ecdb', '#e6eef5', '#e4f0ec', '#f1eaf0', '#e9f1ee'] }
    ];
    var KEY = 'colors';
    var HIDE_KEY = 'jd-color-sets-hidden';
    var root = document.documentElement;

    function find(id) {
        for (var i = 0; i < SETS.length; i++) { if (SETS[i].id === id) { return SETS[i]; } }
        return null;
    }
    function fromUrl() {
        var m = /[?&]colors=([a-z]+)/.exec(window.location.search) || /#colors-([a-z]+)/.exec(window.location.hash);
        return m && find(m[1]) ? m[1] : 'paint';
    }

    // Internal page links carry the choice; in-page (#...) links and files are left alone.
    function carry(id) {
        Array.prototype.forEach.call(document.querySelectorAll('a[href]'), function (a) {
            var raw = a.getAttribute('href');
            if (!raw || raw.charAt(0) === '#') { return; }
            var url;
            try { url = new URL(raw, window.location.href); } catch (e) { return; }
            if (url.origin !== window.location.origin || /\.[a-z0-9]+$/i.test(url.pathname)) { return; }
            url.searchParams.set(KEY, id);
            a.setAttribute('href', url.pathname + url.search + url.hash);
        });
    }

    function apply(id, updateUrl) {
        if (id === 'paint') { root.removeAttribute('data-colors'); } else { root.setAttribute('data-colors', id); }
        if (updateUrl && window.history && window.history.replaceState) {
            var url = new URL(window.location.href);
            url.searchParams.set(KEY, id);
            if (/^#colors-/.test(url.hash)) { url.hash = ''; }
            window.history.replaceState(null, '', url.pathname + url.search + url.hash);
        }
        carry(id);
        Array.prototype.forEach.call(document.querySelectorAll('.cs-set'), function (b) {
            b.setAttribute('aria-pressed', b.getAttribute('data-set') === id ? 'true' : 'false');
        });
    }

    var current = fromUrl();
    apply(current, false);

    var css = [
        '.cs-panel{position:fixed;left:1rem;bottom:1rem;z-index:60;max-width:calc(100vw - 2rem);background:#fff;color:#0e1f1b;border:2px solid #0e1f1b;border-radius:1rem;padding:.6rem .75rem .7rem;font:600 .82rem/1.25 "Mona Sans",sans-serif;box-shadow:0 6px 24px rgba(14,31,27,.18)}',
        '.cs-panel[hidden],.cs-open[hidden]{display:none}',
        '.cs-top{display:flex;align-items:center;justify-content:space-between;gap:1rem;margin-bottom:.45rem}',
        '.cs-top b{font-weight:800}',
        '.cs-row{display:flex;flex-wrap:wrap;gap:.4rem}',
        '.cs-panel button,.cs-open{font:inherit;color:#0e1f1b;cursor:pointer}',
        '.cs-set{display:flex;flex-direction:column;align-items:flex-start;gap:.3rem;border:1.5px solid #0e1f1b;border-radius:.6rem;background:#fff;padding:.4rem .55rem;text-align:left}',
        '.cs-set[aria-pressed=true]{background:#0e1f1b;color:#fff}',
        '.cs-sw{display:flex;gap:2px}',
        '.cs-sw i{display:block;width:.9rem;height:.9rem;border-radius:2px;box-shadow:inset 0 0 0 1px rgba(14,31,27,.25)}',
        '.cs-set small{font-weight:500;font-size:.72rem;opacity:.85}',
        '.cs-hide{border:0;background:none;text-decoration:underline;padding:.15rem .3rem}',
        '.cs-open{position:fixed;left:1rem;bottom:1rem;z-index:60;border:2px solid #0e1f1b;border-radius:99px;background:#fff;padding:.45rem .85rem;font:700 .82rem/1 "Mona Sans",sans-serif;box-shadow:0 4px 16px rgba(14,31,27,.18)}',
        '.cs-panel button:focus-visible,.cs-open:focus-visible{outline:3px solid #ff5530;outline-offset:2px}',
        '@media (max-width:560px){.cs-set small{display:none}.cs-panel{left:.5rem;right:.5rem;bottom:.5rem;max-width:none;padding:.45rem .55rem .55rem}.cs-row{flex-wrap:nowrap;gap:.3rem}.cs-set{flex:1 1 0;min-width:0;padding:.3rem .4rem;gap:.2rem}.cs-sw i{width:.55rem;height:.55rem}.cs-top{margin-bottom:.3rem}}'
    ].join('');
    var style = document.createElement('style');
    style.textContent = css;
    document.head.appendChild(style);

    var panel = document.createElement('div');
    panel.className = 'cs-panel';
    panel.setAttribute('role', 'region');
    panel.setAttribute('aria-label', 'Color sets (preview only)');
    var top = document.createElement('div');
    top.className = 'cs-top';
    top.innerHTML = '<span><b>Color sets</b> · preview only</span>';
    var hide = document.createElement('button');
    hide.type = 'button';
    hide.className = 'cs-hide';
    hide.textContent = 'Hide';
    top.appendChild(hide);
    panel.appendChild(top);
    var row = document.createElement('div');
    row.className = 'cs-row';
    SETS.forEach(function (set) {
        var b = document.createElement('button');
        b.type = 'button';
        b.className = 'cs-set';
        b.setAttribute('data-set', set.id);
        b.setAttribute('aria-pressed', set.id === current ? 'true' : 'false');
        var sw = document.createElement('span');
        sw.className = 'cs-sw';
        sw.setAttribute('aria-hidden', 'true');
        set.sw.forEach(function (c) { var i = document.createElement('i'); i.style.background = c; sw.appendChild(i); });
        var name = document.createElement('span');
        name.textContent = set.label;
        var note = document.createElement('small');
        note.textContent = set.note;
        b.appendChild(sw);
        b.appendChild(name);
        b.appendChild(note);
        b.addEventListener('click', function () { current = set.id; apply(current, true); });
        row.appendChild(b);
    });
    panel.appendChild(row);

    var open = document.createElement('button');
    open.type = 'button';
    open.className = 'cs-open';
    open.textContent = 'Colors';
    open.setAttribute('aria-label', 'Show the color sets (preview only)');

    function setHidden(h, focus) {
        panel.hidden = h;
        open.hidden = !h;
        try { window.sessionStorage.setItem(HIDE_KEY, h ? '1' : ''); } catch (e) { /* storage off: fine */ }
        if (focus) { (h ? open : hide).focus(); }
    }
    hide.addEventListener('click', function () { setHidden(true, true); });
    open.addEventListener('click', function () { setHidden(false, true); });
    panel.addEventListener('keydown', function (e) { if (e.key === 'Escape') { setHidden(true, true); } });

    document.body.appendChild(panel);
    document.body.appendChild(open);
    var wasHidden = false;
    try { wasHidden = window.sessionStorage.getItem(HIDE_KEY) === '1'; } catch (e) { wasHidden = false; }
    setHidden(wasHidden, false);
})();
