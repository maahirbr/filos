#!/usr/bin/env node
// filos engine: link or audio file in, named audio file out.
// filos.mjs [--format best|wav|mp3] [--labels key,bpm,tuning,source] [--no-cover] [--out DIR] [--json] <link or file>
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync, existsSync, mkdirSync, statSync, readFileSync, readdirSync, linkSync, copyFileSync, constants } from "node:fs";
import { tmpdir, homedir } from "node:os";
import { join, basename, dirname, extname, resolve } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import AN from "./analysis.mjs";

// An app opened from Finder gets a bare PATH. yt-dlp also looks for deno and ffmpeg there.
process.env.PATH = ["/opt/homebrew/bin", "/usr/local/bin", process.env.PATH].join(":");

const MAX_ITEMS = 50;      // a channel link must not download the whole channel
const WINDOW = 60;         // seconds per analysis window
const SR = 44100;

// ---------- child processes ----------
const kids = new Set();
function start(cmd, args) {
  const p = spawn(cmd, args, { stdio: ["ignore", "pipe", "pipe"] });
  kids.add(p); p.on("close", () => kids.delete(p));
  return p;
}
function run(cmd, args) {
  return new Promise((ok, no) => {
    const p = start(cmd, args), out = []; let err = "";
    p.stdout.on("data", d => out.push(d)); p.stderr.on("data", d => err += d);
    p.on("error", e => no(new Error(e.code === "ENOENT" ? `${cmd} is not installed (brew install yt-dlp ffmpeg)` : e.message)));
    p.on("close", c => c === 0 ? ok(Buffer.concat(out)) : no(new Error(err.trim().split("\n").pop() || `${cmd} failed (${c})`)));
  });
}

// ---------- names ----------
export function cleanName(s) {
  let t = String(s || "").normalize("NFC").replace(/[\/\\:*?"<>|\x00-\x1f]/g, " ").replace(/\s+/g, " ").trim().replace(/^\.+/, "");
  while (Buffer.byteLength(t) > 180) t = [...t].slice(0, -1).join("");   // 255 byte limit, minus the tag and extension
  return t.trim() || "untitled";
}
export const LABELS = ["key", "bpm", "tuning", "source"];
const cents = c => (c > 0 ? "+" : "") + c + "c";
const tagOf = (a, src, on) => [a.sure && a.key, a.bpm, a.sure && a.tuning != null && cents(a.tuning), src].filter((v, i) => v && on.includes(LABELS[i])).join(" ");
// The title without a tag that filos wrote earlier, whichever labels were on.
export function untag(s) {
  const m = s.match(/^(.*) \[([^\[\]]*)\](?: \(\d+\))?$/);
  return m && m[2] && /^([A-G]#?(m|-?\d)?)?( ?\d{2,3})?( ?[+-]?\d{1,2}c)?( ?([a-z][a-z0-9_]* \d+k|pcm))?$/.test(m[2]) ? m[1] : s;
}
// Claims the name and places the file in one step, so jobs that finish together never replace each other's file.
function place(tmp, dir, name, ext) {
  for (let i = 1; ; i++) {
    const dst = join(dir, `${name}${i > 1 ? ` (${i})` : ""}.${ext}`);
    try { linkSync(tmp, dst); return dst; }
    catch (e) {
      if (e.code === "EEXIST") continue;
      try { copyFileSync(tmp, dst, constants.COPYFILE_EXCL); return dst; }       // another disk, or one without hard links
      catch (e2) { if (e2.code !== "EEXIST") throw e2; }
    }
  }
}

// ---------- analysis ----------
async function probe(file) {
  const j = JSON.parse(await run("ffprobe", ["-v", "error", "-select_streams", "a:0", "-show_entries", "stream=codec_name,bit_rate,sample_rate:format=duration,bit_rate", "-of", "json", file]));
  if (!j.streams?.length) throw new Error("no audio in this file");
  const s = j.streams[0], f = j.format || {};
  return { codec: s.codec_name, kbps: Math.round((+s.bit_rate || +f.bit_rate || 0) / 1000), rate: +s.sample_rate, dur: +f.duration || 0 };
}

// Key profiles for electronic music (bgate, Faraldo et al., values from Essentia's key.cpp).
const MAJOR = [1, 0, .42, 0, .53, .37, 0, .77, 0, .38, .21, .3], MINOR = [1, 0, .36, .39, 0, .38, 0, .74, .27, 0, .42, .23];
function pearson(a, b) {
  const x = a.reduce((s, v) => s + v, 0) / 12, y = b.reduce((s, v) => s + v, 0) / 12; let p = 0, q = 0, r = 0;
  for (let i = 0; i < 12; i++) { p += (a[i] - x) * (b[i] - y); q += (a[i] - x) ** 2; r += (b[i] - y) ** 2; }
  return q * r > 0 ? p / Math.sqrt(q * r) : 0;
}
const rankKeys = c => [false, true].flatMap(minor => [...Array(12).keys()].map(root => ({ root, minor, r: pearson(c, c.map((_, i) => (minor ? MINOR : MAJOR)[(i - root + 12) % 12])) }))).sort((a, b) => b.r - a.r);
const tonic = k => (k.root + (k.minor ? 3 : 0)) % 12;                                // relative keys share their notes, so they share this
const keyName = k => AN.NAMES[k.root].replace("♯", "#") + (k.minor ? "m" : "");

// Key and tuning come from the middle two minutes as two windows, the tempo from the middle one.
// The other gates are the site tool's own. The numbers behind the key part are in CLAUDE.md.
export async function analyse(file, dur) {
  const span = dur > 0 ? Math.min(dur, WINDOW * 2) : WINDOW * 2, from = Math.max(0, (dur - span) / 2);
  const raw = await run("ffmpeg", ["-v", "error", "-ss", String(from), "-t", String(span), "-i", file, "-map", "0:a:0", "-ac", "1", "-ar", String(SR), "-f", "f32le", "-"]);
  const x = new Float32Array(raw.buffer.slice(raw.byteOffset, raw.byteOffset + (raw.length & ~3)));
  const r = { key: null, sure: false, key2: null, tuning: null, bpm: null };
  let pk = 0; for (const v of x) pk = Math.max(pk, Math.abs(v));
  if (x.length < SR * 0.1 || pk < 1e-4) return r;
  const W = WINDOW * SR, gap = Math.max(0, x.length - W), mid = x.subarray(gap >> 1, (gap >> 1) + W);
  const tempo = await AN.tempo(mid, SR);
  if (tempo.ok && tempo.pulse) r.bpm = Math.round(tempo.bpm);
  const T = []; for (const s of gap ? [0, gap] : [0]) T.push(await AN.tonal(x.subarray(s, s + W), SR, 440));
  const good = T.filter(t => t.crest >= 8 && t.active >= 3);                          // a window of noise or a bare note says nothing about the key
  if (good.length) {
    const keys = rankKeys(good[0].chroma.map((_, i) => good.reduce((s, t) => s + t.chroma[i], 0) / good.length)), best = keys[0];
    const other = keys.find(k => k.root !== best.root && tonic(k) !== tonic(best));
    if (best.r >= 0.6) {
      r.key = keyName(best); r.key2 = keyName(keys[1]);
      r.sure = best.r >= 0.8 && best.r - other.r >= 0.15 && good.some(t => t.active >= 4);
      // -50 and +50 cents are the same tuning, so the distance goes round. Windows that disagree give no answer.
      const off = good.filter(t => t.tuneShare >= 0.4).map(t => t.offset), d = off.length > 1 ? ((off[1] - off[0] + 150) % 100) - 50 : 0;
      if (off.length && Math.abs(d) <= 10) r.tuning = Math.round(((off[0] + d / 2 + 150) % 100) - 50) || 0;
    }
  }
  if (!r.key && !r.bpm) {
    const p = await AN.pitch(mid, SR, 440);
    if (p.ok) { r.key = AN.NAMES[p.midi % 12].replace("♯", "#") + (Math.floor(p.midi / 12) - 1); r.sure = true; r.tuning = Math.round(p.cents) || 0; }   // a one-shot: its note, "F#1"
  }
  return r;
}

// The outline of the whole track: 160 peaks, 0..1.
async function outline(file) {
  const raw = await run("ffmpeg", ["-v", "error", "-i", file, "-map", "0:a:0", "-ac", "1", "-ar", "4000", "-f", "s16le", "-"]);
  const x = new Int16Array(raw.buffer.slice(raw.byteOffset, raw.byteOffset + (raw.length & ~1))), N = 160, out = new Array(N).fill(0);
  for (let i = 0; i < x.length; i++) { const b = Math.floor(i * N / x.length); out[b] = Math.max(out[b], Math.abs(x[i])); }
  const top = Math.max(1, ...out); return out.map(v => +(v / top).toFixed(2));
}

// ---------- cover ----------
// The thumbnail, or the art already inside a file, as a square JPEG: the middle of the picture, 1000 px at most. Never stops a job.
async function cover(src, opt) {
  const jpg = join(opt.tmp, `cover-${opt.n++}.jpg`);
  try { await run("ffmpeg", ["-v", "error", "-y", "-i", src, "-map", "0:v:0", "-frames:v", "1", "-vf", "crop='min(iw,ih)':'min(iw,ih)',scale='min(1000,iw)':-1,setsar=1", "-pix_fmt", "yuvj420p", "-q:v", "3", jpg]); return jpg; } catch { return null; }
}
// Ogg files hold a picture as a FLAC picture block in a text field. ffmpeg does not write one by itself.
async function oggPicture(jpg) {
  const d = readFileSync(jpg), [w, h] = String(await run("ffprobe", ["-v", "error", "-show_entries", "stream=width,height", "-of", "csv=p=0", jpg])).split(",").map(Number);
  const u = n => { const b = Buffer.alloc(4); b.writeUInt32BE(n); return b; }, mime = Buffer.from("image/jpeg");
  return Buffer.concat([u(3), u(mime.length), mime, u(0), u(w), u(h), u(24), u(0), u(d.length), d]).toString("base64");
}

// ---------- one file: analyse, convert, name ----------
const EXT = { mp3: "mp3", aac: "m4a", alac: "m4a", opus: "opus", vorbis: "ogg", flac: "flac" };
export async function finish(src, meta, opt, say) {
  const p = await probe(src);
  say({ ev: "analyse" });
  if (opt.cover && !meta.art && JSON.parse(await run("ffprobe", ["-v", "error", "-select_streams", "v", "-show_entries", "stream_disposition=attached_pic", "-of", "json", src])).streams?.some(s => s.disposition?.attached_pic)) meta.art = src;
  const [a, peaks, art] = await Promise.all([analyse(src, p.dur), outline(src), opt.cover && meta.art ? cover(meta.art, opt) : null]);
  const pcm = p.codec.startsWith("pcm_");
  let ext, codec;
  if (opt.format === "wav") { ext = "wav"; codec = pcm ? ["-c:a", "copy"] : ["-c:a", "pcm_s24le"]; if (p.codec.endsWith("be")) codec = ["-c:a", "pcm_s24le"]; }
  else if (opt.format === "mp3") { ext = "mp3"; codec = p.codec === "mp3" ? ["-c:a", "copy"] : ["-c:a", "libmp3lame", "-b:a", "320k"]; }   // an mp3 is never encoded twice
  // best: the best stream the site has, byte for byte, with no conversion
  else { ext = pcm ? "wav" : EXT[p.codec]; codec = ["-c:a", "copy"]; if (!ext) { ext = "wav"; codec = ["-c:a", "pcm_s24le"]; } if (pcm && p.codec.endsWith("be")) codec = ["-c:a", "pcm_s24le"]; }
  const source = pcm ? "pcm" : `${p.codec}${p.kbps ? ` ${p.kbps}k` : ""}`, tag = tagOf(a, source, opt.labels), name = cleanName(meta.title) + (tag ? ` [${tag}]` : "");
  const tmp = join(opt.tmp, `out-${opt.n++}.${ext}`);
  const md = { title: meta.title, artist: meta.artist, comment: meta.url, ...(ext === "mp3" ? { TKEY: a.sure && a.key, TBPM: a.bpm } : {}) };
  const margs = Object.entries(md).filter(([, v]) => v).flatMap(([k, v]) => ["-metadata", `${k}=${v}`]);
  const pic = [];       // WAV has no field for a cover, so there it only shows in the list
  if (art && ["mp3", "m4a", "flac"].includes(ext)) pic.push("-map", "1:v:0", "-c:v", "copy", "-disposition:v:0", "attached_pic", "-metadata:s:v", "title=Cover", "-metadata:s:v", "comment=Cover (front)");
  if (art && ["opus", "ogg"].includes(ext)) { const b = await oggPicture(art); if (b.length < 7e5) pic.push("-metadata", "METADATA_BLOCK_PICTURE=" + b); }   // a longer argument than 1 MB does not start
  await run("ffmpeg", ["-v", "error", "-y", "-i", src, ...(art ? ["-i", art] : []), "-map", "0:a:0", ...codec, ...pic, ...margs, tmp]);
  const thumb = art ? (await run("ffmpeg", ["-v", "error", "-i", art, "-vf", "scale=96:96", "-q:v", "4", "-f", "mjpeg", "-"])).toString("base64") : null;
  mkdirSync(opt.out, { recursive: true });
  const dst = place(tmp, opt.out, name, ext); rmSync(tmp, { force: true });
  say({ ev: "done", file: dst, title: meta.title, ...a, peaks, dur: p.dur, source, cover: thumb });
}

// ---------- a link ----------
async function link(url, opt, say) {
  const p = start("yt-dlp", ["--ignore-config", "--no-warnings", "--no-playlist", "--playlist-end", String(MAX_ITEMS), "--match-filter", "!is_live", "-f", "bestaudio/best",
    ...(opt.cover ? ["--write-thumbnail"] : []), "--quiet", "--no-simulate", "--progress", "--newline", "--progress-delta", "0.2",
    "--progress-template", "download:P %(progress._percent)s",
    "--print", "before_dl:T %(title)j", "--print", "after_move:F %(.{filepath,title,artist,uploader,webpage_url})j",
    "-o", join(opt.tmp, "%(playlist_index|0)s-%(id).60B.%(ext)s"), "--", url]);
  let err = "", item = -1, done = 0, chain = Promise.resolve(); const failed = [];
  p.stderr.on("data", d => err += d);
  const closed = new Promise((ok, no) => { p.on("error", e => no(new Error(e.code === "ENOENT" ? "yt-dlp is not installed (brew install yt-dlp)" : e.message))); p.on("close", ok); });
  closed.catch(() => {});
  for await (const l of createInterface({ input: p.stdout })) {
    const v = l.slice(2);
    if (l[0] === "T") say({ item: ++item, ev: "title", title: JSON.parse(v) });
    else if (l[0] === "P") { if (+v >= 0) say({ item: Math.max(0, item), ev: "progress", pct: +v }); }
    else if (l[0] === "F") {
      const m = JSON.parse(v), i = Math.max(0, item);
      // the thumbnail has the name of the audio file with another extension
      const stem = basename(m.filepath, extname(m.filepath)) + ".", side = readdirSync(dirname(m.filepath)).find(f => f.startsWith(stem) && /\.(jpe?g|png|webp)$/i.test(f));
      chain = chain.then(() => finish(m.filepath, { title: m.title, artist: m.artist || m.uploader, url: m.webpage_url, art: side && join(opt.tmp, side) }, opt, e => say({ item: i, ...e })))
        .then(() => { done++; rmSync(m.filepath, { force: true }); }, e => { failed.push(e); say({ item: i, ev: "error", msg: e.message }); });
    }
  }
  const code = await closed; await chain;
  const msg = explain(err);
  if (!done && !failed.length) throw new Error(code ? msg : "nothing to download at this link (live streams are skipped)");
  if (code && done) say({ ev: "warn", msg: `some tracks failed: ${msg}` });
  return failed.length ? 1 : 0;
}
export function explain(err) {
  const l = err.split("\n").filter(x => x.startsWith("ERROR")).pop() || err.trim().split("\n").pop() || "download failed";
  if (/HTTP Error 403|Sign in to confirm|nsig|Requested format is not available/i.test(l)) return `the site blocked this download. Try: brew upgrade yt-dlp. (${l.replace(/^ERROR: /, "").slice(0, 160)})`;
  if (/DRM/i.test(l)) return "this track is copy protected, so it cannot be downloaded";
  if (/getaddrinfo|resolve host|nodename nor servname|timed out/i.test(l)) return "no connection to the site";
  return l.replace(/^ERROR: /, "").replace(/^\[[^\]]+\] (\S+: )?/, "").slice(0, 240);
}

// ---------- command line ----------
async function main(argv) {
  const opt = { format: "wav", out: join(homedir(), "Music", "filos"), json: false, n: 0, labels: ["key", "bpm"], cover: true }; let input = null;
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--format") opt.format = argv[++i]; else if (a === "--out") opt.out = resolve(argv[++i]); else if (a === "--json") opt.json = true;
    else if (a === "--labels") opt.labels = (argv[++i] ?? "").split(",").filter(Boolean); else if (a === "--no-cover") opt.cover = false;
    else input = a;
  }
  if (!input || !["best", "wav", "mp3"].includes(opt.format) || opt.labels.some(l => !LABELS.includes(l))) { console.error("filos [--format best|wav|mp3] [--labels key,bpm,tuning,source] [--no-cover] [--out folder] [--json] <link or file>"); return 2; }
  let last = "";
  const say = e => {
    if (opt.json) return void process.stdout.write(JSON.stringify({ item: 0, ...e }).replace(/[\u0085\u2028\u2029]/g, c => "\\u" + c.charCodeAt(0).toString(16).padStart(4, "0")) + "\n");
    if (e.ev === "title") console.log(e.title);
    if (e.ev === "done") console.log(`  → ${e.file}\n    key ${e.key ?? "none"}${e.key && !e.sure ? " (unsure, left out of the name)" : ""} ${e.key2 ? ` or ${e.key2}` : ""} · tuning ${e.tuning == null ? "none" : cents(e.tuning)} · bpm ${e.bpm ?? "none"} · source ${e.source}`);
    if (e.ev === "error" || e.ev === "warn") console.error("  " + e.msg);
  };
  opt.tmp = mkdtempSync(join(tmpdir(), "filos-"));
  const clean = () => { for (const k of kids) k.kill("SIGTERM"); rmSync(opt.tmp, { recursive: true, force: true }); };
  for (const s of ["SIGTERM", "SIGINT"]) process.on(s, () => { clean(); process.exit(130); });
  process.stdout.on("error", () => { clean(); process.exit(1); });      // the app is gone
  try {
    if (/^https?:\/\//i.test(input)) return await link(input, opt, say);
    const f = resolve(input);
    if (!existsSync(f) || !statSync(f).isFile()) throw new Error("not a link or an audio file");
    // drops the tag of a file filos already named
    const title = untag(basename(f, extname(f)));
    say({ ev: "title", title });
    await finish(f, { title }, opt, say); return 0;
  } catch (e) { say({ ev: "error", msg: e.message }); return 1; } finally { clean(); }
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exitCode = await main(process.argv.slice(2));
