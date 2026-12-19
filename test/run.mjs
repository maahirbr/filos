// Offline checks: synthetic audio with known answers through the real command line.
import { execFileSync, spawnSync, spawn } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync, readdirSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os"; import { join, dirname } from "node:path"; import { fileURLToPath } from "node:url";
import { cleanName, explain, finish, untag } from "../engine/filos.mjs";
const D = mkdtempSync(join(tmpdir(), "filostest-")), bin = join(dirname(fileURLToPath(import.meta.url)), "../engine/filos.mjs");
const temps = () => readdirSync(tmpdir()).filter(f => /^filos-/.test(f)), before = temps();
let n = 0, bad = 0; const ok = (c, m) => { n++; if (!c) { bad++; console.log("FAIL", m); } };
const SR = 44100;
function wav(name, sec, f) {
  const N = Math.round(sec * SR), b = Buffer.alloc(44 + N * 2);
  b.write("RIFF", 0); b.writeUInt32LE(36 + N * 2, 4); b.write("WAVEfmt ", 8); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22);
  b.writeUInt32LE(SR, 24); b.writeUInt32LE(SR * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34); b.write("data", 36); b.writeUInt32LE(N * 2, 40);
  for (let i = 0; i < N; i++) b.writeInt16LE(Math.round(Math.max(-1, Math.min(1, f(i / SR))) * 32000), 44 + i * 2);
  const p = join(D, name); writeFileSync(p, b); return p;
}
const hz = m => 440 * 2 ** ((m - 69) / 12), tone = (m, t) => [1, 2, 3, 4].reduce((s, k) => s + Math.sin(2 * Math.PI * hz(m) * k * t) / k, 0);
// chord loop with a noise hit on each beat
let seed = 1; const rnd = () => (seed = (seed * 16807) % 2147483647) / 1073741823.5 - 1;
const loop = (bpm, chords) => t => { const beat = t * bpm / 60, ph = beat % 1 * 60 / bpm, c = chords[Math.floor(beat / 4) % chords.length];
  return c.reduce((s, m) => s + tone(m, t), 0) * 0.07 * Math.exp(-ph * 2) + rnd() * 0.5 * Math.exp(-ph * 60); };
const go = (f, ...a) => { const r = spawnSync("node", [bin, "--json", "--out", join(D, "out"), ...a, f], { encoding: "utf8", maxBuffer: 1e8 });
  const ev = r.stdout.trim().split("\n").filter(Boolean).map(JSON.parse); return { code: r.status, ev, raw: r.stdout, done: ev.find(e => e.ev === "done"), err: ev.find(e => e.ev === "error") }; };
const probe = f => JSON.parse(execFileSync("ffprobe", ["-v", "error", "-show_entries", "stream=codec_name,bit_rate:format_tags", "-of", "json", f]));

// the last step on its own, with a picture beside the audio, as a link has
const md5a = f => execFileSync("ffmpeg", ["-v", "error", "-i", f, "-map", "0:a", "-c", "copy", "-f", "md5", "-"], { encoding: "utf8" });
const one = async (f, art) => { let d; await finish(f, { title: "c", art }, { format: "best", out: join(D, "cov"), tmp: D, n: 0, labels: [], cover: true }, e => { if (e.ev === "done") d = e; }); return d; };
const am = wav("am loop.wav", 24, loop(125, [[57, 60, 64, 45], [53, 57, 60, 41], [50, 57, 62, 65], [52, 56, 59, 64]]));   // Am F Dm E
let r = go(am); ok(r.code === 0 && r.done?.key === "Am" && r.done.sure, `Am: ${JSON.stringify(r)}`); ok(r.done?.bpm === 125, `bpm ${r.done?.bpm}`);
ok(r.done?.file.endsWith("am loop [Am 125].wav"), r.done?.file);
r = go(am); ok(r.done?.file.endsWith("am loop [Am 125] (2).wav"), `no overwrite: ${r.done?.file}`);
r = go(r.done.file); ok(r.done?.file.endsWith("am loop [Am 125] (3).wav"), `tag not doubled: ${r.done?.file}`); ok(r.ev[0].ev === "title" && r.ev[0].title === "am loop", "title event comes first");
r = go(am, "--format", "mp3"); let p = probe(r.done.file);
ok(p.streams[0].codec_name === "mp3" && +p.streams[0].bit_rate === 320000, JSON.stringify(p)); ok(p.format.tags.TKEY === "Am" || p.format.tags.key === "Am" || JSON.stringify(p.format.tags).includes('"Am"'), JSON.stringify(p.format.tags));
execFileSync("ffmpeg", ["-v", "error", "-i", am, "-b:a", "128k", join(D, "low.mp3")]);
r = go(join(D, "low.mp3"), "--format", "mp3"); ok(+probe(r.done.file).streams[0].bit_rate === 128000, "an mp3 source is copied, not encoded again");
r = go(join(D, "low.mp3"), "--format", "best"); const md5 = f => execFileSync("ffmpeg", ["-v", "error", "-i", f, "-c", "copy", "-f", "md5", "-"], { encoding: "utf8" });
ok(r.done?.file.endsWith(".mp3") && md5(r.done.file) === md5(join(D, "low.mp3")), "best keeps the audio byte for byte");
ok(r.done?.peaks.length === 160 && Math.max(...r.done.peaks) === 1, "outline");
r = go(wav("808.wav", 2, t => tone(30, t) * 0.4 * Math.exp(-t))); ok(r.done?.key === "F#1", `note ${JSON.stringify(r.done)}`);
r = go(wav("noise.wav", 5, () => rnd() * 0.5)); ok(r.done && !r.done.key && !r.done.bpm, `noise ${JSON.stringify(r.done)}`);
r = go(wav("silence.wav", 3, () => 0)); ok(r.done && !r.done.key && !r.done.bpm, "silence");
const full = wav("full.wav", 200, t => t < 60 || t > 140 ? 0 : loop(140, [[57, 60, 64, 45], [53, 57, 60, 41], [50, 57, 62, 65], [52, 56, 59, 64]])(t));
r = go(full); ok(r.done?.bpm === 140 && r.done.key === "Am", `long file reads the middle: ${JSON.stringify(r.done)}`);
// the same chords 20 cents sharp
const sharp = wav("sharp.wav", 24, t => loop(125 / 2 ** (20 / 1200), [[57, 60, 64, 45], [53, 57, 60, 41], [50, 57, 62, 65], [52, 56, 59, 64]])(t * 2 ** (20 / 1200)));
r = go(sharp, "--labels", "key,bpm,tuning,source", "--format", "mp3"); ok(r.done?.key === "Am" && Math.abs(r.done.tuning - 20) <= 2 && r.done.key2, `tuning ${JSON.stringify(r.done)}`);
ok(/ \[Am 125 \+(18|19|20|21|22)c pcm\]\.mp3$/.test(r.done.file), `all labels: ${r.done.file}`);
r = go(r.done.file, "--labels", "bpm"); ok(/\/sharp \[125\]\.wav$/.test(r.done?.file), `old labels go: ${r.done?.file}`);
r = go(sharp, "--labels", ""); ok(/\/sharp\.wav$/.test(r.done?.file), `no labels: ${r.done?.file}`);
ok(go(sharp, "--labels", "mood").code === 2, "an unknown label is refused");
for (const [a, b] of [["x [Am 125 -7c opus 134k]", "x"], ["x [0c] (2)", "x"], ["x [F#1]", "x"], ["x [C#-1 +3c]", "x"], ["x [remix]", "x [remix]"], ["x [Live 2024]", "x [Live 2024]"], ["x []", "x []"], ["x [mp3]", "x [mp3]"], ["x [wmav2 128k]", "x"], ["x [pcm]", "x"]]) ok(untag(a) === b, `untag ${a}: ${untag(a)}`);
// covers: art in a file travels to every format that can hold it
execFileSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", "testsrc=s=640x360", "-frames:v", "1", join(D, "art.png")]);
execFileSync("ffmpeg", ["-v", "error", "-i", am, "-i", join(D, "art.png"), "-map", "0:a", "-map", "1:v", "-c:a", "libmp3lame", "-c:v", "mjpeg", "-disposition:v", "attached_pic", join(D, "art.mp3")]);
const pic = f => JSON.parse(execFileSync("ffprobe", ["-v", "error", "-select_streams", "v", "-show_entries", "stream=width,height:stream_disposition=attached_pic", "-of", "json", f])).streams[0];
r = go(join(D, "art.mp3"), "--format", "mp3"); let c = pic(r.done.file); ok(c?.width === 360 && c.height === 360 && c.disposition.attached_pic === 1, `mp3 cover ${JSON.stringify(c)}`); ok(r.done.cover?.length > 500, "small cover for the list");
r = go(join(D, "art.mp3"), "--no-cover", "--format", "mp3"); ok(!pic(r.done.file) && !r.done.cover, "cover off");
r = go(join(D, "art.mp3")); ok(r.done.file.endsWith(".wav") && r.done.cover && !pic(r.done.file), "wav: cover in the list only");
for (const [e, codec] of [["m4a", "aac"], ["opus", "libopus"], ["flac", "flac"]]) {
  const f = join(D, `c.${e}`); execFileSync("ffmpeg", ["-v", "error", "-y", "-i", am, "-c:a", codec, f]);
  const d = await one(f, join(D, "art.png")); c = pic(d.file); ok(c?.width === 360 && c.disposition.attached_pic === 1 && md5a(d.file) === md5a(f), `${e} cover ${JSON.stringify(c)}`);
}
const bin2 = join(D, "shift"); execFileSync("swiftc", [join(dirname(bin), "../app/Shift.swift"), join(dirname(bin), "../app/Copies.swift"), join(dirname(bin), "../test/main.swift"), "-o", bin2]);
ok(spawnSync(bin2).status === 0, "shift to the project, and a link copied twice");
writeFileSync(join(D, "notes.txt"), "hi"); r = go(join(D, "notes.txt")); ok(r.code === 1 && r.err, "text file is an error");
r = go(join(D, "missing.wav")); ok(r.code === 1 && r.err, "missing file is an error");
r = go("--version"); ok(r.code === 1 && r.err, "an option-like input never reaches a tool");
ok(cleanName("a/b:c  \"d\"") === "a b c d", "name"); ok(Buffer.byteLength(cleanName("आ".repeat(300))) <= 180, "long name"); ok(cleanName("../..") && !cleanName("../../x").includes("/"), "no path"); ok(cleanName("") === "untitled", "empty");
ok(/brew upgrade/.test(explain("ERROR: unable to download: HTTP Error 403: Forbidden")), "403 hint");
const hit = wav("hit.wav", 1, t => tone(50, t) * 0.3), race = join(D, "race");
for (let i = 0; i < 4; i++) await Promise.all([1, 2, 3].map(() => new Promise(d => spawn("node", [bin, "--json", "--out", race, hit], { stdio: "ignore" }).on("close", d))));
ok(readdirSync(race).length === 12, `jobs that finish together keep every file: ${readdirSync(race).length} of 12`);
r = go(wav("a\u2028b.wav", 1, t => tone(50, t) * 0.3)); ok(r.done && !/[\u0085\u2028\u2029]/.test(r.raw), "line separators are escaped");
spawnSync("sh", ["-c", '"$0" "$1" --json --out "$2" "$3" | head -1', process.execPath, bin, join(D, "gone"), hit]); await new Promise(d => setTimeout(d, 500));
ok(temps().every(f => before.includes(f)), "temp folders cleaned, also when the reader goes away");
rmSync(D, { recursive: true, force: true });
console.log(bad ? `${bad} of ${n} FAILED` : `OK: ${n} checks pass`); process.exit(bad ? 1 : 0);
