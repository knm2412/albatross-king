// Loads the game itself (golf.bin, made from the Mac game's code) and talks to it.
export async function unzip(url) { const r = await fetch(new URL('../' + url, import.meta.url)); if (!r.ok) throw Error('Could not load ' + url); return new Uint8Array(await new Response(r.body.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()); }
export async function load() {
  const code = await unzip('data/golf.bin'); let e; const mem = () => new DataView(e.memory.buffer), none = () => 52;
  const wasi = { fd_write(fd, v, n, out) { let s = 0, t = ''; for (let i = 0; i < n; i++) { const p = mem().getUint32(v + i * 8, true), l = mem().getUint32(v + i * 8 + 4, true); s += l; t += new TextDecoder().decode(new Uint8Array(e.memory.buffer, p, l)); } if (t.trim()) console.log(t); mem().setUint32(out, s, true); return 0; },
    random_get(p, n) { crypto.getRandomValues(new Uint8Array(e.memory.buffer, p, n)); return 0; }, clock_time_get(a, b, p) { mem().setBigUint64(p, BigInt(Math.round(performance.now() * 1e6)), true); return 0; },
    environ_sizes_get(a, b) { mem().setUint32(a, 0, true); mem().setUint32(b, 0, true); return 0; }, environ_get: () => 0, args_sizes_get(a, b) { mem().setUint32(a, 0, true); mem().setUint32(b, 0, true); return 0; }, args_get: () => 0, proc_exit(c) { throw Error('The game stopped: ' + c); }, fd_prestat_get: () => 8 };
  const { instance } = await WebAssembly.instantiate(code, { wasi_snapshot_preview1: new Proxy(wasi, { get: (o, k) => o[k] || none }) }); e = instance.exports; e._initialize?.();
  const g = { e, bytes: (n) => new Uint8Array(e.memory.buffer, e.answer(), n), text: (n) => new TextDecoder().decode(g.bytes(n)),
    lend(b, f) { const p = e.alloc(b.length); new Uint8Array(e.memory.buffer, p, b.length).set(b); try { return f(p); } finally { e.drop(p); } }, floats: (p, n) => new Float32Array(e.memory.buffer, p, n), json: (n) => JSON.parse(g.text(n)) };
  g.info = g.lend(await unzip('data/index.bin'), p => g.json(e.index(p))); const got = {};
  g.course = i => got[i] ||= unzip(`data/c${g.info.courses[i].file}.bin`).then(b => g.lend(b, p => e.course(i, p)));
  g.need = async s => { for (const i of g.json(e.needs(s.course, s.mode, s.count))) await g.course(i); };
  return g;
}
