# Contributing

Reports from other adapters, tapes and Macs are the most useful thing right now, even if everything worked.

## Making a change

1. Install Xcode, which the tests need, and `brew install ffmpeg`.
2. Run `make test` before and after. It needs no adapter, and takes under a minute once everything is built.
   `scripts/test.sh clips` runs one part of it.
3. Read [where things are](docs/architecture.md#where-things-are) first. In short: decisions go in `TapeBridgeKit` with a test,
   hardware goes behind `source.h`, views only show things, and a module uses only the ones listed for it. The tests check that last one.
4. If you change what the engine prints or accepts, update [its protocol](docs/engine-protocol.md) in the same
   pull request.
5. Say what you tested on real hardware and what you didn't.

To add an AI model, follow [these steps](docs/models.md#adding-a-model-to-the-list). Everyone taking part follows the
[code of conduct](CODE_OF_CONDUCT.md).

Never commit footage, sound samples or logs from anyone's tapes. The README's pictures show a made-up one, which
`make-demo-tape.swift` and `make-banner.swift` in `scripts/assets` draw.

## Trying things without a tape

| | |
| --- | --- |
| File › Use a Simulated Tape | A moving picture with sound on one side |
| `TAPEBRIDGE_SIMULATE=2`, `3` or `4` | A blank screen, a stopped camcorder, or a tape that ends after 4 seconds |
| `TAPEBRIDGE_TAPE_END_SECONDS=10` | How long a blank, silent tape runs before it counts as ended, instead of 5 minutes |
| `TAPEBRIDGE_PREFERENCES=name` | Keeps a test run away from your own settings |
| `TAPEBRIDGE_MODELS=folder` | Keeps a test run away from your own AI models |
| `TAPEBRIDGE_ENGINE=path` | Uses another build of the engine. Debug builds only |

```bash
open -n --env TAPEBRIDGE_SIMULATE=3 --env TAPEBRIDGE_PREFERENCES=dev.tapebridge.test build/TapeBridge.app
```

## Style

Write for the person who has to change it next. Comments say why, not what. Text in the app uses words
someone's parents would use: "sound", not "audio signal".

USB register values come from the Linux driver. If you change one, note how you measured the difference.

## Publishing a release

1. Update the version in `Info.plist` and the top of the changelog, and merge that.
2. Push a tag with the same number: `git tag v1.2.3 && git push origin v1.2.3`.

[release.yml](.github/workflows/release.yml) then runs every test, builds the app, and puts it on the releases page beside the source of its GPL
and LGPL parts. With the signing secrets listed in that file, the app is notarized by Apple and published. Without them, the release
stays a draft for a maintainer to finish. To practise without publishing anything, start the Release workflow by hand on GitHub's Actions page.

The app looks at the newest published release once a day (`TapeBridgeRepository` in `Info.plist`), compares its tag with its own version, and
offers a link. It ignores drafts and pre-releases.

`make package` does the same on your own Mac. To have Apple notarize that, save your credentials once with
`xcrun notarytool store-credentials TapeBridge`, then run `NOTARY_PROFILE=TapeBridge make package`. Use Xcode 26 or later: with an older one the
app works, but without Apple's own AI models.
