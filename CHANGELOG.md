# Changelog

## 1.0.0

The first public version.

- Fixed: when a tape ended and many pictures were missing from the blank part after it, the last moments of the tape could be cut off too.
- Fixed: when improving a video, playback could be jerky, and slightly ahead of its sound, with some speakers and headphones.
- New: a download on GitHub, and the app tells you when there is a newer one.
- For developers: pushing a version tag tests, builds and prepares a release.

## 0.8.0

- Fixed: movement in recordings and in Improve was jerky. The two halves of every picture were put together in the wrong order, and Improve
  showed only every second picture of smooth clips. Recordings made with 0.6.0 and 0.7.0 have the wrong order marked in them.
- Fixed: menus were rebuilt every second, so their items could flicker or jump while they were open.
- New: "Archive the original" (was "Perfect copy") can be MKV, MOV or MP4, and Custom has a File type too.
- New: "Include my picture and sound changes" saves edges, colours, noise reduction and sound into an archive or editing file. Without it, the
  file stays as the tape is, and only the MP4 is changed.
- New: the preview shows what "Reduce picture noise" does, live, before and after. Improve shows it too.
- New: the preview always says whether something is cut off. Click it to see the whole picture with the cut part marked.
- New: Edges works for every kind of recording, and says how many pixels it cuts.
- New: Appearance, in the View menu and in Settings: Automatic, Light or Dark.
- New: the app can look for a new version on GitHub once a day. It can be turned off, and never installs anything by itself.
- "Fix a picture problem" explains frozen or broken bands, which usually mean dirty heads.
- For developers: `--container`, `--control` with `--preview`, `noise-preview on` and `noise-preview off`. `--copy-from` accepts `--crop`.
  `--field-order` is gone. The code is divided into modules that depend on each other in one direction only, and the tests check that.

## 0.7.0

- New: Improve works on any video, not only recordings. Drop one on the window, or use Open With in the Finder. The picture is as large
  as while recording, plays with sound, and can be stepped through one picture at a time.
- New: before and after on one picture. Drag the line across it, while playing or paused.
- New: colours and sharpness, with an automatic suggestion and ready-made looks, both in Improve and for new recordings.
- New: a choice of ways to enlarge: without AI, Apple's models, and Real-ESRGAN or VHS2HD, which are downloaded only when asked for and
  can be deleted in the same place. Model files of your own can be added. Try 5 Seconds shows exactly what will be saved.
- New: Improve can trim edges, change the shape, reduce noise, cut the beginning and end, and save ProRes for editing.
- When a tape ends by itself, the blank minutes that gave it away are cut down to 6 seconds.
- Muting the preview in Improve never changes the movie. Before and After switch the sound as well.
- The Mac stays awake while a movie is being improved, and quitting asks first.
- Help › Acknowledgements lists what TapeBridge is built on.
- For developers: `--inspect`, `--play`, `--render`, `--detour`, `--look`, `--sharpen`, `--from`, `--to`, `--enlarge`, `--pixel-shape` and `--control`,
  with the events `CLIP`, `PICTURES` and `PROGRESS`. FFprobe is included. "Clean and sharpen" is now the Apple choice in Improve.

## 0.6.0

- New: Improve a Movie (⌘I, or Improve… after saving). Change the volume, channels, hiss or timing, comparing
  before and after first, or clean and sharpen the picture with the models built into macOS 26 on Apple Silicon. Always saved as a new file.
- Sound: automatic volume goes by how loud the tape sounds instead of its single loudest moment, so a clap no longer
  leaves voices quiet. Loud moments are held back so they can't distort.
- Sound: "Set it myself", a slider from −24 to +24 dB that Listen and the meters follow, and "Reduce hiss and hum".
- Sound: Channels can be Stereo, Mono, Left only, Right only or Swapped, with a balance slider. Automatic keeps real
  stereo and repairs three faults: a silent side, a mono tape with uneven sides, and a side wired backwards.
- Picture: "Reduce picture noise" for MP4s.
- Edges: automatic trimming also finds thin blank edges, each side on its own, and remembers them for the next tape.
  Edges can be adjusted by hand.
- Names: the date or time can be added, and the window says when a name is taken and will get a number.
- File types are shown beside each choice, including both when an MP4 is made beside a master, and cables are called by their names: AV, RCA and S-Video.
- Listen plays the channels and volume that will be saved.
- Command line: `--measure`, `--fix-sound`, `--sample`, `--clean-picture`, `--clean-sound`, `--gain-db`, `--channels`,
  `--balance-db`, `--sound-offset-ms`. `--levels` replaces `--peaks`, and is optional.

## 0.5.0

- Fixed: loud tapes were distorted by the adapter itself. Its input is now set lower, and the volume is restored when saving.
- Fixed: the picture froze while a menu was open.
- Fixed: recording never stopped by itself on camcorders that show buttons when the tape stops.
- Fixed: "When I press Stop" gave up after 4 hours.
- Settings are locked while recording, and replaced by a summary of what was chosen.
- The save location, file name and room left are shown before recording.
- A larger device list names everything plugged in and says why it can or can't be used.
- One "Stop recording" setting replaces the two that overlapped.
- Sound: a plain verdict beside the meters, a Listen button, and a report after saving. Automatic volume replaces the manual slider.
- Cable and TV system moved to "Fix a picture problem".
- Built for Intel as well as Apple Silicon.
- The engine is split into modules with a documented protocol, and the app into a tested library and a thin interface.
- Command line: `--inspect` is now `--list`, `--snapshot` is `--preview`, and the sound options are one `--sound`.

## 0.4.0

- New interface. Presets are named for what you want to do: watch, send, upload, edit, keep a perfect copy.
- File size shown on every preset for your tape length, then learned from your own recordings.
- Devices have real names. Hubs, phones and card readers are no longer listed as "unsupported".
- Cameras connected by their own USB port get specific advice; driver-free (UVC) capture sticks open automatically.
- Preview connects, retries and resumes by itself, and says what is wrong when the screen is blank.
- NTSC or PAL is chosen automatically.
- Black bars and VHS edge noise can be trimmed; editing and lossless recordings always keep the full frame.
- Sound: lower if too loud, even out, manual, and one-sided sound repaired to both ears.
- Editing and lossless recordings can also make an MP4 in the background.
- Recording stops by itself after a chosen number of blank, silent minutes. The Mac stays awake while recording.
- One-click recording with tape names. Existing files are never replaced.
- Fixed: the loud pop as an adapter starts no longer reaches recordings or sound levels.
- Fixed: the constant sound offset some adapters add no longer hides silence, and is filtered from every format but lossless.
- Fixed: force-quitting the app no longer leaves the adapter locked.
- Fixed: rebuilding in place could make macOS kill the capture engine.
- FFmpeg and libusb are inside the app, so Homebrew is no longer needed. Runs on macOS 13 or later.
- A simulated tape (File menu, or `--simulate`) allows testing without hardware.

## 0.2.0 — TapeBridge

- New app name, original icon, native capture workspace and diagnostic log.
- Automatic recording preset, Compact / High quality / Archival presets, Custom controls.
- Native SD, square-pixel SD, 720p/1080p upscaling; 4:3 and anamorphic 16:9.
- H.264 quality/bitrate controls, AAC bitrate, native interlaced ProRes profiles.
- Explicit field order, double/single-rate deinterlace and experimental hardware codecs.
- Live input FPS, elapsed time, complete-frame count, transport errors and stereo peak meters.
- Timestamped output names, remembered settings/destination, optional recording timer,
  and automatic return to preview when recording begins from live preview.
- Safer finalization that refuses overwrites and retains recovery files.
- Repeatable native build, synthetic tests, GitHub Actions and contribution templates.

## 0.1.0 — USBTV007 prototype

- Verified direct USB video and stereo audio transfers on Apple Silicon.
- Live preview and H.264/AAC MP4 recording; synthetic ProRes export.
