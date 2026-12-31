# Engine protocol

`usbtv-capture` is the contract between the app and everything that touches hardware or FFmpeg. The app
starts it, reads its standard output, and stops it with `SIGINT`. Any other program can do the same.
Each run does one job: capture from an adapter, or work on one finished movie.

- **Standard output** carries events, one per line: a name, then `key=value` fields separated by spaces.
- **Standard error** carries text for people. Programs must not parse it.
- Readers must ignore events and fields they don't know. Changing or removing one is a breaking change.

The app's side is [TapeBridgeKit/Engine](../Sources/TapeBridgeKit/Engine). `EngineTests` runs the real engine with the
app's own command lines, so the two can't drift apart unnoticed.

## Events

| Event | When | Fields |
| --- | --- | --- |
| `METRICS` | Every 0.25 s | `elapsed` seconds · `frames` complete pictures · `incomplete` fields · `errors` USB errors · `peak_l` `peak_r` loudest sample since the last report, 0–32768, before any volume change · `gain_db` volume change automatic sound would make so far · `difference` `correlation` how the two sides compare so far, as in `SOUND` · `clipped` samples at the limit · `video_bytes` |
| `END` | Capture has ended | `reason`: `stopped`, `time_limit`, `no_picture`, `disk_full`, `adapter_lost`, `encoder_failed` |
| `SOUND` | After `END`, when recording, and after listening to a finished movie | `gain_db` applied · `only_side` 0 left or 1 right when the other is dead, otherwise −1 · `difference` dB the left side is louder · `correlation` from 1, both sides the same, to −1, one is the other upside down · `peak_l` `peak_r` for the whole recording · `lufs` loudness, −70 for silence · `busiest` second where the loudest ten seconds begin · `clipped` |
| `SAVED` | The recording is in place under its final name | `frames` |
| `CLIP` | In answer to `--inspect` | `seconds` · `width` `height` the right way up, always even · `shape` of one pixel, such as `8/9` · `rate` pictures per second as a fraction, once interlaced ones are separated · `interlaced` · `hdr` · `picture` `sound` codecs, or `none` |
| `PICTURES` | Before the first picture of `--play` | `width` `height` · `rate` |
| `PROGRESS` | During `--render` | `seconds` of the new movie that are finished |
| `ERROR` | It can't continue | `code`: `adapter_missing`, `adapter_busy`, `adapter_failed`, `cannot_record`, `not_saved`, `unreadable` |

Exit status: 0 success, 1 failure (after an `ERROR`, or if no picture ever arrived), 2 unusable command line.

## Options

Run `usbtv-capture --help` for the list. These need explaining:

- `--preview PATH` keeps the newest picture in a file: 720 pixels wide, 480 or 576 high, YUYV. The file is
  replaced whole, so a reader never sees half a picture. With the noise preview on, it holds two pictures of one moment, one above the other:
  as the tape is, then with less noise. Both are whole pictures instead of two interlaced halves. Readers tell by the size of the file.
- `--live-sound FIFO` writes 48 kHz stereo 16-bit sound, at the level it was captured, to a named pipe the reader has already opened. If the
  reader falls behind, sound is skipped. A recording is never affected.
- `--control` reads commands from standard input, one per line. `noise-preview on` and `noise-preview off` change what `--preview` shows, never
  what is recorded. If the Mac can't keep up, the preview goes back to one picture. While recording, `stop keep=12.5` ends the recording and leaves out everything
  after 12.5 seconds, which is how a blank ending is cut off. If standard input closes, the recording is finished and nothing is left out.
- `--inspect MOVIE` reports a `CLIP`. It says `ERROR code=unreadable` if there is no picture FFmpeg can read.
- `--play MOVIE --pictures FIFO --live-sound FIFO` sends pictures (BGRA, no larger than a full HD screen) and sound as fast as they
  are read, so the reader sets the pace. Either may be left out. `--from`, `--to`, the crop and the sound options apply. Colours aren't
  changed, because the app does that on screen.
- `--render MOVIE --record OUT` makes a new movie, with any of the format, look, sound and movie options.
- `--detour OUT_FIFO:BACK_FIFO`, with `--render`, sends every picture out as BGRA after cropping and expects each one back in the same order,
  `--enlarge` times as wide and high. Several may be on their way at once. This is how AI models are applied.
- `--look FILE.cube` is a table of 3D colours. The app's preview uses the same table.
- `--container` chooses the kind of file. H.264 and HEVC go in any, ProRes in `mov` or `mkv`, and FFV1 only in `mkv`. Without it, each
  codec has its usual one.
- ProRes and FFV1 keep both halves of every picture, as the tape has them. A crop, look or noise reduction works on each half by itself, so they never mix.
- `--copy-from MASTER --record OUT` makes an MP4 from a finished master, with a crop, look or noise reduction if asked.
- `--fix-sound MOVIE --record OUT` copies the picture untouched and changes the sound. With `--sample` it writes a
  small MP4 of the busiest ten seconds. `--sound-offset-ms` moves the sound in time.
- `--measure MOVIE` reports `SOUND` and writes nothing.
- `--levels L:R:LUFS:DIFFERENCE:CORRELATION:BUSIEST` gives any job on a finished movie what `SOUND` already reported, so they needn't
  listen to the whole movie again.
- `--channels` and `--balance-db` choose which of the tape's sides are heard where. `--sound original` ignores them.
- `--sound manual` needs `--gain-db`. Every mode except `original` holds loud moments at −2 dB.

## Promises

- An existing file is never replaced.
- A movie appears under its final name only when it is complete.
- If finishing fails, the captured picture and sound stay beside it in `NAME.video-*` and `NAME.audio-*`.
- `SIGINT` and `SIGTERM` finish a recording. So does the death of the process that started the engine.
- Any other job gives up when it is stopped, and removes its unfinished file. The movie it was reading is never changed.
