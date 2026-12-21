// Runs Whisper away from the page so the interface never freezes.
import { pipeline, env } from '../vendor/whisper-runtime.js';
const here = new URL('../vendor/', import.meta.url).href;
env.backends.onnx.wasm.wasmPaths = { mjs: here + 'ort-wasm-simd-threaded.mjs', wasm: here + 'ort-wasm-simd-threaded.wasm' };
env.backends.onnx.wasm.numThreads = self.crossOriginIsolated ? Math.min(4, Math.max(1, (navigator.hardwareConcurrency || 2) - 1)) : 1;
env.allowLocalModels = false;
const q = new URLSearchParams(self.location.search); if (q.get('models')) env.remoteHost = q.get('models');

let current = null, name = '';
async function load(model) {
  if (current && name === model) return current;
  if (current) { await (await current).dispose?.(); current = null; }
  const files = {}; name = model;
  current = pipeline('automatic-speech-recognition', `onnx-community/whisper-${model}`, { device: 'wasm', dtype: 'q8', progress_callback: p => {
    if (p.status === 'progress' && p.file) { files[p.file] = [p.loaded || 0, p.total || 0]; const v = Object.values(files); self.postMessage({ progress: { loaded: v.reduce((s, x) => s + x[0], 0) } }); }
  } });
  try { return await current; } catch (e) { current = null; throw e; }
}
self.onmessage = async ({ data }) => {
  try {
    const asr = await load(data.model); if (data.do === 'load') return self.postMessage({ id: data.id, result: true });
    const long = data.pcm.length > 30 * 16000;
    const out = await asr(data.pcm, { language: data.lang, task: 'transcribe', ...(long ? { chunk_length_s: 30, stride_length_s: 5 } : {}) });
    self.postMessage({ id: data.id, result: (out.text || '').replace(/\[[A-Z _]+\]|\((?:music|silence|blank audio)\)/gi, '').trim() });
  } catch (e) { self.postMessage({ id: data.id, error: /fetch|network|load failed/i.test(String(e)) ? 'The speech model didn’t download. Check your connection and try again.' : 'On-device speech ran into a problem: ' + String(e.message || e).slice(0, 160) }); }
};
