#!/bin/bash
# Builds the FFmpeg and libusb that ship inside TapeBridge.app, from pinned official source,
# for both Apple Silicon and Intel. Only the parts TapeBridge uses are included; there is no
# networking code. Results go to build/deps/universal. Set ARCHS="arm64" for a quicker local build.
set -euo pipefail
cd "$(dirname "$0")/.."
SCRIPT="$PWD/scripts/build-dependencies.sh"
ROOT="$PWD/build/deps"; SOURCES="$ROOT/sources"; WORK="$ROOT/work"; UNIVERSAL="$ROOT/universal"
ARCHS="${ARCHS:-arm64 x86_64}"
export MACOSX_DEPLOYMENT_TARGET=13.0

FFMPEG=ffmpeg-9.0.1;   FFMPEG_SHA=cf38e0e28c7e5605942c4a77755349b0145804a397af37eb1fb4c77cb237f635
LIBUSB=libusb-1.0.30;  LIBUSB_SHA=fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf
NASM=nasm-3.02;        NASM_SHA=87336eba53b4acfe917424ab5d500d2b0054d9f5148d35c2273ccf2cfb712f0d
X264_COMMIT=b35605ace3ddf7c1a5d67a2eb553f034aef41d55

STAMP="$ARCHS $(shasum -a 256 "$SCRIPT" | cut -c1-16)"
if [ "$(cat "$UNIVERSAL/stamp" 2>/dev/null)" = "$STAMP" ]; then echo "Dependencies are up to date."; exit 0; fi
JOBS=$(( $(sysctl -n hw.ncpu) - 2 )); [ "$JOBS" -ge 2 ] || JOBS=2
rm -rf "$WORK" "$UNIVERSAL"; mkdir -p "$SOURCES" "$WORK" "$UNIVERSAL/licenses"

# Runs a command quietly; shows the end of its output only if it fails.
logged() { local log="$WORK/$1.log"; shift; "$@" >>"$log" 2>&1 || { echo "Failed: $*" >&2; tail -30 "$log" >&2; exit 1; }; }
# Runs functions side by side and stops if any of them fails.
together() { local pids=() pid job; for job in "$@"; do $job & pids+=($!); done; for pid in "${pids[@]}"; do wait "$pid" || exit 1; done; }

# --- Download and verify -----------------------------------------------------------------------

fetch() { # url file sha256
    if [ ! -f "$SOURCES/$2" ]; then
        curl -fsSL --proto '=https' --retry 2 -o "$SOURCES/$2.part" "$1"
        mv "$SOURCES/$2.part" "$SOURCES/$2"
    fi
    echo "$3  $SOURCES/$2" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch: $2" >&2; exit 1; }
}
fetch_ffmpeg() { fetch "https://ffmpeg.org/releases/$FFMPEG.tar.xz" "$FFMPEG.tar.xz" "$FFMPEG_SHA"; }
fetch_libusb() { fetch "https://github.com/libusb/libusb/releases/download/v1.0.30/$LIBUSB.tar.bz2" "$LIBUSB.tar.bz2" "$LIBUSB_SHA"; }
fetch_nasm()   { fetch "https://www.nasm.us/pub/nasm/releasebuilds/3.02/$NASM.tar.xz" "$NASM.tar.xz" "$NASM_SHA"; }
fetch_x264() { # x264 has no release archives, so the commit itself is the checksum
    [ -f "$SOURCES/x264-$X264_COMMIT.tar.gz" ] && return
    git init -q "$WORK/x264-git"
    git -C "$WORK/x264-git" fetch -q --depth 1 https://code.videolan.org/videolan/x264.git "$X264_COMMIT"
    [ "$(git -C "$WORK/x264-git" rev-parse FETCH_HEAD)" = "$X264_COMMIT" ]
    git -C "$WORK/x264-git" archive --format=tar.gz --prefix=x264/ -o "$SOURCES/x264-$X264_COMMIT.tar.gz" FETCH_HEAD
}

# --- Build one architecture --------------------------------------------------------------------

build_x264() { # arch
    local dir="$WORK/$1/x264"; cd "$dir"
    local host="$1-apple-darwin"; [ "$1" = arm64 ] && host=aarch64-apple-darwin
    local assembler=(); [ "$1" = x86_64 ] && assembler=(AS="$WORK/assembler")
    logged "x264-$1" env CC="clang -arch $1" ${assembler[@]+"${assembler[@]}"} ./configure --host="$host" --prefix="$WORK/$1/out" \
        --enable-static --disable-cli --disable-opencl --enable-pic
    logged "x264-$1" make -j"$JOBS" install-lib-static
}
build_libusb() { # arch
    cd "$WORK/$1/$LIBUSB"
    logged "libusb-$1" ./configure CC="clang -arch $1" --host="$1-apple-darwin" --prefix="$WORK/$1/out" \
        --disable-static --disable-dependency-tracking
    logged "libusb-$1" make -j2 install
}
# What people have on old disks and phones: tapes captured by other programs, DVDs, camcorder and camera files.
CLIP_FILES=rawvideo,pcm_s16le,matroska,mov,avi,mpegps,mpegts,mpegvideo,dv,asf,flv,ogg
CLIP_PICTURES=rawvideo,ffv1,prores,h264,hevc,mpeg1video,mpeg2video,mpeg4,msmpeg4v1,msmpeg4v2,msmpeg4v3,h263,flv,wmv1,wmv2,wmv3,vc1
CLIP_PICTURES+=,dvvideo,mjpeg,mjpegb,vp8,vp9,theora,cinepak,indeo3,indeo5,svq1,svq3,huffyuv,ffvhuff,utvideo,v210,dnxhd,cfhd
CLIP_SOUND=pcm_s8,pcm_u8,pcm_s16le,pcm_s16be,pcm_s16le_planar,pcm_s16be_planar,pcm_s24le,pcm_s24be,pcm_s32le,pcm_s32be,pcm_f32le,pcm_alaw,pcm_mulaw,pcm_dvd,pcm_bluray
CLIP_SOUND+=,aac,ac3,eac3,mp1float,mp2float,mp3float,alac,flac,opus,vorbis,wmav1,wmav2,wmapro,amrnb,qdm2,adpcm_ima_qt,adpcm_ima_wav,adpcm_ms
CLIP_PARSERS=h264,hevc,ffv1,prores,mpegvideo,mpeg4video,h263,vc1,mjpeg,vp8,vp9,dnxhd,aac,ac3,mpegaudio,opus,vorbis,flac
PICTURE_FILTERS=bwdif,atadenoise,split,vstack,crop,scale,setsar,setfield,format,fps,lut3d,convolution,null,copy,trim,transpose,hflip,vflip,rotate
SOUND_FILTERS=aformat,anull,aresample,volume,pan,apad,highpass,afade,loudnorm,alimiter,afftdn,atrim
build_ffmpeg() { # arch
    local out="$WORK/$1/out"; cd "$WORK/$1/$FFMPEG"
    logged "ffmpeg-$1" ./configure --pkg-config="$WORK/find-x264" --prefix="$out" \
        --cc="clang -arch $1" --arch="$1" --target-os=darwin --enable-cross-compile --x86asmexe="$WORK/assembler" \
        --extra-cflags="-I$out/include" --extra-ldflags="-L$out/lib" \
        --enable-gpl --enable-libx264 --enable-videotoolbox \
        --disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug \
        --disable-ffplay --disable-avdevice --enable-static --disable-shared \
        --enable-protocol=file,pipe \
        --enable-demuxer="$CLIP_FILES" --enable-decoder="$CLIP_PICTURES,$CLIP_SOUND" --enable-parser="$CLIP_PARSERS" \
        --enable-muxer=matroska,mov,mp4,pcm_s16le,rawvideo,null \
        --enable-encoder=libx264,h264_videotoolbox,hevc_videotoolbox,prores_ks,ffv1,aac,pcm_s16le,rawvideo,wrapped_avframe \
        --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb,aac_adtstoasc,extract_extradata \
        --enable-filter="$PICTURE_FILTERS,$SOUND_FILTERS"
    logged "ffmpeg-$1" make -j"$JOBS" ffmpeg ffprobe
    for program in ffmpeg ffprobe; do cp "$program" "$out/$program"; strip -x "$out/$program" 2>/dev/null; done
}

# --- Put it together ---------------------------------------------------------------------------

together fetch_ffmpeg fetch_libusb fetch_nasm fetch_x264
for arch in $ARCHS; do
    mkdir -p "$WORK/$arch"
    for source in "$FFMPEG.tar.xz" "$LIBUSB.tar.bz2" "x264-$X264_COMMIT.tar.gz"; do tar -xf "$SOURCES/$source" -C "$WORK/$arch"; done
done
case " $ARCHS " in *" x86_64 "*)
    tar -xf "$SOURCES/$NASM.tar.xz" -C "$WORK"; mv "$WORK/$NASM" "$WORK/nasm"; cd "$WORK/nasm"
    logged nasm ./configure; logged nasm make -j"$JOBS" nasm
    # Apple's linker rejects object files that don't say which system they are for.
    echo "%pragma macho build_version macos, ${MACOSX_DEPLOYMENT_TARGET/./, }" > "$WORK/macos.inc"
    printf '#!/bin/sh\nexec "%s/nasm/nasm" -P "%s/macos.inc" "$@"\n' "$WORK" "$WORK" > "$WORK/assembler"
    chmod +x "$WORK/assembler" ;;
esac
# FFmpeg insists on pkg-config to find x264. We know where it is, so answer for it.
printf '#!/bin/sh\ncase "$*" in *--libs*) echo "-lx264 -lpthread -lm" ;; esac\n' > "$WORK/find-x264"; chmod +x "$WORK/find-x264"
jobs=(); for arch in $ARCHS; do jobs+=("build_x264 $arch" "build_libusb $arch"); done
together "${jobs[@]}"
# FFmpeg already uses every core, so its architectures take turns.
for arch in $ARCHS; do build_ffmpeg "$arch"; done

FIRST="$WORK/${ARCHS%% *}"
merge() { local inputs=() arch; for arch in $ARCHS; do inputs+=("$WORK/$arch/out/$1"); done; lipo -create "${inputs[@]}" -output "$UNIVERSAL/$2"; }
merge ffmpeg ffmpeg
merge ffprobe ffprobe
merge lib/libusb-1.0.0.dylib libusb-1.0.0.dylib
install_name_tool -id @rpath/libusb-1.0.0.dylib "$UNIVERSAL/libusb-1.0.0.dylib" 2>/dev/null
codesign --force --sign - "$UNIVERSAL/libusb-1.0.0.dylib" "$UNIVERSAL/ffmpeg" "$UNIVERSAL/ffprobe" 2>/dev/null
cp "$FIRST/out/include/libusb-1.0/libusb.h" "$UNIVERSAL/"
cp "$FIRST/x264/COPYING" "$UNIVERSAL/licenses/x264-GPL-2.0.txt"
cp "$FIRST/$LIBUSB/COPYING" "$UNIVERSAL/licenses/libusb-LGPL-2.1.txt"
cp "$FIRST/$FFMPEG/COPYING.GPLv2" "$UNIVERSAL/licenses/ffmpeg-GPL-2.0.txt"
echo "$STAMP" > "$UNIVERSAL/stamp"
echo "Built FFmpeg and libusb for $ARCHS in $UNIVERSAL"
