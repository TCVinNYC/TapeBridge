# Guide

The details behind [the README](../README.md).

## Record a tape

1. Plug the camera or VCR's AV cable (yellow, red and white RCA plugs) into the adapter, and the adapter into the Mac.
2. Press play. The picture appears by itself.
3. Pick what the recording is for and give the tape a name. The window shows where it will be saved.
4. Rewind, press **Record** (⌘R), then play.
5. Press **Stop**, or let it stop by itself when the tape ends.

If the camera's buttons or counter are in the picture, turn them off on the camera, or they will be recorded.

| Recording for | File | About, per hour |
| --- | --- | --- |
| Watch and keep | H.264 MP4 at the tape's own size, smooth motion | 1.4–4.6 GB |
| Send to family | Small H.264 MP4 | 0.5–1.6 GB |
| Upload to YouTube | H.264 MP4 enlarged to 1080p | 4–13 GB |
| Edit it later | ProRes 422 MOV, interlaced | 19–21 GB |
| Archive the original | FFV1 MKV: lossless, sound untouched | 28–46 GB |
| | or ProRes HQ MOV: looks the same as the tape | 28–30 GB |
| | or H.264 MP4 at its highest quality | 3–9 GB |
| Custom | MP4, MOV or MKV, with your own size and quality | |

Archive and editing files stay as the tape is, unless you turn on **Include my changes**. They can come with an MP4 that plays anywhere.
Noisy tapes make larger files. After your first recording, sizes are based on your own tapes.

## Improve any video

**Improve…** (⌘I) works on your recordings and on any other video: drop one on the window, or use **Open With** in the Finder.
DVD files, old AVI and WMV files, camcorder DV, phone clips, MKV and WebM all work.

- **Before and after.** Drag the line across the picture, while it plays or while it's paused. Or look at just one of the two.
- **Colours and sharpness.** Automatic suggests gentle corrections. Or set brightness, contrast, colour, warmth and more yourself.
- **Picture.** Trim black edges, choose 4:3 or 16:9, reduce noise, and cut the beginning or end.
- **Sound.** One even volume, channels, hiss, and timing. Hear it before and after. Muting the preview never changes the movie.
- **Make it larger**, with or without AI. Try 5 seconds first to see exactly what will be saved.

The original is never changed. The result is always a new file beside it.

| AI model | | Size | Licence |
| --- | --- | --- | --- |
| Apple | Fast and careful. Needs macOS 26 on Apple silicon | Built into macOS | |
| [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) | Clean and sharp. Some hours for an hour of tape | 10 MB | BSD 3-Clause |
| [VHS2HD](https://github.com/starinspace/StarinspaceUpscale) | More natural, very slow. For short clips | 30 MB | CC BY-SA 4.0 |

Models are free and run on your Mac. They are only downloaded when you ask, and the ⋯ menu beside each one deletes
it again. You can also add model files of your own. AI guesses detail, so it can get faces and writing wrong.
[More about the models](models.md).

## If it doesn't look or sound right

| | While recording | Afterwards, with **Improve…** (⌘I) |
| --- | --- | --- |
| Too quiet or too loud | Automatic, or set it yourself with a slider | Same choices |
| Sound on one side, or lopsided | Repaired by itself. Or choose Channels: stereo, mono, left, right, swapped | Same choices |
| Hollow, faint voices in mono | Repaired by itself when one side is wired backwards | Same |
| Voices don't match lips | | Timing, half a second either way |
| Hiss and hum | Reduce hiss and hum | Same |
| Distorted | Turn the player down. Nothing can repair it later | No |
| Pale, dark or tinted picture | Colours and sharpness | Same, with an automatic suggestion |
| Grain | Reduce picture noise, with a live before and after | Same, or an AI model |
| Soft picture | Sharpness | Sharpness, or an AI model |
| Black edges | Automatic, tighter, or by hand | Trim Black Edges, or by hand |

An archived original has none of this done to it unless you ask, so keep one of tapes that matter: better tools will come along.

Bands that freeze or break up usually mean dirty heads in the camera or VCR. Run a head cleaning cassette, then record that part again.

## What it takes care of

- Finds the adapter, recognises NTSC or PAL, and reconnects if a cable is bumped.
- Says in plain words what is wrong: no tape playing, no sound, distorted sound, adapter in use by another app.
- Shows sound levels as they will be saved, and lets you listen while the tape plays.
- Sets one volume for the whole tape by how loud it sounds, not by its loudest click, and puts one-sided sound on both sides.
- Finds and trims black bars and thin blank edges, shows exactly what is cut off, and remembers the edges for your next tape.
- Stops by itself when the tape ends, and cuts the blank ending down to 6 seconds.
- Locks the settings while recording, keeps the Mac awake, and never replaces a file. A name that is taken gets a number.

## Which adapters work

| Adapter | USB ID | |
| --- | --- | --- |
| USBTV007 (many EasyCAPs) | `1b71:3002` | Tested |
| UTV007 | `1f71:3301`, `1f71:3306` | Should work, not tested |
| Capture sticks sold as driver-free (UVC) | various | Should work through macOS, not tested |
| STK1160, EM28xx, Somagic, Hauppauge | various | Recognised, but not supported |

Boxes that look the same can have different chips inside. Click **Video from** in TapeBridge to see what yours is.

**The camera's own USB port** is almost never a way to play tapes on a Mac. Sony's "USB Streaming", for
example, needs a Sony driver that current Macs can't run. Use the AV cable. MiniDV cameras can also copy
tapes digitally over FireWire (i.LINK), but Apple removed FireWire in macOS 26, so that needs an older Mac.

## Known limits

- Pictures that never arrive, for example at a worn spot on the tape, are left out but their sound is not. After many of them, the sound
  runs late: 30 missing pictures are one second. The Record window shows how much is missing.
- The digitised picture is standard definition. AI models make it look better, but can't bring back what the tape never had.
- 4:3 or 16:9 has to be chosen by hand. The adapter doesn't pass on anything that says which it is, and guessing from
  people's faces [wasn't reliable](validation.md).
- MiniDV and Digital8 tapes are already digital. A FireWire copy on an older Mac or PC is better than any recording over an AV cable.
- Picture and sound are recorded at their nominal speeds. How well they stay together over a full tape hasn't
  been measured.
- Finishing a movie briefly needs disk space for a second copy.
- HDR clips can't be improved, because changing them would lose their bright colours. AI models take pictures up to 1280 × 720.
- Hardware encoders, under Custom, are in beta.
