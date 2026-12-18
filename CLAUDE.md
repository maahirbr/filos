# filos

Mac window for samples: drop or paste a link (YouTube, SoundCloud, anything yt-dlp reads) or an audio file. You get the best audio as it is, a WAV or an MP3 320, named `Title [Am 125].wav` (the labels are a choice), with its cover, ready to drag into Bitwig. Personal tool, this Mac only.

## ARCHITECTURE
`app/Thread.swift` (the mark: app icon and menu bar icon) and `app/Menu.swift` (menu bar icon, panel, ⌃⌥F, notifications, app start) and `app/Look.swift` (what the panel shows, its two skins, the slot bar, the options) over `app/Filos.swift` (jobs, queue of 3, play) and `app/Shift.swift` (semitones, cents and speed to the project) → starts `engine/filos.mjs --json` per job and reads one JSON event per line → `yt-dlp` downloads the audio and the thumbnail to a temp folder → `ffmpeg` decodes the middle two minutes → `engine/analysis.mjs` (notes, tuning, BPM, one-shot note) → `filos.mjs` ranks the keys → `ffmpeg` converts, tags and adds the cover → file lands in `~/Music/filos`.
`engine/filos.mjs` also works alone in a terminal. `build.sh` makes `build/Filos.app`, `build.sh install` copies it to /Applications, `build.sh zip` packs it for filos.kagaz.page (that page lives in `~/Code/maahirbr`, `public/demo/filos/`, and shows the checksum of the zip).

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
- 2026-12-19 · Opus 5.5 · The app moved to the menu bar (no Dock icon): an icon that takes drops and fills its slots while it downloads, and one panel that hides on an outside click or stays on top when pinned. AppKit start instead of a SwiftUI scene, because a SwiftUI menu bar item takes no drops. Not the notch: Vorssaint and Open Tangerine already use it. Maahir's menu bar auto-hides, so a link dragged to the top edge near the icon opens the panel as the drop area (MY CHOICE: 6 pt from the edge, 120 pt each side). UNVERIFIED: real drops, the shortcut and the notification.
- 2026-12-19 · Opus 5.5 · Key detection measured on 160 labelled Beatport previews (GiantSteps; 60 to choose on, 100 held back). Now: two 60 s windows averaged and the `bgate` profiles (Faraldo et al., values from Essentia) instead of the middle 60 s with Krumhansl. First guess right: 43 of 100 held-back tracks (35 before). First or second guess: 53. A key counts as sure at r 0.8 and margin 0.15: 32 of 100 named, 20 of those right. So a key in a file name is still wrong about 4 times in 10. `bgate` was made from other Beatport tracks, so other music can do worse. The ranking lives in `filos.mjs`, because `analysis.mjs` stays a copy.
- 2026-12-19 · Opus 5.5 · Added on Maahir's ask: tuning in cents, next best key, shift to the project (click a track), a choice of labels in the file name (Key, BPM, Tuning, Quality) and the link's thumbnail as cover. MY CHOICEs: windows that differ by more than 10 cents give no tuning, the shift takes relative keys as equal and goes -5 to +6 st, half or double BPM when that is nearer, the cover is the square middle of the thumbnail at 1000 px at most. MP3, M4A, FLAC and Opus files hold the cover. WAV has no field for it. A failed cover never stops a job.
- 2026-12-19 · Opus 5.5 · The mark is one thread that comes in as a wave and becomes the file (filo is Italian for thread). Maahir picked it from his own Midjourney image, redrawn as a path. The menu bar icon draws the same path while a job runs. Geist and Geist Mono (OFL) are in the bundle, because the app now has a public page.
- 2026-12-19 · Opus 5.5 · Fable 5.2 reviewed the menu bar version, labels, tuning, covers, icon and public page. No blocking defect. Fixed: font attributes broke the signature after `unzip`, `untag()` cut real title parts such as `[mp3]` and missed `wmav2 128k`, an unsure track put its tuning in the name, `--labels` without a value crashed. Still open: a real drop on the icon and a run on macOS 15. The repo is public under MIT since this date.

## VERIFY
- `node test/run.mjs` → `OK: 49 checks pass`, exit 0 (offline, synthetic audio with known key and tempo).
- `./build.sh` → `OK: build/Filos.app`.
- Real links need a manual check: `node engine/filos.mjs --out /tmp/x <link>`.
