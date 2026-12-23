/* Online (internet) multiplayer transport for Meme Nakal Star.
 * Uses free public MQTT brokers over secure WebSocket as a relay, so no own server is needed.
 * Every message is AES-GCM encrypted with a key derived from the room code, and the topic is a
 * hash of the code, so people listening on the public broker can neither find nor read a room.
 *
 * Built for bad mobile networks:
 *  - connects to several brokers at once and keeps reconnecting each one in the background;
 *  - game messages are numbered, acknowledged and re-sent until they arrive, and delivered in order;
 *  - short drops (up to a minute) never end the game; live voice goes best-effort on one broker;
 *  - payloads are deflate-compressed before encryption.
 * Exposes the same interface as the native Wi-Fi bridge (window.Net) and calls the same
 * window.NetIn / window.NetEvent callbacks. */
(function (global) {
  'use strict';
  const BROKERS = global.MNK_BROKERS || [
    'wss://broker.emqx.io:8084/mqtt',
    'wss://broker.hivemq.com:8884/mqtt',
    'wss://test.mosquitto.org:8081/mqtt'
  ];
  const ALPHA = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const CHUNK = 48 * 1024;
  const LOST_MS = 60000;      // a peer / the host counts as gone only after a minute of silence
  const WEAK_MS = 11000;      // no news for this long -> show "weak network"
  const enc = new TextEncoder(), dec = new TextDecoder();
  const ev = (t, d) => global.NetEvent && global.NetEvent(t, d == null ? '' : String(d));
  const rnd = n => Array.from(crypto.getRandomValues(new Uint8Array(n)), b => ALPHA[b % 32]).join('');
  const isLive = m => typeof m === 'string' && m.startsWith('{"t":"live"');

  // ------------------------------------------------------------------ minimal MQTT 3.1.1 client
  function varint(n) { const out = []; do { let b = n % 128; n = Math.floor(n / 128); if (n > 0) b |= 128; out.push(b); } while (n > 0); return out; }
  function str(s) { const b = enc.encode(s); return [b.length >> 8, b.length & 255, ...b]; }
  function packet(type, body) {
    const u = new Uint8Array(1 + varint(body.length).length + body.length);
    const h = [type, ...varint(body.length)]; u.set(h, 0); u.set(body, h.length); return u;
  }

  class Mqtt {
    constructor(url) { this.url = url; this.handlers = {}; this.buf = new Uint8Array(0); this.pid = 1; this.lastRx = Date.now(); }
    connect() {
      return new Promise((res, rej) => {
        let ws, done = false;
        try { ws = new WebSocket(this.url, ['mqtt']); } catch (e) { return rej(e); }
        ws.binaryType = 'arraybuffer';
        this.ws = ws;
        const timer = setTimeout(() => { try { ws.close(); } catch (e) {} if (!done) { done = true; rej(new Error('timeout')); } }, 8000);
        ws.onopen = () => {
          const body = new Uint8Array([...str('MQTT'), 4, 0x02, 0, 30, ...str('mnk_' + rnd(12))]);
          ws.send(packet(0x10, body));
        };
        ws.onmessage = e => {
          this.lastRx = Date.now();
          const add = new Uint8Array(e.data), nb = new Uint8Array(this.buf.length + add.length);
          nb.set(this.buf); nb.set(add, this.buf.length); this.buf = nb;
          this.parse(() => {
            clearTimeout(timer); done = true;
            // keep-alive; a half-open socket (common on mobile data) is detected and closed
            this.ping = setInterval(() => {
              if (Date.now() - this.lastRx > 25000) { try { ws.close(); } catch (x) {} return; }
              this.raw(new Uint8Array([0xC0, 0]));
            }, 8000);
            res();
          });
        };
        ws.onerror = () => { clearTimeout(timer); if (!done) { done = true; rej(new Error('ws error')); } };
        ws.onclose = () => {
          clearTimeout(timer); clearInterval(this.ping);
          if (!done) { done = true; rej(new Error('closed')); return; }
          if (this.onclose) this.onclose();
        };
      });
    }
    parse(onConnack) {
      for (;;) {
        const b = this.buf;
        if (b.length < 2) return;
        let len = 0, mul = 1, i = 1, byte;
        do { if (i >= b.length) return; byte = b[i++]; len += (byte & 127) * mul; mul *= 128; } while (byte & 128);
        if (b.length < i + len) return;
        const type = b[0] >> 4, body = b.subarray(i, i + len);
        this.buf = b.slice(i + len);
        if (type === 2) { if (body[1] === 0) onConnack(); else this.ws.close(); }
        else if (type === 3) {
          const tl = (body[0] << 8) | body[1], topic = dec.decode(body.subarray(2, 2 + tl));
          let off = 2 + tl; if ((b[0] >> 1) & 3) off += 2;
          const h = this.handlers[topic]; if (h) h(dec.decode(body.subarray(off)));
        }
      }
    }
    get up() { return !!(this.ws && this.ws.readyState === 1); }
    raw(u) { if (this.up) { try { this.ws.send(u); } catch (e) {} } }
    subscribe(topic, fn) {
      this.handlers[topic] = fn;
      const id = this.pid++;
      this.raw(packet(0x82, new Uint8Array([id >> 8, id & 255, ...str(topic), 0])));
    }
    publish(topic, payload) {
      const t = str(topic), p = enc.encode(payload), body = new Uint8Array(t.length + p.length);
      body.set(t); body.set(p, t.length); this.raw(packet(0x30, body));
    }
    close() {
      clearInterval(this.ping);
      this.onclose = null;
      try { this.raw(new Uint8Array([0xE0, 0])); this.ws.close(); } catch (e) {}
    }
  }

  // ------------------------------------------------------------------ crypto + compression
  const b64 = u => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };
  const unb64 = s => { const bin = atob(s), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); return u; };
  const canZip = typeof CompressionStream === 'function' && typeof DecompressionStream === 'function';
  async function pipe(u, stream) { return new Uint8Array(await new Response(new Blob([u]).stream().pipeThrough(stream)).arrayBuffer()); }
  async function roomKeys(code) {
    const h = new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode('memenakal-topic:' + code)));
    const topic = 'mnk3/' + Array.from(h.subarray(0, 12), x => x.toString(16).padStart(2, '0')).join('');
    const base = await crypto.subtle.importKey('raw', enc.encode(code), 'PBKDF2', false, ['deriveKey']);
    const key = await crypto.subtle.deriveKey({ name: 'PBKDF2', salt: enc.encode('memenakal-salt-v1'), iterations: 60000, hash: 'SHA-256' },
      base, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
    return { topic, key };
  }
  async function seal(key, text) {
    let body = enc.encode(text), flag = 0;
    if (canZip && body.length > 600) { try { const z = await pipe(body, new CompressionStream('deflate')); if (z.length < body.length) { body = z; flag = 1; } } catch (e) {} }
    const plain = new Uint8Array(body.length + 1); plain[0] = flag; plain.set(body, 1);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, plain));
    const out = new Uint8Array(12 + ct.length); out.set(iv); out.set(ct, 12); return b64(out);
  }
  async function open(key, s) {
    const u = unb64(s);
    const plain = new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: u.subarray(0, 12) }, key, u.subarray(12)));
    const body = plain.subarray(1);
    return dec.decode(plain[0] === 1 ? await pipe(body, new DecompressionStream('deflate')) : body);
  }

  // ------------------------------------------------------------------ reliable ordered streams
  // sender: numbered messages kept until acknowledged, re-sent on a timer
  const outStream = () => ({ seq: 1, q: new Map() });
  // receiver: delivers in order, holds early ones, ignores repeats
  const inStream = (next) => ({ next: next || 1, buf: new Map() });
  function accept(st, s, d, deliver) {
    if (s < st.next || st.buf.has(s)) return;
    st.buf.set(s, d);
    while (st.buf.has(st.next)) { const x = st.buf.get(st.next); st.buf.delete(st.next); st.next++; deliver(x); }
  }

  // ------------------------------------------------------------------ room transport
  const O = {
    role: null, links: [], subs: [], topic: null, key: null, me: null, peers: {}, parts: {}, timers: [], code: '',
    weak: false,

    // ---- broker links: all brokers at once, each reconnecting on its own
    async _openLinks(code) {
      const keys = await roomKeys(code);
      this.topic = keys.topic; this.key = keys.key; this.code = code;
      const idx = Math.max(0, ALPHA.indexOf(code[5]) % BROKERS.length);
      const order = [idx, ...BROKERS.map((_, i) => i).filter(i => i !== idx)];
      const role = this.role;
      this.links = order.map(i => ({ url: BROKERS[i], mq: null, wait: 1000, failed: 0 }));
      let first = null;
      const firstUp = new Promise(r => { first = r; });
      const connect = async link => {
        if (this.role !== role || this.links.indexOf(link) < 0) return;
        const mq = new Mqtt(link.url);
        try { await mq.connect(); } catch (e) {
          link.failed++;
          if (this.links.every(l => l.failed >= 2 && !l.mq)) first(false);
          this.timers.push(setTimeout(() => connect(link), link.wait)); link.wait = Math.min(10000, link.wait * 2); return;
        }
        if (this.role !== role || this.links.indexOf(link) < 0) { mq.close(); return; }
        link.mq = mq; link.wait = 1000;
        for (const s of this.subs) mq.subscribe(s.topic, s.fn);
        mq.onclose = () => { link.mq = null; this._linkState(); this.timers.push(setTimeout(() => connect(link), 700)); };
        first(true); this._linkState();
        if (this.onLinkUp) this.onLinkUp();
      };
      this.links.forEach(connect);
      const ok = await Promise.race([firstUp, new Promise(r => setTimeout(() => r(false), 16000))]);
      if (!ok && this.role === role) throw new Error('Internet relay se connect nahi hua — net check karo');
      if (this.role !== role) throw new Error('cancelled');
    },
    _up() { return this.links.filter(l => l.mq && l.mq.up); },
    _linkState() {
      const up = this._up().length > 0;
      if (!up && !this.downSince) this.downSince = Date.now();
      if (up) this.downSince = 0;
    },
    _sub(topic, fn) {
      const h = raw => this._recv(raw, fn);
      this.subs.push({ topic, fn: h });
      for (const l of this._up()) l.mq.subscribe(topic, h);
    },
    _publish(topic, text, one) {
      const up = this._up(); if (!up.length) return;
      const targets = one ? [up[0]] : up;
      if (text.length <= CHUNK) { for (const l of targets) l.mq.publish(topic, text); return; }
      const n = Math.ceil(text.length / CHUNK);
      for (const l of targets) {
        const id = rnd(6);
        for (let i = 0; i < n; i++) l.mq.publish(topic, '~' + id + '|' + i + '|' + n + '|' + text.slice(i * CHUNK, (i + 1) * CHUNK));
      }
    },
    // encrypt + publish, keeping order (encryption is async)
    _send(topic, obj, one) {
      const key = this.key;
      const p = (this.chain || Promise.resolve()).then(async () => {
        if (!this.role) return '';
        const sealed = await seal(key, JSON.stringify(obj));
        this._publish(topic, sealed, one);
        return sealed;
      }).catch(() => '');
      this.chain = p;
      return p;
    },
    // reliable: number it, keep it until acknowledged
    _sendRel(st, topic, obj, need) {
      const s = st.seq++;
      obj.s = s;
      const e = { topic, sealed: null, t: Date.now(), need };
      st.q.set(s, e);
      this._send(topic, obj).then(sealed => { e.sealed = sealed; e.t = Date.now(); });
    },
    _resend(st, now) {
      for (const [s, e] of st.q) {
        if (!e.sealed) continue;
        if (e.need && !e.need.size) { st.q.delete(s); continue; }
        const rto = 1600 + e.sealed.length / 60;     // big clips get more time
        if (now - e.t > rto) { e.t = now; this._publish(e.topic, e.sealed); }
      }
    },
    _recv(raw, fn) {
      if (raw === '!gone') { fn({ x: 'gone' }); return; }
      if (raw[0] === '~') {
        const [id, i, n, data] = raw.slice(1).split('|');
        const p = this.parts[id] || (this.parts[id] = { n: +n, got: 0, a: [], t: Date.now() });
        if (p.a[+i] == null) { p.a[+i] = data; p.got++; }
        if (p.got < p.n) return;
        delete this.parts[id]; raw = p.a.join('');
      }
      const key = this.key;
      this.rchain = (this.rchain || Promise.resolve()).then(async () => {
        let obj;
        try { obj = JSON.parse(await open(key, raw)); } catch (e) { return; }
        if (key === this.key) fn(obj);
      });
    },
    _every(ms, f) { this.timers.push(setInterval(f, ms)); },
    _setWeak(w) { if (w !== this.weak) { this.weak = w; ev(w ? 'netWeak' : 'netOk'); } },

    // ---------------- host
    async createRoom() {
      this.stopAll(); this.role = 'host';
      const code = rnd(5) + ALPHA[(crypto.getRandomValues(new Uint8Array(1))[0] % BROKERS.length)];
      this.bOut = outStream();
      await this._openLinks(code);
      const ackLater = (id, p) => {
        clearTimeout(p.ackT);
        p.ackT = setTimeout(() => this._send(this.topic + '/c/' + id, { x: 'ack', a: p.in.next - 1 }), 60);
      };
      this._sub(this.topic + '/h', m => {
        const id = m.f; if (!id) return;
        if (m.x === 'join') {
          let p = this.peers[id];
          if (!p) { p = this.peers[id] = { seen: Date.now(), bs: this.bOut.seq, out: outStream(), in: inStream() }; ev('peerJoin', id); }
          p.seen = Date.now();
          this._send(this.topic + '/c/' + id, { x: 'hi', bs: p.bs });
          return;
        }
        const p = this.peers[id];
        if (!p) { if (m.x !== 'bye') this._send(this.topic + '/c/' + id, { x: 'kick' }); return; }  // timed out earlier
        p.seen = Date.now();
        if (m.x === 'bye') { this._dropPeer(id); return; }
        if (m.x === 'ping' || m.x === 'ack') {
          if (m.a != null) for (const s of p.out.q.keys()) if (s <= m.a) p.out.q.delete(s);
          if (m.ab != null) for (const [s, e] of this.bOut.q) if (s <= m.ab && e.need) e.need.delete(id);
          return;
        }
        if (m.u != null) { global.NetIn && global.NetIn(id, m.u); return; }     // live voice
        if (m.s != null) { accept(p.in, m.s, m.d, d => global.NetIn && global.NetIn(id, d)); ackLater(id, p); }
      });
      this._every(1000, () => {
        const now = Date.now();
        this._resend(this.bOut, now);
        for (const id of Object.keys(this.peers)) this._resend(this.peers[id].out, now);
      });
      this._every(4000, () => {
        this._send(this.topic + '/c', { x: 'ping' });
        const now = Date.now();
        for (const id of Object.keys(this.peers)) if (now - this.peers[id].seen > LOST_MS) this._dropPeer(id);
        for (const k of Object.keys(this.parts)) if (now - this.parts[k].t > 90000) delete this.parts[k];
        this._setWeak(!!this.downSince && now - this.downSince > 4000);
        if (this.downSince && now - this.downSince > LOST_MS) ev('relayLost');
      });
      return code;
    },
    _dropPeer(id) {
      if (!this.peers[id]) return;
      delete this.peers[id];
      for (const e of this.bOut.q.values()) if (e.need) e.need.delete(id);
      ev('peerLeft', id);
    },
    hostStart() { return this.code; },
    broadcast(msg) {
      if (this.role !== 'host') return;
      if (isLive(msg)) { this._send(this.topic + '/c', { u: msg }, true); return; }
      this._sendRel(this.bOut, this.topic + '/c', { b: 1, d: msg }, new Set(Object.keys(this.peers)));
    },
    sendTo(id, msg) {
      if (this.role !== 'host') return;
      const p = this.peers[id]; if (!p) return;
      this._sendRel(p.out, this.topic + '/c/' + id, { d: msg });
    },
    kick(id) { if (this.role === 'host') { this._send(this.topic + '/c/' + id, { x: 'kick' }); this._dropPeer(id); } },
    setLobbyOpen() {},

    // ---------------- client
    async join(code) {
      this.stopAll(); this.role = 'client';
      code = String(code || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
      if (code.length !== 6) { ev('error', 'Room code 6 akshar ka hota hai'); return; }
      this.me = 'o' + rnd(8);
      this.out = outStream();
      try { await this._openLinks(code); } catch (e) { if (this.role === 'client') ev('error', e.message); return; }
      let lastHost = Date.now(), acked = false;
      const B = inStream(), D = inStream();
      const ack = () => { clearTimeout(this.ackT); this.ackT = setTimeout(() => this._send(this.topic + '/h', { f: this.me, x: 'ack', a: D.next - 1, ab: B.next - 1 }), 60); };
      const deliver = d => global.NetIn && global.NetIn('host', d);
      const onMsg = m => {
        lastHost = Date.now();
        if (m.x === 'hi') { if (!acked) { acked = true; B.next = m.bs; ev('connected', code); } return; }
        if (m.x === 'gone') { if (acked) { this.stopAll(); ev('disconnected'); } return; }
        if (m.x === 'kick') { this.stopAll(); ev('disconnected'); return; }
        if (m.x === 'ack') { for (const s of this.out.q.keys()) if (s <= m.a) this.out.q.delete(s); return; }
        if (m.x === 'ping' || !acked) return;
        if (m.u != null) { deliver(m.u); return; }
        if (m.s != null) { accept(m.b ? B : D, m.s, m.d, deliver); ack(); }
      };
      this._sub(this.topic + '/c', onMsg);
      this._sub(this.topic + '/c/' + this.me, onMsg);
      // say hello until the host answers
      let tries = 0;
      const hello = () => {
        if (acked || this.role !== 'client') return;
        if (++tries > 10) { this.stopAll(); ev('error', 'Room nahi mila — code check karo, host online hai?'); return; }
        this._send(this.topic + '/h', { f: this.me, x: 'join' });
        this.timers.push(setTimeout(hello, 2000));
      };
      this.timers.push(setTimeout(hello, 300));
      this.onLinkUp = () => { if (acked) this._send(this.topic + '/h', { f: this.me, x: 'ping', a: D.next - 1, ab: B.next - 1 }); };
      this._every(1000, () => { if (acked) this._resend(this.out, Date.now()); });
      this._every(4000, () => {
        if (!acked) return;
        this._send(this.topic + '/h', { f: this.me, x: 'ping', a: D.next - 1, ab: B.next - 1 });
        const quiet = Date.now() - lastHost;
        this._setWeak(quiet > WEAK_MS);
        if (quiet > LOST_MS) { this.stopAll(); ev('disconnected'); }
      });
    },
    send(msg) {
      if (this.role !== 'client') return;
      if (isLive(msg)) { this._send(this.topic + '/h', { f: this.me, u: msg }, true); return; }
      this._sendRel(this.out, this.topic + '/h', { f: this.me, d: msg });
    },
    scanStart() {}, scanStop() {},

    stopAll() {
      const links = this._up(), role = this.role, topic = this.topic, me = this.me, key = this.key;
      if (links.length && role === 'client' && me) {
        seal(key, JSON.stringify({ f: me, x: 'bye' })).then(s => { links.forEach(l => l.mq.publish(topic + '/h', s)); });
      } else if (links.length && role === 'host') {
        links.forEach(l => l.mq.publish(topic + '/c', '!gone'));
      }
      setTimeout(() => links.forEach(l => l.mq.close()), 300);
      this.links.forEach(l => { if (l.mq && !l.mq.up) l.mq.close(); });
      this.timers.forEach(t => { clearInterval(t); clearTimeout(t); });
      clearTimeout(this.ackT);
      if (this.weak) { this.weak = false; ev('netReset'); }
      this.timers = []; this.links = []; this.subs = []; this.role = null; this.peers = {}; this.parts = {};
      this.chain = this.rchain = null; this.onLinkUp = null; this.downSince = 0;
    }
  };
  global.Online = O;
  global.OnlineMqtt = Mqtt;
})(window);
