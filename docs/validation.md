# What has been tested

Everything here was observed, not assumed. If you try something on the second list, please
[report it](../.github/ISSUE_TEMPLATE/hardware_report.md).

## On real hardware

One setup: a Fushicai USBTV007 (`1b71:3002`), a Sony DCR-TRV19 MiniDV camcorder over its AV cable (yellow,
red and white RCA plugs), NTSC, macOS 27 on Apple Silicon.

| | |
| --- | --- |
| Finding the adapter, picture and sound | Works. No USB errors and no incomplete fields |
| Lossless recording and MP4 copy | 0.4.0 recorded 8 s of a playing tape. 0.5.0 recorded 12 s and 0.6.0 recorded 10 s with no tape playing, losing no pictures. All files decode completely. 0.7.0 recorded 61 s of a playing tape as ProRes: 1,835 pictures, none missing, and the sound at −17.1 LUFS. 0.8.0 recorded 10 s with no tape playing: 301 pictures, none missing |
| Wrong TV system | Set to PAL with an NTSC source, the adapter completes no pictures. The app noticed and switched within 4 s |
| Force-quitting the app | The adapter is released |

### Movement

In that 61-second recording, movement went back and forth. The adapter sends the bottom half of each picture first, but 0.7.0 marked the top half
as first. Measured as how unevenly the picture moves from one moment to the next, where 1 is even: 1.78 as marked, 1.08 in the right order.
0.8.0 marks the right order.

### Bands that break up

324 of those 1,835 pictures had bands that froze or tore. The adapter reported no errors, and the bands follow the way a MiniDV tape is read, so they
come from the camera's heads or the tape. A head cleaning cassette is the usual cure. It hasn't been tried yet.

### Noise reduction and AI on a real tape

Flicker in still parts of the same recording, where lower is calmer: 5.13 as it is, 3.60 in an MP4 with "Reduce picture noise", and 3.75 in a ProRes
or FFV1 file. Fine detail was unchanged.

Six seconds of it were enlarged with Real-ESRGAN: all 360 pictures, even movement (1.07), and flicker halved from 4.00 to 2.00. It looked natural
side by side. Apple's models and VHS2HD haven't been tried on it.

### File sizes

H.264 as an archive came to 14.4 Mbit/s, "Watch and keep" to 5.4, and ProRes HQ to 62.6. All are within the ranges the app shows.

### Sound input level

The Linux driver sets register `0xc1eb` to `0x30`. With a normal tape, that reached the 16-bit limit in about 1% of
left and 5–6% of right samples, which is audible distortion. Peaks out of 32,768 with the same camcorder:

| `0xc1eb` | Left | Right | |
| --- | --- | --- | --- |
| `0x30` | 32768 | 32768 | Distorted |
| `0x10` | 22818 | 28750 | Clean, little headroom |
| `0x00` | 13166 | 14437 | Clean. Used by TapeBridge |

At `0x00`, silence peaks at about 22 once the adapter's constant offset (about −1660) is removed. Anything below 60
counts as silence. The first second after the adapter starts has 400–700 full-scale samples, and is dropped.

### The camcorder's own USB port

With USB Stream turned on, the DCR-TRV19 never appeared on the Mac's USB bus, including during a 25-minute
watch. Other people's reports list these cameras in that mode as `054c:00c0`, using a private Sony protocol. We found no
Mac or Linux driver for it.

### Blank edges

Two stills from a real tape had the same edges: 2 columns on the left, 8 on the right, and 4 lines at the top and
bottom, all pure black. Automatic trimming is tested against those numbers.

## Choosing the picture and sound methods

Measured on a synthetic clip: a sharp moving picture, reduced to interlaced standard definition with added noise,
then compared with the perfect original. VMAF runs from 0 to 100 and higher is better. Real tapes will differ.

| Deinterlacing | VMAF | | Noise reduction, after bwdif | VMAF | Colour PSNR | Speed |
| --- | --- | --- | --- | --- | --- | --- |
| **bwdif** | 79.6 | | None | 79.6 | 34.8 | |
| w3fdif | 76.9 | | hqdn3d | 80.1 | 35.7 | 212 fps |
| yadif | 76.6 | | **atadenoise**, while recording | 80.4 | 37.3 | 218 fps |
| estdif | 74.6 | | nlmeans | 79.2 | 39.4 | 20 fps, too slow |
| Half the frames | 62.9 | | **Apple's filter at 0.3**, in Improve | 83.5 | 38.4 | 349 fps |

| Enlarging to 1080 lines | VMAF |
| --- | --- |
| Plain (lanczos) | 45.4 |
| Apple's 2× model alone | 51.8 |
| Apple's noise filter, then plain | 50.4 |
| **Apple's noise filter, then its 2× model** | 58.1, or 54.5 after H.264 on the way in and out |

On a real still the 2× model was slightly sharper, also sharpened the noise, and left the face recognisably the
same. Slower x264 presets gave no better picture at the same file size (87.0 to 87.4), so recording uses `veryfast`.

**AI models.** [How they were chosen](models.md) has the comparison, which was by eye. Speeds there were measured on an M4 Pro.

**Sound.** The engine's loudness agrees with FFmpeg's own meter to within 0.3 LUFS. On synthetic speech with one loud
clap, the 0.5.0 method, which looked only at the peak, left quiet voices at −40 dB. The new one brings them to −23 dB.
Hiss reduction lowered steady background noise by about 8 dB. Repairing clipped sound (`adeclip`) made no difference
when 42% of samples were cut off, so it isn't offered.

**Channels.** Tested on finished files with known tones: stereo kept, swapped, balanced, mixed and reduced to one
side; a mono recording with one side at half volume evened to within 0.3 dB; an upside-down side turned over and mixed
to mono without cancelling. Every result measured −18 LUFS within 0.5. Moving the sound by ±200 ms landed within 10 ms,
and left the picture's data identical. None of these faults has been seen on a real tape yet.

**Shape.** Guessing 4:3 or 16:9 from the proportions of faces was tried on the two real stills. Apple's Vision found
no usable face in one, and gave measurements that varied too much from face to face in the other. It isn't used.

## With a simulated tape

`make test` covers the engine, the app's logic, its controller, and finished files in every format, checked
with a separate copy of FFmpeg. One of them lets a tape end by itself, and checks that the movie keeps 6 seconds of the blank ending.
Also checked by hand:

- The picture keeps moving while a menu is open.
- A stopped camcorder's screen ends a recording after 5 minutes, and a chosen length ends it on time.
- Recording, choosing a taken name, and improving the sound and picture together, by clicking through the app.
- Changing the sound of a two-hour movie took about a minute. "Even out" adds about 3 minutes.
- Comparing before and after on the live picture, including noise reduction, and showing what is cut off.
- Looking for a new version, by asking GitHub about another public project.
- The Intel half of the app, run through Rosetta on Apple Silicon: the app opens, improves a picture with Real-ESRGAN, and the
  engine passes the recording and clip tests.

## Improving clips

`make test` makes eleven kinds of clip, among them DVD, camcorder DV, Xvid, WMV, Motion JPEG, PAL, WebM, 3GP, HD and one without sound.
It opens and re-makes each, plays three of them, and checks length, size, shape, colours, and that the sound starts when it should. It also checks that:

- the picture on screen and the saved movie have the same colours, to within 3 steps of 255 on average, with a strong look applied;
- untouched sound is copied bit for bit;
- both kinds of AI network give the same result on the graphics processor as in PyTorch, to within 2 steps of 255;
- a download that isn't exactly the tested file is deleted, and deleting a model leaves nothing behind;
- cancelling leaves no file behind, and the original is never touched.

By hand, with a made-up noisy clip: opening it through Open With, playing, dragging the line and the ends, the automatic look, downloading
Real-ESRGAN and VHS2HD from GitHub, its still preview, Try 5 Seconds, saving a 12-second clip with it (all 720 pictures, in 80 seconds), and comparing
the result with the original. Also a file that isn't a movie, and light and dark mode.

## Not tested

- A real Intel Mac, and any macOS other than 27. On GitHub, every test passes on macOS 15 on both an Apple silicon and an Intel Mac, but with a simulated tape and nobody watching.
- Recording a playing tape with 0.8.0 or 1.0.0, which record the same way, including the corrected order, the new file types and the live noise preview.
- Apple's models and VHS2HD on a real tape in motion.
- AI models on an Intel Mac or on Apple silicon older than an M4 Pro. Expect them to be much slower.
- A full-length tape, and whether picture and sound stay together over hours. They are known to part when many pictures go missing.
- PAL tapes and S-Video.
- Other adapters, including driver-free (UVC) capture sticks.
