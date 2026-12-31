# Third-party components

Original TapeBridge code is MIT-licensed. The USBTV007 register tables in
`video_registers.h` and `sound_registers.h` in `Engine/src/source` were adapted from the
Linux USBTV driver under its BSD-style alternative license. The original notices
and full terms are retained in those headers. TapeBridge is not an official
Linux, Fushicai, Apple, Sony, or EasyCAP project.

- Linux USBTV video and core: Lubomir Rintel (2013, 2016)
- Linux USBTV audio: Federico Simoncelli (2013)
- Upstream: <https://github.com/torvalds/linux/tree/master/drivers/media/usb/usbtv>

## Programs included in the app

TapeBridge.app contains these separate programs. TapeBridge runs FFmpeg as its own process.
Their full licenses are in `TapeBridge.app/Contents/Resources/Licenses`.

| Part | Version | License |
| --- | --- | --- |
| [FFmpeg](https://ffmpeg.org/), `Contents/Helpers/ffmpeg` and `ffprobe` | 9.0.1 | GPL-2.0-or-later, because it includes x264 |
| [x264](https://www.videolan.org/developers/x264.html), inside FFmpeg | b35605a | GPL-2.0-or-later |
| [libusb](https://libusb.info/), `Contents/Frameworks` | 1.0.30 | LGPL-2.1-or-later |

None of them is modified. The exact source and the script that builds it are published beside every
release as `TapeBridge-third-party-sources.zip`. `scripts/build-dependencies.sh` rebuilds them.
NASM (BSD-2-Clause) is used to build x264 and FFmpeg for Intel. It isn't part of the app.
H.264, HEVC and AAC may be covered by patents in some countries.

## AI models that can be downloaded

These are not part of the app or its source. The app fetches them from their authors' pages when someone asks for them.

| Model | Author | License |
| --- | --- | --- |
| [Real-ESRGAN general v3](https://github.com/xinntao/Real-ESRGAN) | Xintao Wang and others | BSD-3-Clause |
| [VHS2HD](https://github.com/starinspace/StarinspaceUpscale) | asterixcool | CC-BY-SA-4.0 |

TapeBridge runs them with its own code, written from the published descriptions of
[SRVGGNetCompact](https://github.com/xinntao/Real-ESRGAN) (BSD-3-Clause), [PLKSR](https://github.com/dslisleedh/PLKSR) (MIT) and
[RealPLKSR](https://github.com/neosr-project/neosr) (Apache-2.0).

## video_registers.h

```text
/*
 * Copyright (c) 2013,2016 Lubomir Rintel
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions, and the following disclaimer,
 *    without modification.
 * 2. The name of the author may not be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * Alternatively, this software may be distributed under the terms of the
 * GNU General Public License ("GPL").
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
 * "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
 * LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
 * A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
 * OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
 * DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
 * THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 * (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
 * OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */
```

## sound_registers.h

```text
/*
 * Copyright (c) 2013 Federico Simoncelli
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions, and the following disclaimer,
 *    without modification.
 * 2. The name of the author may not be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * Alternatively, this software may be distributed under the terms of the
 * GNU General Public License ("GPL").
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
 * "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
 * LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
 * A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
 * OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
 * DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
 * THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 * (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
 * OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */
```
