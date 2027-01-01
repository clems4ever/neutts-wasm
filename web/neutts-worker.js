// NeuTTS Mini 1 in the browser: runs the WebAssembly build (neutts-web.js) in this Web Worker.
//
// Messages in:  {type:"init", base, threads, files:{"backbone.gguf", "decoder.gguf"}, data:[{path,url}]}
//               {type:"voice", name, url, transcript, lang}
//               {type:"synth", id, voice, text, lang, seed}
// Messages out: {type:"progress", text, done, total} | {type:"ready", version, threads, loadMs}
//               {type:"voice", name, ok, error} | {type:"audio", id, samples(Float32Array), sampleRate, genMs, cutShort}
//               {type:"error", id?, text}
importScripts("neutts-web.js");

let M = null;            // the Emscripten module
const voices = {};       // name -> voice handle
const CACHE = "neutts-models-v1";

// Model files are large (80 MB): keep them in the browser's Cache Storage after the first download.
async function fetchCached(url, label) {
  let res = null, cache = null;
  try { cache = await caches.open(CACHE); res = await cache.match(url); } catch {}
  if (!res) {
    res = await fetch(url);
    if (!res.ok) throw new Error(`${label}: HTTP ${res.status}`);
    const total = +res.headers.get("Content-Length") || 0;
    const reader = res.body.getReader();
    const parts = [];
    let got = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      parts.push(value); got += value.length;
      postMessage({ type: "progress", text: `Downloading ${label}`, done: got, total });
    }
    const blob = new Blob(parts);
    if (cache) try { await cache.put(url, new Response(blob, { headers: { "Content-Length": String(blob.size) } })); } catch {}
    return new Uint8Array(await blob.arrayBuffer());
  }
  postMessage({ type: "progress", text: `${label} (cached)`, done: 1, total: 1 });
  return new Uint8Array(await res.arrayBuffer());
}

function mkdirs(path) {
  const parts = path.split("/").slice(0, -1);
  let p = "";
  for (const part of parts) { if (!part) continue; p += "/" + part; try { M.FS.mkdir(p); } catch {} }
}

// Strings in and out of the wasm heap.
function withStrings(strs, fn) {
  const ptrs = strs.map(s => {
    const n = M.lengthBytesUTF8(s) + 1, p = M._malloc(n);
    M.stringToUTF8(s, p, n); return p;
  });
  try { return fn(...ptrs); } finally { ptrs.forEach(p => M._free(p)); }
}
const lastError = () => M.UTF8ToString(M._web_last_error());

onmessage = async ev => {
  const m = ev.data;
  try {
    if (m.type === "init") {
      const t0 = performance.now();
      M = await createNeuTTS({ locateFile: f => m.base + f, mainScriptUrlOrBlob: m.base + "neutts-web.js" });
      for (const d of m.data) {
        const r = await fetch(d.url);
        mkdirs("/data/" + d.path); M.FS.writeFile("/data/" + d.path, new Uint8Array(await r.arrayBuffer()));
      }
      M.FS.mkdir("/models"); M.FS.mkdir("/voices");
      M.FS.writeFile("/models/backbone.gguf", await fetchCached(m.files["backbone.gguf"], "speech model (54 MB)"));
      M.FS.writeFile("/models/decoder.gguf", await fetchCached(m.files["decoder.gguf"], "audio decoder (24 MB)"));
      postMessage({ type: "progress", text: "Loading the model", done: 0, total: 0 });
      const st = withStrings(["/models/backbone.gguf", "/models/decoder.gguf", "/data"],
        (b, d, dd) => M._web_open(b, d, dd, m.threads));
      if (st !== 0) throw new Error("model: " + lastError());
      // the model has its own copy now: free the files' memory
      M.FS.unlink("/models/backbone.gguf"); M.FS.unlink("/models/decoder.gguf");
      postMessage({ type: "ready", version: M.UTF8ToString(M._web_version()), threads: m.threads,
                    loadMs: Math.round(performance.now() - t0) });
    } else if (m.type === "voice") {
      const r = await fetch(m.url);
      if (!r.ok) throw new Error(`voice ${m.name}: HTTP ${r.status}`);
      const path = `/voices/${m.name}.mtv`;
      M.FS.writeFile(path, new Uint8Array(await r.arrayBuffer()));
      if (voices[m.name]) M._web_voice_close(voices[m.name]);
      const v = withStrings([path, m.transcript, m.lang || "fr"], (p, t, l) => M._web_voice_open(p, t, l));
      if (!v) throw new Error(`voice ${m.name}: ` + lastError());
      voices[m.name] = v;
      postMessage({ type: "voice", name: m.name, ok: true });
    } else if (m.type === "synth") {
      const v = voices[m.voice];
      if (!v) throw new Error(`voice ${m.voice} isn't loaded`);
      const t0 = performance.now();
      const a = withStrings([m.text, m.lang || "fr"], (t, l) => M._web_synth(v, t, l, m.seed >>> 0));
      if (!a) throw new Error(lastError());
      const n = M._web_audio_count(a), p = M._web_audio_samples(a);
      const samples = new Float32Array(n);
      samples.set(new Float32Array(M.HEAPF32.buffer, p, n));   // copy out of the (shared) wasm memory
      const cutShort = !!M._web_audio_cut_short(a);
      M._web_audio_free(a);
      postMessage({ type: "audio", id: m.id, samples, sampleRate: 24000,
                    genMs: Math.round(performance.now() - t0), cutShort }, [samples.buffer]);
    }
  } catch (e) {
    postMessage({ type: "error", id: m.id, name: m.name, text: String(e.message || e) });
  }
};
