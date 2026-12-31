"""Pack the original PNG iconset into Apple's ICNS container."""
import pathlib
import struct
import sys

source, output = [pathlib.Path(p) for p in sys.argv[1:]]
# PNG-backed ICNS elements: normal and retina sizes.
types = {
  "icp4":"icon_16x16.png", "icp5":"icon_32x32.png",
  "icp6":"icon_32x32@2x.png", "ic07":"icon_128x128.png",
  "ic08":"icon_256x256.png", "ic09":"icon_512x512.png",
  "ic10":"icon_512x512@2x.png", "ic11":"icon_16x16@2x.png",
  "ic12":"icon_32x32@2x.png", "ic13":"icon_128x128@2x.png",
  "ic14":"icon_256x256@2x.png"
}
parts = []
for kind, name in types.items():
    data = (source/name).read_bytes()
    parts.append(struct.pack(">4sI",kind.encode(), len(data)+8)+data)
payload = b"".join(parts)
output.write_bytes(struct.pack(">4sI",b"icns",len(payload)+8)+payload)
