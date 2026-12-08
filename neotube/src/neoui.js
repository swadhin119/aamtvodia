// NeoUI — NeoTube X's own browsing interface, built only on the official YouTube Data API v3.
// Home (hero + rails), search with filters, channel pages, local library (history / favourites /
// watch later / following / piano songs), and the watch page side panel (details, up next, comments).
(function () {
  const SECTIONS = {
    trending: { label: '🔥 Trending', chart: '' },
    music: { label: '🎵 Music', chart: '10' },
    piano: { label: '🎹 Piano covers & tutorials', q: 'piano cover tutorial' },
    gaming: { label: '🎮 Gaming', chart: '20' },
    film: { label: '🎬 Film & Animation', chart: '1' },
    anime: { label: '⚔ Anime OST', q: 'anime ost' },
    entertainment: { label: '✨ Entertainment', chart: '24' },
    comedy: { label: '😂 Comedy', chart: '23' },
    tech: { label: '🔬 Science & Tech', chart: '28' },
    sports: { label: '⚽ Sports', chart: '17' },
    news: { label: '📰 News', chart: '25' },
    education: { label: '📚 Education', chart: '27' },
    lofi: { label: '☕ Lo-fi & chill', q: 'lofi chill mix' },
    following: { label: '⭐ From channels you follow', following: true }
  };
  const fmtNum = n => { n = +n || 0; return n >= 1e9 ? (n / 1e9).toFixed(1) + 'B' : n >= 1e6 ? (n / 1e6).toFixed(1) + 'M' : n >= 1e3 ? (n / 1e3).toFixed(1) + 'K' : String(n); };
  const fmtDur = iso => { const m = /PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?/.exec(iso || ''); if (!m || iso === 'P0D') return 'LIVE'; const [h, mi, se] = [+m[1] || 0, +m[2] || 0, +m[3] || 0]; return (h ? h + ':' + String(mi).padStart(2, '0') : mi) + ':' + String(se).padStart(2, '0'); };
  const ago = d => { const s = (Date.now() - new Date(d)) / 1000; for (const [k, n] of [[31536000, 'year'], [2592000, 'month'], [604800, 'week'], [86400, 'day'], [3600, 'hour'], [60, 'minute']]) if (s >= k) { const v = Math.floor(s / k); return `${v} ${n}${v > 1 ? 's' : ''} ago`; } return 'just now'; };
  const decode = t => { const d = document.createElement('textarea'); d.innerHTML = t || ''; return d.value; };
  function el(tag, cls, props, ...kids) {
    const e = document.createElement(tag); if (cls) e.className = cls;
    if (props) for (const [k, v] of Object.entries(props)) { if (k === 'style') e.style.cssText = v; else if (k.startsWith('on')) e[k] = v; else if (k in e) e[k] = v; else e.setAttribute(k, v); }
    for (const k of kids.flat()) if (k != null && k !== false) e.append(k);
    return e;
  }
  const norm = (it) => {
    const sn = it.snippet || {}, st = it.statistics || {};
    const id = typeof it.id === 'string' ? it.id : (it.id && it.id.videoId) || (sn.resourceId && sn.resourceId.videoId);
    const th = sn.thumbnails || {};
    return {
      id, title: decode(sn.title), channel: sn.channelTitle || sn.videoOwnerChannelTitle || '', channelId: sn.channelId || sn.videoOwnerChannelId || '',
      thumb: (th.medium || th.high || th.default || {}).url || (id ? `https://i.ytimg.com/vi/${id}/mqdefault.jpg` : ''),
      thumbHi: (th.maxres || th.standard || th.high || th.medium || {}).url || (id ? `https://i.ytimg.com/vi/${id}/hqdefault.jpg` : ''),
      published: sn.publishedAt, desc: sn.description || '', tags: sn.tags || [],
      views: st.viewCount, likes: st.likeCount, comments: st.commentCount, duration: it.contentDetails && it.contentDetails.duration, live: sn.liveBroadcastContent === 'live'
    };
  };

  function create(ctx) {
    // ctx: { neo, S(), save(patch), toast(msg), play(video, queue, opts), tutorial(video), pianoSongs() }
    const root = document.getElementById('views');
    const cache = new Map();
    async function api(endpoint, params, ttl = 10 * 60e3) {
      const key = endpoint + JSON.stringify(params);
      const c = cache.get(key); if (c && Date.now() - c.t < ttl) return c.v;
      // persistent cache for the expensive home rails
      const ls = ttl > 30 * 60e3 ? localStorage.getItem('neo.api.' + key) : null;
      if (ls) { try { const j = JSON.parse(ls); if (Date.now() - j.t < ttl) { cache.set(key, j); return j.v; } } catch {} }
      const v = await ctx.neo.ytApi(endpoint, params);
      if (!v.error) { const rec = { t: Date.now(), v }; cache.set(key, rec); if (ttl > 30 * 60e3) try { localStorage.setItem('neo.api.' + key, JSON.stringify(rec)); } catch {} }
      return v;
    }
    async function details(ids) {
      ids = ids.filter(Boolean); if (!ids.length) return [];
      const r = await api('videos', { part: 'snippet,statistics,contentDetails', id: ids.slice(0, 50).join(','), maxResults: 50 });
      if (r.error) return [];
      const by = new Map(r.items.map(x => [x.id, norm(x)])); return ids.map(i => by.get(i)).filter(Boolean);
    }
    const region = () => ctx.S().api.region || 'IN';
    async function chart(categoryId, pageToken) {
      const r = await api('videos', { part: 'snippet,statistics,contentDetails', chart: 'mostPopular', regionCode: region(), maxResults: 24, ...(categoryId ? { videoCategoryId: categoryId } : {}), ...(pageToken ? { pageToken } : {}) });
      if (r.error) return { error: r.error, items: [] };
      return { items: r.items.map(norm), next: r.nextPageToken };
    }
    async function search(q, opts = {}, pageToken, ttl) {
      const r = await api('search', { part: 'snippet', q, type: 'video', maxResults: 24, regionCode: region(), ...(opts.order ? { order: opts.order } : {}), ...(opts.duration ? { videoDuration: opts.duration } : {}), ...(pageToken ? { pageToken } : {}) }, ttl);
      if (r.error) return { error: r.error, items: [] };
      return { items: await details(r.items.map(x => x.id.videoId)), next: r.nextPageToken };
    }
    async function uploads(channelId, max = 24) {
      const c = await api('channels', { part: 'contentDetails', id: channelId }, 6 * 3600e3);
      const pl = c.items && c.items[0] && c.items[0].contentDetails.relatedPlaylists.uploads; if (!pl) return [];
      const r = await api('playlistItems', { part: 'snippet', playlistId: pl, maxResults: max });
      if (r.error) return [];
      return details(r.items.map(x => x.snippet.resourceId.videoId));
    }

    // ---------------- local library ----------------
    const LIB_KEY = 'neo.lib';
    const lib = (() => { try { return Object.assign({ history: [], fav: [], later: [], follow: [] }, JSON.parse(localStorage.getItem(LIB_KEY) || '{}')); } catch { return { history: [], fav: [], later: [], follow: [] }; } })();
    const saveLib = () => localStorage.setItem(LIB_KEY, JSON.stringify(lib));
    const slim = v => ({ id: v.id, title: v.title, channel: v.channel, channelId: v.channelId, thumb: v.thumb, duration: v.duration, views: v.views, at: Date.now() });
    const inList = (k, id) => lib[k].some(x => x.id === id);
    function toggleList(k, v) {
      if (inList(k, v.id)) lib[k] = lib[k].filter(x => x.id !== v.id); else lib[k].unshift(slim(v));
      lib[k] = lib[k].slice(0, 500); saveLib(); return inList(k, v.id);
    }
    function addHistory(v) { lib.history = [slim(v), ...lib.history.filter(x => x.id !== v.id)].slice(0, 300); saveLib(); }
    const following = id => lib.follow.some(x => x.id === id);
    function toggleFollow(ch) { if (following(ch.id)) lib.follow = lib.follow.filter(x => x.id !== ch.id); else lib.follow.unshift(ch); saveLib(); return following(ch.id); }

    // ---------------- view history ----------------
    const stack = []; let pos = -1, current = null;
    function go(view, arg, push = true) {
      if (push) { stack.splice(pos + 1); stack.push({ view, arg }); pos = stack.length - 1; }
      current = { view, arg };
      document.querySelectorAll('#dock [data-view]').forEach(b => b.classList.toggle('active', b.dataset.view === view));
      ctx.onView && ctx.onView(view);
      root.scrollTop = 0;
      return ({ home, search: searchPage, channel, library, setup })[view](arg);
    }
    const back = () => { if (pos > 0) { pos--; const s = stack[pos]; go(s.view, s.arg, false); } };
    const forward = () => { if (pos < stack.length - 1) { pos++; const s = stack[pos]; go(s.view, s.arg, false); } };
    const reload = () => { cache.clear(); if (current) go(current.view, current.arg, false); };

    // ---------------- building blocks ----------------
    const hasKey = () => !!(ctx.S().api.key || '').trim();
    function card(v, list, opts = {}) {
      const S = ctx.S();
      const c = el('div', 'vcard', { tabIndex: 0 });
      const th = el('div', 'vthumb', null,
        el('img', null, { src: v.thumb, loading: 'lazy', alt: '', draggable: false }),
        v.duration ? el('span', 'vdur' + (v.live ? ' live' : ''), { textContent: v.live ? '● LIVE' : fmtDur(v.duration) }) : null,
        el('div', 'vplay', { textContent: '▶' }),
        el('div', 'vquick', null,
          el('button', null, { title: 'Watch later', textContent: inList('later', v.id) ? '✓' : '⏱', onclick: e => { e.stopPropagation(); const on = toggleList('later', v); e.target.textContent = on ? '✓' : '⏱'; ctx.toast(on ? 'Added to Watch later' : 'Removed from Watch later'); } }),
          el('button', null, { title: 'Piano tutorial', textContent: '🎹', onclick: e => { e.stopPropagation(); ctx.tutorial(v, list); } })));
      const meta = el('div', 'vmeta', null,
        el('div', 'vtitle', { textContent: v.title, title: v.title }),
        el('div', 'vchan', { textContent: v.channel, onclick: e => { e.stopPropagation(); if (v.channelId) go('channel', v.channelId); } }),
        S.ui.showStats && (v.views || v.published) ? el('div', 'vstats', { textContent: [v.views ? fmtNum(v.views) + ' views' : '', v.published ? ago(v.published) : ''].filter(Boolean).join(' · ') }) : null);
      c.append(th, meta);
      c.onclick = () => ctx.play(v, list);
      c.onkeydown = e => { if (e.key === 'Enter') ctx.play(v, list); };
      if (opts.rank) th.append(el('span', 'vrank', { textContent: '#' + opts.rank }));
      // subtle 3D tilt on hover
      c.onmousemove = e => { const r = c.getBoundingClientRect(); const x = (e.clientX - r.left) / r.width - 0.5, y = (e.clientY - r.top) / r.height - 0.5; c.style.transform = `perspective(700px) rotateY(${x * 6}deg) rotateX(${-y * 6}deg) translateY(-3px)`; };
      c.onmouseleave = () => { c.style.transform = ''; };
      return c;
    }
    const skeletons = n => Array.from({ length: n }, () => el('div', 'vcard skel', null, el('div', 'vthumb'), el('div', 'vmeta', null, el('div', 'sk1'), el('div', 'sk2'))));
    function rail(title, loader, opts = {}) {
      const track = el('div', 'rail-track', null, skeletons(6));
      const sec = el('section', 'rail', null,
        el('div', 'rail-head', null, el('h3', null, { textContent: title }),
          el('div', 'rail-nav', null,
            opts.more ? el('button', 'chip', { textContent: 'See all', onclick: opts.more }) : null,
            el('button', 'chip', { textContent: '◀', onclick: () => track.scrollBy({ left: -track.clientWidth * 0.9, behavior: 'smooth' }) }),
            el('button', 'chip', { textContent: '▶', onclick: () => track.scrollBy({ left: track.clientWidth * 0.9, behavior: 'smooth' }) }))),
        track);
      loader().then(r => {
        if (r.error || !r.items.length) { if (opts.keepEmpty) track.replaceChildren(el('div', 'empty-note', { textContent: r.error ? '⚠ ' + r.error : (opts.empty || 'Nothing here yet.') })); else sec.remove(); return; }
        track.replaceChildren(...r.items.map((v, i) => card(v, r.items, { rank: opts.ranked ? i + 1 : 0 })));
      });
      return sec;
    }
    function grid(loadPage, emptyText) {
      const g = el('div', 'vgrid', null, skeletons(12));
      const sentinel = el('div', 'sentinel');
      let next = null, loading = false, first = true, all = [];
      async function more() {
        if (loading || (!first && !next)) return; loading = true;
        const r = await loadPage(next);
        if (first) g.replaceChildren(); first = false;
        if (r.error) g.append(el('div', 'empty-note', { textContent: '⚠ ' + r.error }));
        else if (!r.items.length && !all.length) g.append(el('div', 'empty-note', { textContent: emptyText || 'No results.' }));
        all.push(...r.items); r.items.forEach(v => g.append(card(v, all)));
        next = r.next; loading = false;
      }
      new IntersectionObserver(es => es.some(e => e.isIntersecting) && more(), { root, rootMargin: '600px' }).observe(sentinel);
      more();
      return el('div', null, null, g, sentinel);
    }
    const page = (...kids) => { const p = el('div', 'page-in', null, ...kids); root.replaceChildren(p); return p; };

    // ---------------- pages ----------------
    function setup() {
      page(el('div', 'setup', null,
        el('div', 'setup-orb'),
        el('h1', null, null, 'Welcome to ', el('b', null, { textContent: 'NeoTube X' })),
        el('p', 'lead', { textContent: 'This app runs on the official YouTube Data API. Add your free API key once and your futuristic YouTube is ready.' }),
        el('ol', 'steps', null,
          el('li', null, null, 'Open ', el('b', null, { textContent: 'console.cloud.google.com' }), ' and create a project'),
          el('li', null, null, 'APIs & Services → Library → enable ', el('b', null, { textContent: 'YouTube Data API v3' })),
          el('li', null, null, 'Credentials → ', el('b', null, { textContent: 'Create credentials → API key' }), ' → copy it')),
        el('form', 'setup-form', {
          onsubmit: async e => {
            e.preventDefault(); const k = e.target.querySelector('input').value.trim(); if (!k) return;
            const st = e.target.querySelector('.st'); st.textContent = 'Connecting…';
            await ctx.save({ api: { key: k } }); cache.clear();
            const r = await ctx.neo.ytApi('videos', { part: 'id', chart: 'mostPopular', maxResults: 1, regionCode: region() });
            if (r.error) { st.textContent = '❌ ' + r.error; return; }
            st.textContent = '✅ Connected!'; ctx.toast('YouTube API connected 🚀'); setTimeout(() => go('home'), 500);
          }
        }, el('input', null, { placeholder: 'Paste your API key (AIza…)', type: 'password', spellcheck: false }), el('button', 'btn', { textContent: 'Connect ⚡' }), el('div', 'st')),
        el('p', 'hint', { textContent: 'The key stays only on this PC. Free quota ≈ 100 searches/day; home rails are cached to save quota. Meanwhile you can paste any YouTube link in the search bar to play it.' })));
    }

    function home() {
      if (!hasKey()) return go('setup', null, false);
      const S = ctx.S();
      const hero = el('section', 'hero skel-hero');
      const chips = el('div', 'chips-row', null, Object.entries(SECTIONS).filter(([k]) => S.ui.sections.includes(k)).map(([k, s]) =>
        el('button', 'chip', { textContent: s.label, onclick: () => s.q ? go('search', { q: s.q }) : document.getElementById('rail-' + k)?.scrollIntoView({ behavior: 'smooth' }) })));
      const rails = [];
      for (const k of S.ui.sections) {
        const s = SECTIONS[k]; if (!s) continue;
        let loader;
        if (s.following) { if (!lib.follow.length) continue; loader = async () => { const lists = await Promise.all(lib.follow.slice(0, 6).map(c => uploads(c.id, 6))); return { items: lists.flat().sort((a, b) => new Date(b.published) - new Date(a.published)).slice(0, 24) }; }; }
        else if (s.q) loader = () => search(s.q, {}, null, 6 * 3600e3);
        else loader = () => chart(s.chart);
        const r = rail(s.label + (s.chart === '' ? ' in ' + region() : ''), loader, { ranked: k === 'trending', more: s.q ? () => go('search', { q: s.q }) : null });
        r.id = 'rail-' + k; rails.push(r);
      }
      if (lib.history.length) rails.splice(1, 0, rail('⏯ Continue watching', async () => ({ items: lib.history.slice(0, 20) })));
      page(S.ui.hero ? hero : null, chips, ...rails);
      if (S.ui.hero) chart('').then(r => {
        if (!r.items.length) { hero.remove(); return; }
        const pool = r.items.slice(0, 8); let i = 0;
        const show = () => {
          const v = pool[i % pool.length];
          hero.classList.remove('skel-hero');
          hero.replaceChildren(
            el('div', 'hero-bg', { style: `background-image:url("${v.thumbHi}")` }),
            el('div', 'hero-scan'),
            el('div', 'hero-body', null,
              el('div', 'hero-tag', { textContent: `#${(i % pool.length) + 1} TRENDING · ${region()}` }),
              el('h1', null, { textContent: v.title }),
              el('div', 'hero-meta', { textContent: `${v.channel} · ${fmtNum(v.views)} views · ${fmtDur(v.duration)}` }),
              el('div', 'hero-btns', null,
                el('button', 'btn big', { textContent: '▶ Play', onclick: () => ctx.play(v, pool) }),
                el('button', 'btn ghost big', { textContent: '🎹 Piano tutorial', onclick: () => ctx.tutorial(v, pool) }),
                el('button', 'btn ghost big', { textContent: inList('later', v.id) ? '✓ Later' : '⏱ Later', onclick: e => { e.target.textContent = toggleList('later', v) ? '✓ Later' : '⏱ Later'; } }))),
            el('div', 'hero-dots', null, pool.map((_, j) => el('i', j === i % pool.length ? 'on' : '', { onclick: () => { i = j; show(); } }))));
        };
        show();
        clearInterval(home._t); home._t = setInterval(() => { if (!document.body.contains(hero)) return clearInterval(home._t); i++; show(); }, 9000);
      });
    }

    function searchPage(arg) {
      if (!hasKey()) return go('setup', null, false);
      const opts = { order: arg.order || '', duration: arg.duration || '' };
      const f = (label, key, val) => el('button', 'chip' + (opts[key] === val ? ' on' : ''), { textContent: label, onclick: () => go('search', { ...arg, [key]: val }) });
      page(el('div', 'page-head', null, el('h2', null, null, 'Results for ', el('b', null, { textContent: arg.q }))),
        el('div', 'chips-row', null,
          el('span', 'chips-lbl', { textContent: 'SORT' }), f('Relevance', 'order', ''), f('Newest', 'order', 'date'), f('Most viewed', 'order', 'viewCount'), f('Top rated', 'order', 'rating'),
          el('span', 'chips-lbl', { textContent: 'LENGTH' }), f('Any', 'duration', ''), f('< 4 min', 'duration', 'short'), f('4–20 min', 'duration', 'medium'), f('> 20 min', 'duration', 'long')),
        grid(next => search(arg.q, opts, next)));
    }

    async function channel(id) {
      const p = page(el('div', 'ch-head skel-hero'));
      const r = await api('channels', { part: 'snippet,statistics,brandingSettings,contentDetails', id }, 3600e3);
      const c = r.items && r.items[0];
      if (!c) { p.replaceChildren(el('div', 'empty-note', { textContent: r.error ? '⚠ ' + r.error : 'Channel not found' })); return; }
      const sn = c.snippet, st = c.statistics, banner = c.brandingSettings && c.brandingSettings.image && c.brandingSettings.image.bannerExternalUrl;
      const ch = { id, title: sn.title, thumb: (sn.thumbnails.medium || sn.thumbnails.default).url };
      const followBtn = el('button', 'btn' + (following(id) ? ' ghost' : ''), { textContent: following(id) ? '✓ Following' : '+ Follow', onclick: () => { const on = toggleFollow(ch); followBtn.textContent = on ? '✓ Following' : '+ Follow'; followBtn.classList.toggle('ghost', on); ctx.toast(on ? `Following ${ch.title} — new videos show on Home` : 'Unfollowed'); } });
      p.replaceChildren(
        el('div', 'ch-head', null,
          el('div', 'ch-banner', { style: banner ? `background-image:url("${banner}=w2120-fcrop64=1,00005a57ffffa5a8-k-c0xffffffff-no-nd-rj")` : '' }),
          el('div', 'ch-info', null, el('img', 'ch-ava', { src: ch.thumb, alt: '' }),
            el('div', null, null, el('h1', null, { textContent: sn.title }),
              el('div', 'ch-stats', { textContent: `${st.hiddenSubscriberCount ? '' : fmtNum(st.subscriberCount) + ' subscribers · '}${fmtNum(st.videoCount)} videos · ${fmtNum(st.viewCount)} views` })),
            followBtn)),
        el('p', 'ch-desc', { textContent: (sn.description || '').slice(0, 400) }),
        el('h3', 'sec-title', { textContent: 'Latest uploads' }),
        grid(async next => {
          const pl = c.contentDetails.relatedPlaylists.uploads;
          const r2 = await api('playlistItems', { part: 'snippet', playlistId: pl, maxResults: 24, ...(next ? { pageToken: next } : {}) });
          if (r2.error) return { error: r2.error, items: [] };
          return { items: await details(r2.items.map(x => x.snippet.resourceId.videoId)), next: r2.nextPageToken };
        }));
    }

    async function library(tab = 'history') {
      const tabs = [['history', '⏯ History'], ['fav', '❤ Favourites'], ['later', '⏱ Watch later'], ['follow', '⭐ Following'], ['songs', '🎹 Piano songs']];
      const body = el('div');
      page(el('div', 'page-head', null, el('h2', null, null, 'Your ', el('b', null, { textContent: 'Library' })), el('span', 'hint', { textContent: 'Stored only on this PC' })),
        el('div', 'chips-row', null, tabs.map(([k, l]) => el('button', 'chip' + (k === tab ? ' on' : ''), { textContent: l, onclick: () => go('library', k) }))), body);
      if (tab === 'follow') {
        if (!lib.follow.length) return body.append(el('div', 'empty-note', { textContent: 'Open a channel (click its name on any video) and press + Follow.' }));
        body.append(el('div', 'follow-grid', null, lib.follow.map(c => el('div', 'follow', { onclick: () => go('channel', c.id) }, el('img', null, { src: c.thumb, alt: '' }), el('b', null, { textContent: c.title })))));
      } else if (tab === 'songs') {
        const songs = await ctx.pianoSongs();
        if (!songs.length) return body.append(el('div', 'empty-note', { textContent: 'No piano songs yet. Open a video, press 🎹 Piano tutorial → ⏺ Rec, and save it.' }));
        body.append(el('div', 'song-cards', null, songs.map(s => el('div', 'song-card', null,
          el('div', 'sc-wave', null, s.notes.slice(0, 40).map(n => el('i', null, { style: `height:${12 + (n.m % 24) * 2}px` }))),
          el('b', null, { textContent: s.name }), el('small', null, { textContent: `${Math.floor(s.duration / 60)}:${String(Math.floor(s.duration % 60)).padStart(2, '0')} · ${s.notes.length} notes` }),
          el('div', 'btn-row', null, el('button', 'btn sm', { textContent: '🎓 Learn', onclick: () => ctx.learnSong(s, 'practice') }), el('button', 'btn ghost sm', { textContent: '▶ Play', onclick: () => ctx.learnSong(s, 'play') }))))));
      } else {
        const list = lib[tab];
        if (!list.length) return body.append(el('div', 'empty-note', { textContent: { history: 'Nothing watched yet.', fav: 'Tap ❤ on a video to add it here.', later: 'Tap ⏱ on any video card to save it for later.' }[tab] }));
        const g = el('div', 'vgrid', null, list.map(v => card(v, list)));
        body.append(el('div', 'btn-row', { style: 'margin:0 0 14px' }, el('button', 'btn ghost sm', { textContent: 'Clear ' + tab, onclick: () => { lib[tab] = []; saveLib(); go('library', tab, false); } })), g);
      }
    }

    // ---------------- watch side panel ----------------
    async function watchPanel(v, queue, side) {
      const full = (await details([v.id]))[0] || v;
      Object.assign(v, full);
      addHistory(v);
      const S = ctx.S();
      const chRow = el('div', 'w-chan', null, el('div', 'w-ava'), el('div', null, null, el('b', null, { textContent: v.channel }), el('small', null, { textContent: '' })));
      chRow.onclick = () => v.channelId && go('channel', v.channelId);
      const favBtn = el('button', 'btn ghost sm', { textContent: inList('fav', v.id) ? '❤ Saved' : '♡ Favourite', onclick: () => { favBtn.textContent = toggleList('fav', v) ? '❤ Saved' : '♡ Favourite'; } });
      const laterBtn = el('button', 'btn ghost sm', { textContent: inList('later', v.id) ? '✓ Later' : '⏱ Later', onclick: () => { laterBtn.textContent = toggleList('later', v) ? '✓ Later' : '⏱ Later'; } });
      const desc = el('div', 'w-desc collapsed', { textContent: v.desc || 'No description.' });
      const tabsBody = el('div', 'w-tabbody');
      const tabBtns = [['next', 'Up next'], ['comments', 'Comments'], ['channel', 'More from channel']]
        .filter(([k]) => !(k === 'comments' && S.focus.comments))
        .map(([k, l]) => el('button', 'chip', { textContent: l, onclick: () => showTab(k) }));
      const autoplay = el('label', 'w-auto', null, el('input', null, { type: 'checkbox', checked: S.ui.autoplay, onchange: e => ctx.save({ ui: { autoplay: e.target.checked } }) }), 'Autoplay');
      side.replaceChildren(
        el('h2', 'w-title', { textContent: v.title }),
        el('div', 'w-stats', null,
          el('span', null, { textContent: '👁 ' + fmtNum(v.views) }), el('span', null, { textContent: '👍 ' + fmtNum(v.likes) }), el('span', null, { textContent: '💬 ' + fmtNum(v.comments) }),
          v.published ? el('span', null, { textContent: '🕒 ' + ago(v.published) }) : null),
        chRow,
        el('div', 'btn-row w-actions', null,
          el('button', 'btn sm', { textContent: '🎹 Piano tutorial', onclick: () => ctx.tutorial(v, queue, true) }),
          favBtn, laterBtn,
          el('button', 'btn ghost sm', { textContent: '⧉ Link', onclick: () => navigator.clipboard.writeText('https://youtu.be/' + v.id).then(() => ctx.toast('Link copied')) })),
        desc, el('button', 'linkish', { textContent: 'Show more', onclick: e => { desc.classList.toggle('collapsed'); e.target.textContent = desc.classList.contains('collapsed') ? 'Show more' : 'Show less'; } }),
        el('div', 'w-tabs', null, tabBtns, autoplay), tabsBody);
      api('channels', { part: 'snippet,statistics', id: v.channelId }, 3600e3).then(r => {
        const c = r.items && r.items[0]; if (!c) return;
        chRow.querySelector('.w-ava').style.backgroundImage = `url("${(c.snippet.thumbnails.default || {}).url}")`;
        chRow.querySelector('small').textContent = c.statistics.hiddenSubscriberCount ? '' : fmtNum(c.statistics.subscriberCount) + ' subscribers';
      });
      function showTab(k) {
        tabBtns.forEach(b => b.classList.toggle('on', b.textContent === { next: 'Up next', comments: 'Comments', channel: 'More from channel' }[k]));
        tabsBody.replaceChildren(el('div', 'empty-note', { textContent: 'Loading…' }));
        if (k === 'next') {
          const q = (queue || []).filter(x => x.id !== v.id);
          if (q.length) tabsBody.replaceChildren(...q.slice(0, 30).map(x => mini(x, queue)));
          else uploads(v.channelId, 15).then(list => tabsBody.replaceChildren(...list.filter(x => x.id !== v.id).map(x => mini(x, list))));
        } else if (k === 'channel') {
          uploads(v.channelId, 20).then(list => tabsBody.replaceChildren(...list.filter(x => x.id !== v.id).map(x => mini(x, list))));
        } else {
          api('commentThreads', { part: 'snippet', videoId: v.id, maxResults: 40, order: 'relevance', textFormat: 'plainText' }).then(r => {
            if (r.error) return tabsBody.replaceChildren(el('div', 'empty-note', { textContent: /disabled/i.test(r.error) ? 'Comments are turned off for this video.' : '⚠ ' + r.error }));
            tabsBody.replaceChildren(...r.items.map(t => { const c = t.snippet.topLevelComment.snippet; return el('div', 'cmt', null, el('img', null, { src: c.authorProfileImageUrl, alt: '' }), el('div', null, null, el('b', null, { textContent: c.authorDisplayName }), el('small', null, { textContent: ' · ' + ago(c.publishedAt) + (c.likeCount ? ' · 👍 ' + fmtNum(c.likeCount) : '') }), el('p', null, { textContent: c.textDisplay }))); }));
          });
        }
      }
      showTab('next');
      return v;
    }
    function mini(v, list) {
      return el('div', 'mini', { onclick: () => ctx.play(v, list) },
        el('div', 'mini-th', { style: `background-image:url("${v.thumb}")` }, v.duration ? el('span', 'vdur', { textContent: fmtDur(v.duration) }) : null),
        el('div', null, null, el('b', null, { textContent: v.title }), el('small', null, { textContent: v.channel + (v.views ? ' · ' + fmtNum(v.views) : '') })));
    }
    async function firstResult(q) { const r = await search(q); return r.items[0] || null; }
    async function videoById(id) { return (await details([id]))[0] || { id, title: 'YouTube video', channel: '', thumb: `https://i.ytimg.com/vi/${id}/mqdefault.jpg` }; }

    return { go, back, forward, reload, watchPanel, firstResult, videoById, SECTIONS, hasKey, cacheClear: () => { cache.clear(); Object.keys(localStorage).filter(k => k.startsWith('neo.api.')).forEach(k => localStorage.removeItem(k)); } };
  }
  window.NeoUI = { create, SECTIONS };
})();
