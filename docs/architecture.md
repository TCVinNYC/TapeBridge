# Architecture

TapeBridge is two programs. The **app** is what people see. The **engine** talks to the adapter and makes the files. The app runs
the engine as a separate process, so a problem on screen can't damage a recording and the adapter is always released. All they share
is [the engine protocol](engine-protocol.md): options and commands go in, events and pictures come out.

```
 camera ─ adapter ─ USB ─▶ engine (C) ── events, pictures, sound ──▶ app (Swift)
                              │
                              └─ FFmpeg ─▶ the movie
```

## Where things are

| Folder | What it is |
| --- | --- |
| `Sources/TapeBridge` | The app: windows, devices, and running the engine |
| `Sources/TapeBridgeKit` | What the app decides, without needing a screen or hardware |
| `Engine/src` | The engine |
| `Engine/tests`, `Tests` | Tests of the engine, and of the app and its decisions |
| `scripts` | Building, testing and packaging. `scripts/assets` made files that are already in the project |

Each of the three code folders is divided into modules, and **a module uses only the ones listed for it**, which are always above it in its
table. So any module can be read, tested and changed without knowing what is built on top of it.
[check-structure.py](../scripts/check-structure.py) holds the same lists and is part of `make test`. If a change needs a new line there,
say why in the pull request.

### The app: `Sources/TapeBridge`

| Module | Job | Uses |
| --- | --- | --- |
| `Shared` | Controls that look the same everywhere, settings storage, the Finder | |
| `Engine` | Runs the engine, and passes its pictures and sound on | |
| `Playback` | Draws one picture or two versions of it, plays live sound, shows levels | `Shared`, `Engine` |
| `Models` | AI models: Apple's, downloaded ones, and looking after the files. See [models](models.md) | `Engine` |
| `Record` | The main window, from finding a device to a saved movie | `Shared`, `Engine`, `Playback` |
| `Improve` | The Improve window, for finished clips | `Shared`, `Engine`, `Playback`, `Models` |
| `App` | Starts everything, joins the two windows, menus, appearance, updates | `Shared`, `Record`, `Improve` |

`Record` and `Improve` are the two features, and neither knows about the other. `App/MainWindow.swift` is where Improve… after a recording
leads from one to the other. Inside each, the state is in one class and `Views` only show it:

- `Record/CaptureController.swift` is a state machine; its phases are drawn at the top of the file. Every change goes through `update`,
  `choose` or `rename`, which do nothing while recording. `JobQueue` makes MP4 copies afterwards, and quitting waits for it.
- `Improve/ClipEditor.swift` holds the clip, the changes to it, the trial and the save. In `Improve/Clip`, `ClipPlayer` keeps picture and
  sound in step, and `ClipRender` makes the new movie.

Two contracts keep the rest apart. `PictureModel` is all that `Improve` needs from an AI model: pictures in, improved pictures out, in order.
`LiveSoundReader` is all that `Engine` needs from whatever plays the sound.

### Decisions: `Sources/TapeBridgeKit`

| Module | Job | Uses |
| --- | --- | --- |
| `Picture` | Black edges, blank pictures, colours and looks | |
| `Sound` | What to do to the sound, and how to describe it | |
| `Models` | Which AI models there are, and reading their files safely | |
| `Updates` | Comparing versions | |
| `Recording` | Goals, formats, settings, sizes, file names, when to stop | `Picture`, `Sound` |
| `Clips` | A finished movie, and the changes to it | `Picture`, `Sound` |
| `Engine` | The app's side of the protocol: command lines and events | `Picture`, `Sound`, `Recording`, `Clips` |
| `Input` | USB devices in plain words, and what the signal says about the tape | `Picture`, `Sound`, `Engine` |

### The engine: `Engine/src`

| Module | Job | Uses |
| --- | --- | --- |
| `source` | Where pictures and sound come from. `source.h` is the contract, and `usb_adapter` and `simulator` meet it | |
| `sound` | Measuring sound and deciding what to do to it. Pure calculation | |
| `ffmpeg` | Running FFmpeg, and a 64 MB queue so a slow one never blocks USB | |
| `format` | What can be asked for, and how FFmpeg is told | `source` |
| `movie` | Making files: `encoder` and `recording` during a capture, `movie` and `clip` afterwards | `source`, `sound`, `ffmpeg`, `format` |
| `preview` | The live picture and sound for the app, and the picture with less noise | `source`, `ffmpeg`, `format` |

The files directly in `src` are the program: `main` reads the `options` and starts either one `capture` or one of the `jobs` on finished movies,
and `events` is what both report.

### Where to start

| To… | Look at |
| --- | --- |
| Support another adapter | A module in `Engine/src/source` that returns a `Source`, chosen in `open_source` in `capture.c` |
| Add an AI model | [These steps](models.md#adding-a-model-to-the-list) |
| Add a recording option | `Recording/RecordingSettings.swift` in the Kit, then `Record/Views/SettingsSidebar.swift` |
| Change what Improve can do | `Clips/Clip.swift` in the Kit, then `Improve/Views/EditControls.swift` |
| Change a colour or a common control | `Shared` in the app |
| Add an engine option or event | `Engine` in the Kit, `options.c` or `events.c` in the engine, and [the protocol](engine-protocol.md) |

## How a clip is improved

The app sees every picture on the way, so what is compared is what is saved:

```
          ┌─ engine ─┐  before  ┌─ ClipPlayer ─────────────┐
 clip ───▶│ --play   ├─────────▶│ ComparisonPicture (Metal)│──▶ before │ after
          └──────────┘   FIFO   └──────────────────────────┘
          ┌─ engine ─┐  pictures  ┌─ PictureModel ─┐
 clip ───▶│ --render │═══════════▶│ Apple, or a    │
 new ◀────│          │◀═══════════│ downloaded one │
          └──────────┘   FIFOs    └────────────────┘
```

The live picture is drawn by the same `ComparisonView`, so colours look the same before, during and after a recording.

## Easy to break

- `CaptureController` must announce only real changes, and menus must follow `MenuState` instead of it. Every announcement rebuilds whatever
  follows it, even a menu someone has open. `testNothingIsAnnouncedWhileNothingChanges` watches for this.
- Adapters send the bottom half of a picture first (`PICTURE_ORDER`). The wrong order still looks right in a still, but movement jerks back and forth.
- Pictures are watched off the main thread, and the clock runs in the `.common` run-loop mode. Otherwise the
  picture freezes whenever a menu is open.
- `RecordingSettings` must keep reading settings saved by older versions. Unknown values fall back one by one.
- What someone sees must be what is saved. Colours are one table, used by Metal on screen and by FFmpeg in the file, and
  `testThePreviewLooksLikeTheSavedMovie` compares the two. Anything the preview can't show, the window says so.
- FIFOs block when they are opened, until the other side opens them too. `NamedPipe` opens them away from the main thread, and
  `close` lets go of a side that is still waiting.
- FFmpeg must stay a separate program. It is GPL, and TapeBridge is MIT.

## Sound

The adapter's input is set about 12 dB lower than the Linux driver sets it, because camcorders overload it
there and nothing can repair that afterwards. When the movie is saved, the whole tape is raised or lowered by one
amount, at most 24 dB, so it averages −18 LUFS: the level the Audio Engineering Society recommends for speech. A
limiter holds back the few moments that would then pass −2 dB. Loudness is measured live, the way broadcasters do
(ITU-R BS.1770), because a single clap decides a tape's peak but hardly changes its loudness.

An archived original is left as captured, unless someone includes their changes. The app applies the same volume and channels to Listen itself, so moving a slider
doesn't restart the preview. That sum therefore exists twice, in `sound.c` and in `SoundTreatment.swift`, and both are tested
against the same table of cases.

**Channels.** The output is always stereo, made from a 2 × 2 table of how much of each tape side goes where. Automatic
compares the sides over the whole tape. A correlation above 0.9 means a mono recording, so its sides are evened; below
−0.8 one side is upside down and would cancel in mono, so it is turned over. Anything between is real stereo and is
left alone. Sides are only ever turned down, never up, so the table can't distort.

## Black edges

`PictureFrame.blackEdges` judges each side separately. Strips up to 24 pixels count on any side, because the player
and adapter leave them. Anything larger must match on the opposite side, like the bars around a widescreen film. An
edge must last six looks, 3 seconds, before it is cut. The crop is fixed when a recording starts, often before the
tape shows a picture, so the last thin edges seen are remembered and used until new ones are found.

## Knowing the tape has ended

A stopped player may show plain blue, black, or its own buttons. So a tape has ended when the picture has been
blank *or motionless*, and the sound silent, for 5 minutes at once. Either alone is not enough: people film
sunsets, and tapes have silent stretches.

Those minutes would otherwise end up in the movie. `SignalMonitor` remembers when the ending began, and the app tells the engine
to keep 6 seconds of it (`StopRule.keptEndingSeconds`). The rest is left out as the movie is put together, so it costs no time and no quality.
Nothing is cut if someone presses Stop.

## Recovering an interrupted recording

If the Mac loses power, the working files are still beside the recording:

```bash
ffmpeg -i "Tape.mp4.video-1234.mkv" -f s16le -ar 48000 -ac 2 -i "Tape.mp4.audio-1234.pcm" \
  -c:v copy -c:a aac -b:a 192k -af apad -shortest recovered.mp4
```

Check the recovered movie before deleting anything.
