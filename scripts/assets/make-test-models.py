#!/usr/bin/env python3
"""Makes the tiny networks in Tests/TapeBridgeTests/Fixtures, and what PyTorch makes of a small picture with them.

ModelTests runs the same networks through Metal and compares. Only needed when the app learns a new kind of
network. Needs PyTorch and NumPy: python3 scripts/assets/make-test-models.py OUTPUT_FOLDER
"""
import json
import pathlib
import struct
import sys
from collections import OrderedDict

import numpy as np
import torch
import torch.nn.functional as F

FEATURES, SCALE = 8, 2
COLOURS_OUT = 3 * SCALE * SCALE


# What the two designs do, written from their papers' reference code:
#   Compact    https://github.com/xinntao/Real-ESRGAN     (SRVGGNetCompact)
#   RealPLKSR  https://github.com/neosr-project/neosr       (from https://github.com/dslisleedh/PLKSR)

def run_compact(weights, picture):
    y, last = picture, max(int(name.split(".")[1]) for name in weights)
    for i in range(last + 1):
        weight = weights[f"body.{i}.weight"]
        y = F.conv2d(y, weight, weights[f"body.{i}.bias"], padding=1) if weight.dim() == 4 else F.prelu(y, weight)
    return F.pixel_shuffle(y, SCALE) + F.interpolate(picture, scale_factor=SCALE, mode="nearest")


def run_plksr(weights, picture):
    def convolve(x, name):
        weight = weights[f"{name}.weight"]
        return F.conv2d(x, weight, weights[f"{name}.bias"], padding=weight.shape[-1] // 2)

    y = convolve(picture, "feats.0")
    numbers = sorted({int(name.split(".")[1]) for name in weights})
    for block in (f"feats.{i}" for i in numbers if f"feats.{i}.refine.weight" in weights):
        z = convolve(F.mish(convolve(y, f"{block}.channel_mixer.0")), f"{block}.channel_mixer.2")
        wide = weights[f"{block}.lk.conv.weight"].shape[0]
        z = torch.cat([convolve(z[:, :wide], f"{block}.lk.conv"), z[:, wide:]], 1)
        z = z * torch.sigmoid(convolve(z, f"{block}.attn.f.0"))
        z = F.group_norm(convolve(z, f"{block}.refine"), 4, weights[f"{block}.norm.weight"], weights[f"{block}.norm.bias"])
        y = y + z
    return F.pixel_shuffle(convolve(y, f"feats.{numbers[-1]}") + picture.repeat_interleave(SCALE * SCALE, 1), SCALE)


def noise(*shape):
    return torch.randn(*shape) * 0.12


def make_compact():
    weights = OrderedDict()
    for i, inputs in ((0, 3), (2, FEATURES)):
        weights[f"body.{i}.weight"], weights[f"body.{i}.bias"] = noise(FEATURES, inputs, 3, 3), noise(FEATURES)
        weights[f"body.{i + 1}.weight"] = noise(FEATURES) + 0.2
    weights["body.4.weight"], weights["body.4.bias"] = noise(COLOURS_OUT, FEATURES, 3, 3), noise(COLOURS_OUT) * 0.2
    return weights


def make_plksr():
    weights = OrderedDict()

    def convolution(name, inputs, outputs, size, bias=1.0):
        weights[f"{name}.weight"], weights[f"{name}.bias"] = noise(outputs, inputs, size, size), noise(outputs) * bias

    convolution("feats.0", 3, FEATURES, 3)
    for i in (1, 2):
        convolution(f"feats.{i}.channel_mixer.0", FEATURES, 2 * FEATURES, 3)
        convolution(f"feats.{i}.channel_mixer.2", 2 * FEATURES, FEATURES, 3)
        convolution(f"feats.{i}.lk.conv", 2, 2, 5)
        convolution(f"feats.{i}.attn.f.0", FEATURES, FEATURES, 3)
        convolution(f"feats.{i}.refine", FEATURES, FEATURES, 1)
        weights[f"feats.{i}.norm.weight"], weights[f"feats.{i}.norm.bias"] = torch.ones(FEATURES) + noise(FEATURES), noise(FEATURES)
    convolution("feats.4", FEATURES, COLOURS_OUT, 3, bias=0.2)
    return {name: weight.half().float() for name, weight in weights.items()}  # saved with half the digits


def save_safetensors(weights, path):
    header, data = {}, b""
    for name, weight in weights.items():
        values = weight.half().numpy().tobytes()
        header[name] = {"dtype": "F16", "shape": list(weight.shape), "data_offsets": [len(data), len(data) + len(values)]}
        data += values
    text = json.dumps(header).encode()
    path.write_bytes(struct.pack("<Q", len(text)) + text + data)


def test_picture(width=96, height=64):
    """ModelTests makes the same picture."""
    y, x = np.mgrid[0:height, 0:width]
    colours = np.stack([(x * 2 + y) % 256, (y * 3 + 40) % 256, (x * y // 9) % 256], -1).astype(np.uint8)
    return torch.from_numpy(colours).float().permute(2, 0, 1)[None] / 255


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = pathlib.Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    torch.manual_seed(7)
    torch.set_grad_enabled(False)
    compact, plksr = make_compact(), make_plksr()
    torch.save({"params_ema": compact}, folder / "tiny-compact.pth")
    save_safetensors(plksr, folder / "tiny-plksr.safetensors")
    for name, run, weights in (("tiny-compact", run_compact, compact), ("tiny-plksr", run_plksr, plksr)):
        result = run(weights, test_picture())[0].permute(1, 2, 0).numpy()
        result[::7, ::5].astype("<f4").tofile(folder / f"{name}.expected")  # a sample of it is enough


if __name__ == "__main__":
    main()
