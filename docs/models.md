# AI models

Improve can pass every picture through an AI model that adds detail. All of them run on the Mac itself. Two can be
downloaded in the app, one is built into macOS, and people can add files of their own.

| Model | Size | Licence | Speed at 720 × 480 on an M4 Pro | Result |
| --- | --- | --- | --- | --- |
| Apple's noise filter and 2× model | Built into macOS 26, Apple silicon only | Part of macOS | About 160 pictures a second | Careful |
| [Real-ESRGAN general v3](https://github.com/xinntao/Real-ESRGAN) | 10 MB | BSD 3-Clause | About 10 | Clean and sharp |
| [VHS2HD](https://github.com/starinspace/StarinspaceUpscale) | 30 MB | CC BY-SA 4.0 | About 1.3 | Most natural, very slow |

An MP4 with smooth motion has 60 pictures a second, so an hour of tape is about 216,000 pictures: some 20 minutes with Apple's
models, 6 hours with Real-ESRGAN and nearly two days with VHS2HD. The app shows the size of a download on its button, and
once a model is chosen, how long the clip will take on that Mac.

## Rules

- **Nothing is downloaded by itself.** A model is fetched when someone clicks Get, straight from its author's page on GitHub.
- **Only the file that was tested.** Its size and SHA-256 are in the source. Anything else is deleted.
- **Easy to remove.** The ⋯ menu beside a model deletes it. Files are in `~/Library/Application Support/TapeBridge/Models`.
- **Model files can't run code.** A `.pth` file is a Python pickle, which can hold a program. `ModelWeights` reads only the
  few instructions needed for lists of numbers, checks every length, and refuses the rest. `.safetensors` has no such risk.
- **Free licences only.** The licence has to let anyone use the results for anything, including to sell.

## How these were chosen

From the models listed by [OpenModelDB](https://openmodeldb.info) for tapes, video and general use, in December 2026. They were
compared by eye on two stills from a real tape, which are private and not in this repository. There is no measured
quality score for them yet, and no comparison on a moving picture from a real tape.

| Considered | Why not |
| --- | --- |
| Nomos compact | Hardly changed the picture |
| 2x-LiveActionV1-SPAN | Its licence forbids commercial use |
| 2x-90s-Trek (MIT) | Only on a file-sharing site, so the app can't fetch it reliably. It can be added by hand |
| SeedVR2, FlashVSR | Many gigabytes, and far too slow on a Mac for a whole tape |

## How they are used

- Real-ESRGAN comes as two versions of one network: one cleans strongly, one keeps the grain. **Cleaning** mixes their
  numbers, as its authors suggest. The app starts at 60%, because at full strength faces look painted.
- Models may shift colours. After each picture, broad areas get their original colours back and only the new detail is kept.
- Networks make pictures 2 or 4 times as wide. Smaller sizes are averaged down from that, which looks better than a
  network made for less.
- Pictures above 1280 × 720 are refused. They are sharper than what these models were made for, and would take days.

## Adding a model to the list

1. Check that it is one of the two designs in [NetworkDesign.swift](../Sources/TapeBridgeKit/Models/NetworkDesign.swift):
   Compact (`SRVGGNetCompact`) or RealPLKSR. If someone can add the file with **Add a Model File…**, it is.
2. Check the licence at its source, not on a list. It has to allow commercial use.
3. Add a `ModelListing` to [ModelCatalog.swift](../Sources/TapeBridgeKit/Models/ModelCatalog.swift), with an address that won't change, such as a
   GitHub release, and the output of `shasum -a 256`.
4. Say in the pull request what you compared it with, and add it to the table above.

A new design needs three things: a case in `NetworkDesign` that checks the shape of every layer, the same steps for Metal in
[NetworkModel.swift](../Sources/TapeBridge/Models/NetworkModel.swift), and a tiny network from
[make-test-models.py](../scripts/assets/make-test-models.py) so that a test can compare the result with PyTorch's.
