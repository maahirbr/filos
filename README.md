<img src="docs/icon.svg" width="96" alt="">

# filos

filos is a small Mac app that turns a link into an audio file, with the key and the BPM in its name.

It sits in the menu bar. Drop or paste a YouTube or SoundCloud link, or a file you already have, and drag the result into your music software.

[filos.kagaz.page](https://filos.kagaz.page)

![The filos window with made-up tracks, each with a cover, a waveform, the key and the BPM](docs/filos.jpg)

## What it does

- Saves the best audio the site has: as it is, as a 24-bit WAV, or as an MP3 at 320 kbps.
- Finds the key, BPM and tuning, and names the file, for example `Night Ferry [Am 125].wav`. You choose which labels go in the name.
- Works out the semitones, cents and speed that fit a track to your project.
- Puts the thumbnail in the file as its cover. WAV has no place for one.
- Draws its menu bar icon while a track downloads.

Click a track's title for its tuning and the next best key. Copy a link twice within a second, in any app (⌘C, ⌘C), and filos downloads it. If another tool changes what you copy, one copy can count as two. Right-click the icon to turn this off. There are two looks, Chrome and [Ink](docs/filos-ink.jpg), and both follow the light or dark mode of the Mac.

## Install

You need a Mac with Apple silicon, macOS 15 or later, and [Homebrew](https://brew.sh).

1. Install the tools it uses: `brew install node yt-dlp ffmpeg deno`
2. Download `filos.zip` from the [latest release](https://github.com/maahirbr/filos/releases/latest), open it and move Filos to Applications.
3. Open Filos. macOS stops it the first time, because the app is not registered with Apple. Go to System Settings, Privacy & Security, and choose Open Anyway.

If downloads from a site stop working, run `brew upgrade yt-dlp`.

## Build it yourself

You need the Xcode command line tools.

```sh
git clone https://github.com/maahirbr/filos && cd filos
./build.sh            # makes build/Filos.app
./build.sh install    # also copies it to /Applications
node test/run.mjs     # the checks, offline
```

The engine also works alone in a terminal:

```sh
node engine/filos.mjs --format mp3 --labels key,bpm,tuning --out ~/Desktop "<link or file>"
```

## How far to trust the key

In a test on 100 labelled electronic tracks ([GiantSteps key dataset](https://github.com/GiantSteps/giantsteps-key-dataset)), the first guess was right for 43, and the first or second for 53. An unsure key gets a question mark in the list and stays out of the file name. The keys it was sure about were right for 20 of 32, so check by ear. Other kinds of music can do worse.

## Credits

Only download audio that you have the right to use.

Downloads are by [yt-dlp](https://github.com/yt-dlp/yt-dlp) and conversion is by [FFmpeg](https://ffmpeg.org). Neither is included. The key profiles are from Faraldo et al., with values from [Essentia](https://essentia.upf.edu). [Geist](https://github.com/vercel/geist-font) is included under the SIL Open Font License.

filos is under the [MIT licence](LICENSE).
