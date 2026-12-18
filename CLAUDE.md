# filos

Mac window for samples: drop or paste a link (YouTube, SoundCloud, anything yt-dlp reads) or an audio file. You get the best audio as it is, a WAV or an MP3 320, named `Title [Am 125].wav`, ready to drag into Bitwig. Personal tool, this Mac only.

## ARCHITECTURE
`app/Filos.swift` (jobs, queue of 3, play) with `app/Look.swift` (the window, its two skins, the slot bar) → starts `engine/filos.mjs --json` per job and reads one JSON event per line → `yt-dlp` downloads to a temp folder → `ffmpeg` decodes 60 s from the middle → `engine/analysis.mjs` (key, BPM, note) → `ffmpeg` converts and tags → file lands in `~/Music/filos`.
`engine/filos.mjs` also works alone in a terminal. `build.sh` makes `build/Filos.app`, `build.sh install` copies it to /Applications.

## CONSTRAINTS
- `analysis.mjs` is a verbatim copy from `~/Code/sound-design/site/data/sample.js`. Fix it there first.
- Links go to yt-dlp after `--`, and only http(s) is accepted. Keep it so.
- Never overwrite or change an existing file. A name that exists gets ` (2)`.
- An uncertain key shows as `F#?` in the list and stays out of the file name.
- Needs node, yt-dlp, ffmpeg and deno from Homebrew. When YouTube downloads break: `brew upgrade yt-dlp`.
- No plain link arguments to the app: macOS then opens no window. Tests use the `FILOS_LINKS` variable.

## DECISIONS
- 2026-12-19 · Opus 5.5 · Swift window over a node engine, because the key and BPM code is already JavaScript and the engine can be tested without the app. MY CHOICEs: WAV 24-bit as default (a 320 MP3 from a 130 kbps stream loses quality twice), an MP3 source is copied and not encoded again, 60 s from the middle of long files, 50 tracks at most per playlist.
- 2026-12-19 · Opus 5.5 · Looks come from Maahir's Mocha skins (`~/Code/t3code`, `mochaChrome.css` and `mochaInk.css`), not from the three roughs in `docs/ui-options.html` (A filo, B crate, C tape, none picked). Chrome is the default ("chrome is nice"), Ink is the second skin, both follow the Mac's light or dark mode. One loud element: the slot bar fills during a download and then becomes the waveform (click it to play from there). Colour marks only the press that acts and the part already loaded or played.
- 2026-12-19 · Opus 5.5 · "Best" replaces "Original": the site's best stream, byte for byte. WAV holds the same quality. Higher sources (SoundCloud original files, YouTube Premium) need a logged-in account, not built. The Bitwig 6 binary contains an Opus decoder, so `.opus` import is likely but UNVERIFIED.
- 2026-12-19 · Opus 5.5 · Fable 5.2 reviewed the first version. Six findings fixed: finished files are placed with a hard link (atomic, never replaces), the engine cleans up when the app is gone, line separators in titles are escaped, events of cancelled jobs are dropped, live streams are skipped, a leftover format name removed.

## VERIFY
- `node test/run.mjs` → `OK: 26 checks pass`, exit 0 (offline, synthetic audio with known key and tempo).
- `./build.sh` → `OK: build/Filos.app`.
- Real links need a manual check: `node engine/filos.mjs --out /tmp/x <link>`.
