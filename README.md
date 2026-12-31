<img src="docs/pictures/banner.webp" alt="TapeBridge: digitize VHS, Hi8 and MiniDV tapes on a Mac with an EasyCAP USB adapter">

<h1 align="center">Digitize old tapes on your Mac</h1>

<p align="center">
  <a href="https://github.com/TCVinNYC/TapeBridge/releases/latest"><img src="https://img.shields.io/github/v/release/TCVinNYC/TapeBridge?label=download&color=2F9E8F&style=flat-square" alt="Newest version"></a>
  <a href="https://github.com/TCVinNYC/TapeBridge/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/TCVinNYC/TapeBridge/ci.yml?branch=main&label=tests&style=flat-square" alt="Test results"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1F6C93?style=flat-square" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Mac-Apple%20silicon%20%26%20Intel-1F6C93?style=flat-square" alt="Apple silicon and Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-F08A3C?style=flat-square" alt="MIT licence"></a>
</p>

<p align="center">
  Save VHS, Hi8, Video8 and MiniDV tapes with a cheap EasyCAP USB adapter, even one that "doesn't work on a Mac".<br>
  Then make them look and sound better.<br>
  <strong>Free, open source, and your videos never leave your Mac.</strong>
</p>

<p align="center">
  <a href="https://github.com/TCVinNYC/TapeBridge/releases/latest/download/TapeBridge-macOS.zip"><strong>Download for Mac</strong></a>
  &nbsp;·&nbsp; <a href="docs/guide.md">Guide</a>
  &nbsp;·&nbsp; <a href="#will-my-easycap-adapter-work">Will my adapter work?</a>
</p>

## Record tapes from a VCR or camcorder

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/record-dark.webp">
  <img src="docs/pictures/record-light.webp" alt="The main window: the tape playing live, sound levels, and what the recording is for">
</picture>

1. **Connect** the camera or VCR to the adapter, and the adapter to the Mac.
2. **Press play.** The picture appears by itself.
3. **Press Record.** It stops by itself when the tape ends.

Say what the recording is for, such as family, YouTube, editing or an archive, and TapeBridge picks the right file.
No driver to install, no password, no settings to learn.

## Improve old videos

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/pictures/before-and-after.jpg">
  <img src="docs/pictures/before-and-after.webp" alt="A line sweeping across a holiday video: grainy and faded before, clean and colourful after">
</picture>

Works on any video, not only your recordings. Drop one in, drag the line, and see exactly what you'll get.

- **Sharper and larger** with AI that runs on your Mac
- **Better colours**, with one click or by hand
- **Clearer sound**: even volume, less hiss, voices on both sides
- **Always a new file.** The original is never changed

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/improve-dark.webp">
  <img src="docs/pictures/improve-light.webp" alt="The Improve window: before and after on one picture, AI models and colour controls">
</picture>

<sub>The tape in these pictures is made up. The before and after is what the app really made of it. AI guesses detail, so check faces and writing.</sub>

## Will my EasyCAP adapter work?

| Adapter | USB ID | |
| --- | --- | --- |
| **Fushicai USBTV007** (many EasyCAPs) | `1b71:3002` | ✅ Tested |
| **UTV007** | `1f71:3301`, `1f71:3306` | Should work, not tested |
| **Driver-free (UVC) sticks** | various | Should work, not tested |
| STK1160, EM28xx, Somagic, Hauppauge | various | ❌ Not supported |

Boxes that look the same can have different chips inside. Plug yours in and click **Video from** to see what it is.

## Install

[Download](https://github.com/TCVinNYC/TapeBridge/releases/latest/download/TapeBridge-macOS.zip), unzip, and drag TapeBridge to Applications.

Apple hasn't checked this version, so the first time macOS will say it can't be opened. Go to **System Settings › Privacy & Security**,
scroll down and choose **Open Anyway**. Or build it yourself with `make run`.

> **New in 1.0, and tested on little hardware:** one adapter, one NTSC camcorder, one Apple silicon Mac.
> See [what has and hasn't been tested](docs/validation.md). Record a few minutes and watch them before you trust it with a whole tape, and
> [tell us how it went](https://github.com/TCVinNYC/TapeBridge/issues/new/choose).

## Common questions

**My EasyCAP doesn't show up in QuickTime or OBS. Is it broken?**
Probably not. Many of these adapters need a driver, and the old Mac ones no longer work on current macOS. TapeBridge talks to the USBTV007 chip directly, so it needs none.

**Which tapes and players work?**
Anything with a yellow video plug: a VCR, or a VHS-C, Video8, Hi8, Digital8 or MiniDV camcorder. Only MiniDV has been tried so far.

**Can I plug the camcorder's own USB port into the Mac?**
Almost never for playing tapes. Use its AV cable and an adapter. [Why](docs/guide.md#which-adapters-work).

**Can AI really restore VHS?**
It can clean up noise and make the picture sharper and larger. It can't bring back what the tape never had, so keep the original too.

## Help save more tapes

You don't need to write code. **The most useful thing is five minutes with your own adapter**, whether it worked or not.

| You have… | You can… |
| --- | --- |
| Any capture adapter | [Report how it went](https://github.com/TCVinNYC/TapeBridge/issues/new?template=hardware_report.md). Most have never been tried |
| PAL tapes, S-Video or an Intel Mac | Try one tape. These are the biggest gaps in [what's been tested](docs/validation.md) |
| A confusing moment in the app | [Tell us](https://github.com/TCVinNYC/TapeBridge/issues/new/choose). Unclear words count as bugs |
| Swift or C | Run `make test`, which needs no adapter, and see [where to start](docs/architecture.md#where-to-start). Support for STK1160 and EM28xx chips would help the most people |

New here? [Contributing](CONTRIBUTING.md) takes two minutes to read. If TapeBridge saved a tape for you, a ⭐ helps the next person find it.

## More

| | |
| --- | --- |
| [Guide](docs/guide.md) | File types and sizes, fixing picture and sound, known limits |
| [AI models](docs/models.md) | What they are, and adding your own |
| [Privacy and security](SECURITY.md) | No account, no analytics. It asks GitHub once a day for a new version, which you can turn off |
| [Architecture](docs/architecture.md) | How it's built |

[MIT](LICENSE). The app also contains FFmpeg with x264 (GPL) and libusb (LGPL) as separate programs. See the [third-party notices](THIRD_PARTY_NOTICES.md).
