/* Online (internet) multiplayer transport for Meme Nakal Star.
 * Uses free public MQTT brokers over secure WebSocket as a relay, so no own server is needed.
 * Every message is AES-GCM encrypted with a key derived from the room code, and the topic is a
 * hash of the code, so people listening on the public broker can neither find nor read a room.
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
  const enc = new TextEncoder(), dec = new TextDecoder();
  const ev = (t, d) => global.NetEvent && global.NetEvent(t, d == null ? '' : String(d));
  const rnd = n => Array.from(crypto.getRandomValues(new Uint8Array(n)), b => ALPHA[b % 32]).join('');

  // ------------------------------------------------------------------ minimal MQTT 3.1.1 client
  function varint(n) { const out = []; do { let b = n % 128; n = Math.floor(n / 128); if (n > 0) b |= 128; out.push(b); } while (n > 0); return out; }
  function str(s) { const b = enc.encode(s); return [b.length >> 8, b.length & 255, ...b]; }
  function packet(type, body) {
    const u = new Uint8Array(1 + varint(body.length).length + body.length);
    const h = [type, ...varint(body.length)]; u.set(h, 0); u.set(body, h.length); return u;
  }

  class Mqtt {
    constructor(url) { this.url = url; this.handlers = {}; this.buf = new Uint8Array(0); this.pid = 1; }
    connect(will) {
      return new Promise((res, rej) => {
        let ws;
        try { ws = new WebSocket(this.url, ['mqtt']); } catch (e) { return rej(e); }
        ws.binaryType = 'arraybuffer';
        this.ws = ws;
        const timer = setTimeout(() => { try { ws.close(); } catch (e) {} rej(new Error('timeout')); }, 7000);
        ws.onopen = () => {
          const cid = 'mnk_' + rnd(12);
          let flags = 0x02; const pl = [...str(cid)];
          if (will) { flags |= 0x04; pl.push(...str(will.topic), ...str(will.payload)); }
          const body = new Uint8Array([...str('MQTT'), 4, flags, 0, 45, ...pl]);
          ws.send(packet(0x10, body));
        };
        ws.onmessage = e => {
          const add = new Uint8Array(e.data), nb = new Uint8Array(this.buf.length + add.length);
          nb.set(this.buf); nb.set(add, this.buf.length); this.buf = nb;
          this.parse(() => { clearTimeout(timer); this.ping = setInterval(() => this.raw(new Uint8Array([0xC0, 0])), 20000); res(); });
        };
        ws.onerror = () => { clearTimeout(timer); rej(new Error('ws error')); };
        ws.onclose = () => { clearTimeout(timer); clearInterval(this.ping); if (this.onclose) this.onclose(); rej(new Error('closed')); };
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
    raw(u) { if (this.ws && this.ws.readyState === 1) this.ws.send(u); }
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

  // ------------------------------------------------------------------ crypto
  const b64 = u => { let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); return btoa(s); };
  const unb64 = s => { const bin = atob(s), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); return u; };
  async function roomKeys(code) {
    const h = new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode('memenakal-topic:' + code)));
    const topic = 'mnk2/' + Array.from(h.subarray(0, 12), x => x.toString(16).padStart(2, '0')).join('');
    const base = await crypto.subtle.importKey('raw', enc.encode(code), 'PBKDF2', false, ['deriveKey']);
    const key = await crypto.subtle.deriveKey({ name: 'PBKDF2', salt: enc.encode('memenakal-salt-v1'), iterations: 60000, hash: 'SHA-256' },
      base, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
    return { topic, key };
  }
  async function seal(key, text) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, enc.encode(text)));
    const out = new Uint8Array(12 + ct.length); out.set(iv); out.set(ct, 12); return b64(out);
  }
  async function open(key, s) {
    const u = unb64(s);
    return dec.decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: u.subarray(0, 12) }, key, u.subarray(12)));
  }

  // ------------------------------------------------------------------ room transport
  const O = {
    role: null, mq: null, topic: null, key: null, me: null, peers: {}, parts: {}, timers: [], code: '',

    async _connect(code, will) {
      const idx = Math.max(0, Math.min(BROKERS.length - 1, ALPHA.indexOf(code[5]) % BROKERS.length));
      const order = [idx, ...BROKERS.map((_, i) => i).filter(i => i !== idx)];
      const keys = await roomKeys(code);
      this.topic = keys.topic; this.key = keys.key; this.code = code;
      for (const i of order) {
        const mq = new Mqtt(BROKERS[i]);
        try { await mq.connect(will ? will(keys.topic) : null); return { mq, i }; } catch (e) { /* try next */ }
        if (this.role === null) throw new Error('cancelled');
      }
      throw new Error('Internet relay se connect nahi hua');
    },

    // send a (possibly large) payload to a topic: encrypt, then split into chunks
    _send(topic, obj) {
      // keep messages in order: encryption is async, so chain the sends
      this.chain = (this.chain || Promise.resolve()).then(() => this._sendNow(topic, obj)).catch(() => {});
      return this.chain;
    },
    async _sendNow(topic, obj) {
      if (!this.mq) return;
      const mq = this.mq;
      const sealed = await seal(this.key, JSON.stringify(obj));
      if (this.mq !== mq) return;
      if (sealed.length <= CHUNK) { this.mq.publish(topic, sealed); return; }
      const id = rnd(6), n = Math.ceil(sealed.length / CHUNK);
      for (let i = 0; i < n; i++) this.mq.publish(topic, '~' + id + '|' + i + '|' + n + '|' + sealed.slice(i * CHUNK, (i + 1) * CHUNK));
    },
    async _recv(raw, fn) {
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
        fn(obj);
      });
    },
    _every(ms, f) { this.timers.push(setInterval(f, ms)); },

    // ---------------- host
    async createRoom() {
      this.stopAll(); this.role = 'host';
      const code = rnd(5) + ALPHA[(crypto.getRandomValues(new Uint8Array(1))[0] % BROKERS.length)];
      const { mq } = await this._connect(code, t => ({ topic: t + '/c', payload: '!gone' }));
      if (this.role !== 'host') { mq.close(); throw new Error('cancelled'); }
      this.mq = mq;
      mq.onclose = () => { if (this.role === 'host') ev('relayLost'); };
      mq.subscribe(this.topic + '/h', raw => {
        if (raw === '!gone') return;
        this._recv(raw, m => {
          const id = m.f; if (!id) return;
          if (m.x === 'join') {
            if (!this.peers[id]) { this.peers[id] = Date.now(); ev('peerJoin', id); }
            this._send(this.topic + '/c/' + id, { x: 'ack' });
            return;
          }
          if (!this.peers[id]) return;
          this.peers[id] = Date.now();
          if (m.x === 'bye') { delete this.peers[id]; ev('peerLeft', id); return; }
          if (m.x === 'ping') return;
          if (m.d != null) global.NetIn && global.NetIn(id, m.d);
        });
      });
      this._every(5000, () => {
        this._send(this.topic + '/c', { x: 'ping' });
        const now = Date.now();
        for (const id of Object.keys(this.peers)) if (now - this.peers[id] > 25000) { delete this.peers[id]; ev('peerLeft', id); }
        for (const k of Object.keys(this.parts)) if (now - this.parts[k].t > 60000) delete this.parts[k];
      });
      return code;
    },
    hostStart() { return this.code; },
    broadcast(msg) { if (this.role === 'host') this._send(this.topic + '/c', { d: msg }); },
    sendTo(id, msg) { if (this.role === 'host') this._send(this.topic + '/c/' + id, { d: msg }); },
    kick(id) { if (this.role === 'host') { this._send(this.topic + '/c/' + id, { x: 'kick' }); delete this.peers[id]; } },
    setLobbyOpen() {},

    // ---------------- client
    async join(code) {
      this.stopAll(); this.role = 'client';
      code = String(code || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
      if (code.length !== 6) { ev('error', 'Room code 6 akshar ka hota hai'); return; }
      this.me = 'o' + rnd(8);
      let mq;
      try {
        ({ mq } = await this._connect(code, null));
      } catch (e) { if (this.role === 'client') ev('error', e.message); return; }
      if (this.role !== 'client') { mq.close(); return; }
      this.mq = mq;
      let lastHost = Date.now(), acked = false;
      const onMsg = m => {
        lastHost = Date.now();
        if (m.x === 'ack') { if (!acked) { acked = true; ev('connected', code); } return; }
        if (m.x === 'kick') { this.stopAll(); ev('disconnected'); return; }
        if (m.x === 'ping') return;
        if (m.d != null && acked) global.NetIn && global.NetIn('host', m.d);
      };
      mq.onclose = () => { if (this.role === 'client') { this.stopAll(); ev('disconnected'); } };
      mq.subscribe(this.topic + '/c', raw => {
        if (raw === '!gone') { if (acked) { this.stopAll(); ev('disconnected'); } return; }
        this._recv(raw, onMsg);
      });
      mq.subscribe(this.topic + '/c/' + this.me, raw => this._recv(raw, onMsg));
      // say hello until the host answers
      let tries = 0;
      const hello = () => {
        if (acked || this.role !== 'client') return;
        if (++tries > 6) { this.stopAll(); ev('error', 'Room nahi mila — code check karo, host online hai?'); return; }
        this._send(this.topic + '/h', { f: this.me, x: 'join' });
        this.timers.push(setTimeout(hello, 2000));
      };
      this.timers.push(setTimeout(hello, 400));
      this._every(5000, () => {
        if (!acked) return;
        this._send(this.topic + '/h', { f: this.me, x: 'ping' });
        if (Date.now() - lastHost > 25000) { this.stopAll(); ev('disconnected'); }
      });
    },
    send(msg) { if (this.role === 'client') this._send(this.topic + '/h', { f: this.me, d: msg }); },
    scanStart() {}, scanStop() {},

    stopAll() {
      const mq = this.mq, role = this.role;
      if (mq && role === 'client' && this.me) {
        const topic = this.topic;
        seal(this.key, JSON.stringify({ f: this.me, x: 'bye' })).then(s => { mq.publish(topic + '/h', s); setTimeout(() => mq.close(), 300); });
      } else if (mq && role === 'host') {
        mq.publish(this.topic + '/c', '!gone'); setTimeout(() => mq.close(), 300);
      }
      this.timers.forEach(t => { clearInterval(t); clearTimeout(t); });
      this.timers = []; this.mq = null; this.role = null; this.peers = {}; this.parts = {}; this.chain = this.rchain = null;
    }
  };
  global.Online = O;
  global.OnlineMqtt = Mqtt;
})(window);
