// Builds holes out of sight, so the picture keeps moving.
import { load } from './golf.js';
const g = load(); let line = Promise.resolve();
onmessage = m => { line = line.then(async () => { const { s, k, id } = m.data; try { const G = await g; await G.need(s); const n = G.e.build(s.course, s.mode, s.count, s.seed, k), b = G.bytes(n).slice(); postMessage({ k, id, b }, [b.buffer]); } catch (e) { postMessage({ k, id, error: String(e) }); } }); };
