#!/usr/bin/env python3
"""Opens, plays and re-makes finished clips of many kinds with the real engine, then checks the results.

Usage: clip_tests.py ENGINE [command prefix, such as: arch -x86_64]
"""
import json
import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor

from recording_tests import ENGINE, engine, event, loudness, sides

SECONDS = 3
MOVING, FIELDS = "testsrc2=s=720x480:r=30000/1001", "testsrc2=s=720x480:r=60000/1001,tinterlace=interleave_bottom,setsar=8/9"
X264 = ["-c:v", "libx264", "-preset", "ultrafast"]

# File name: (picture, encoder options, what the engine should say about it)
CLIPS = {
    "dvd.vob": (FIELDS, ["-c:v", "mpeg2video", "-flags", "+ildct+ilme", "-b:v", "6M", "-c:a", "ac3"], (720, 480, "8/9", "60000/1001", 1, "ac3")),
    "camcorder.avi": (FIELDS, ["-c:v", "dvvideo", "-pix_fmt", "yuv411p", "-c:a", "pcm_s16le"], (720, 480, "8/9", "60000/1001", 1, "pcm_s16le")),
    "xvid.avi": (MOVING, ["-c:v", "mpeg4", "-vtag", "xvid", "-c:a", "libmp3lame"], (720, 480, "1/1", "30000/1001", 0, "mp3")),
    "old.wmv": (MOVING, ["-c:v", "wmv2", "-b:v", "4M", "-c:a", "wmav2"], (720, 480, "1/1", "30000/1001", 0, "wmav2")),
    "camera.avi": (MOVING, ["-c:v", "mjpeg", "-q:v", "3", "-pix_fmt", "yuvj422p", "-c:a", "pcm_s16le"], (720, 480, "1/1", "30000/1001", 0, "pcm_s16le")),
    "pal.ts": ("testsrc2=s=720x576:r=25,setsar=16/15", ["-c:v", "mpeg2video", "-b:v", "8M", "-c:a", "mp2"], (720, 576, "16/15", "25/1", 0, "mp2")),
    "web.webm": ("testsrc2=s=640x360:r=30", ["-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "8", "-c:a", "libopus"], (640, 360, "1/1", "30/1", 0, "opus")),
    "phone.3gp": ("testsrc2=s=352x288:r=15", ["-c:v", "h263", "-b:v", "1M", "-c:a", "aac"], (352, 288, "1/1", "15000/1000", 0, "aac")),
    "hd.mp4": ("testsrc2=s=1280x720:r=30", [*X264, "-colorspace", "bt709", "-c:a", "aac"], (1280, 720, "1/1", "30/1", 0, "aac")),
    "odd.mkv": ("testsrc2=s=641x361:r=24", [*X264, "-pix_fmt", "yuv444p", "-c:a", "flac"], (640, 360, "1/1", "24/1", 0, "flac")),
    "silent.mov": (MOVING, [*X264, "-an"], (720, 480, "1/1", "30000/1001", 0, "none")),
}
# Plain colours, so that any mistake in handling them shows: file name, size and pixel format.
COLOURS = {"sd.mp4": ("640x480", "yuv420p", "bt470bg"), "hd-bars.mp4": ("1280x720", "yuv420p", "bt709"), "full-range.mov": ("640x480", "yuvj420p", "bt470bg")}


def ffmpeg(*arguments):
    subprocess.run(["ffmpeg", "-v", "error", *map(str, arguments)], check=True)


def make_clip(path, picture, options):
    """With a tone that starts after one second."""
    ffmpeg("-f", "lavfi", "-i", picture, "-f", "lavfi", "-i", "aevalsrc='gte(t,1)*0.2*sin(2*PI*440*t)|gte(t,1)*0.2*sin(2*PI*440*t)':s=48000", "-t", SECONDS, *options, path)


def facts(path):
    report = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path]))
    found = {stream["codec_type"]: stream for stream in reversed(report["streams"])}
    return found.get("video"), found.get("audio"), float(report["format"]["duration"])


def average_colours(path, *before):
    """The average red, green and blue of 8 x 2 areas of the second picture. In 16 bits, or FFmpeg for Intel is off by up to 4."""
    return subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, *before, "-vf", "select=eq(n\\,1),scale=out_range=pc:flags=accurate_rnd,format=gbrp16,scale=8:2:flags=area+accurate_rnd,format=rgb24", "-frames:v", "1", "-f", "rawvideo", "-"])


def cube(path, change):
    """A table that turns every colour into what `change` makes of it."""
    steps = [i / 16 for i in range(17)]
    lines = [" ".join(f"{x:.5f}" for x in change(r, g, b)) for b in steps for g in steps for r in steps]
    path.write_text("LUT_3D_SIZE 17\n" + "\n".join(lines) + "\n")
    return path


class ClipTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        cls.folder = pathlib.Path(os.path.realpath(temporary.name))
        (cls.folder / "new").mkdir()
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(lambda item: make_clip(cls.folder / item[0], *item[1][:2]), CLIPS.items()))
            list(pool.map(lambda item: ffmpeg("-f", "lavfi", "-i", f"smptebars=s={item[1][0]}:r=30:d=1", "-vf", f"scale=out_color_matrix={item[1][2]}:out_range={'pc' if 'j' in item[1][1] else 'tv'}",
                                              "-pix_fmt", item[1][1], "-colorspace", item[1][2], *X264, "-crf", "4", cls.folder / item[0]), COLOURS.items()))

    def fifo(self, name):
        path = self.folder / name
        os.mkfifo(path)
        self.addCleanup(path.unlink)
        return path

    def assertSameColours(self, first, second, within=3):
        for a, b in zip(first, second):
            self.assertAlmostEqual(a, b, delta=within, msg=f"{list(first)}\n{list(second)}")

    def test_understands_many_kinds(self):
        for name, (_, _, (width, height, shape, rate, interlaced, sound)) in CLIPS.items():
            with self.subTest(name):
                found = event(engine("--inspect", self.folder / name), "CLIP")
                self.assertEqual((int(found["width"]), int(found["height"]), found["shape"], found["rate"], int(found["interlaced"]), found["sound"]), (width, height, shape, rate, interlaced, sound))
                self.assertAlmostEqual(float(found["seconds"]), SECONDS, delta=0.15)

    def test_saves_a_part_of_every_kind(self):
        def save(name):
            return engine("--render", self.folder / name, "--record", self.folder / "new" / f"{name}.mp4", "--from", "0.5", "--to", "2.5", "--sound", "manual", "--gain-db", "3")
        with ThreadPoolExecutor(4) as pool:
            results = dict(zip(CLIPS, pool.map(save, CLIPS)))
        for name, (_, _, (width, height, shape, rate, _, sound)) in CLIPS.items():
            with self.subTest(name):
                self.assertEqual(results[name].returncode, 0, results[name].stderr)
                progress = [float(line.split("seconds=")[1].split()[0]) for line in results[name].stdout.splitlines() if line.startswith("PROGRESS ")]
                self.assertTrue(progress and progress == sorted(progress) and 0 <= progress[0] and progress[-1] < 2.1, progress)
                video, audio, seconds = facts(self.folder / "new" / f"{name}.mp4")
                self.assertEqual((video["codec_name"], video["width"], video["height"], video["sample_aspect_ratio"]), ("h264", width, height, shape.replace("/", ":")))
                top, bottom = map(int, rate.split("/"))
                self.assertAlmostEqual(int(video["nb_frames"]), 2 * top / bottom, delta=1)
                self.assertAlmostEqual(seconds, 2, delta=0.05)
                self.assertEqual(audio is None, sound == "none")
                if audio:
                    self.assertAlmostEqual(sides(self.folder / "new" / f"{name}.mp4")[2], 0.5, delta=0.06, msg="the tone still starts when it should")

    def test_colours_survive(self):
        table = cube(self.folder / "same.cube", lambda r, g, b: (r, g, b))
        for name in COLOURS:
            for number, options in enumerate([[], ["--look", table], ["--codec", "prores"], ["--enlarge", "2"]]):
                with self.subTest(f"{name} {options}"):
                    new = self.folder / "new" / f"{name}-{number}.{'mov' if '--codec' in options else 'mp4'}"
                    result = engine("--render", self.folder / name, "--record", new, *options)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertSameColours(average_colours(self.folder / name), average_colours(new))

    def test_a_look_changes_colours_and_sharpens(self):
        table = cube(self.folder / "swap.cube", lambda r, g, b: (b, g, r / 2))
        new = self.folder / "new" / "swapped.mp4"
        result = engine("--render", self.folder / "sd.mp4", "--record", new, "--look", table)
        self.assertEqual(result.returncode, 0, result.stderr)
        before = average_colours(self.folder / "sd.mp4")
        wanted = [value for i in range(0, len(before), 3) for value in (before[i + 2], before[i + 1], before[i] // 2)]
        self.assertSameColours(wanted, average_colours(new), within=5)
        sizes = {}
        for sharpen in (0, 80):
            path = self.folder / "new" / f"sharp-{sharpen}.mp4"
            engine("--render", self.folder / "camera.avi", "--record", path, "--sharpen", sharpen)
            sizes[sharpen] = path.stat().st_size
        self.assertGreater(sizes[80], sizes[0] * 1.05, "a sharper picture has more to store")

    def test_untouched_sound_is_copied(self):
        def sound(path):
            return subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-c", "copy", "-f", "md5", "-"])
        new = self.folder / "new" / "copied.mp4"
        self.assertEqual(engine("--render", self.folder / "hd.mp4", "--record", new, "--sound", "original", "--crop", "100:0:1000:700").returncode, 0)
        self.assertEqual(sound(self.folder / "hd.mp4"), sound(new))
        self.assertEqual([facts(new)[0][key] for key in ("width", "height")], [1000, 700])
        made_normal = self.folder / "new" / "normal.mp4"
        self.assertIn("SOUND ", engine("--render", self.folder / "hd.mp4", "--record", made_normal).stdout)
        self.assertAlmostEqual(loudness(made_normal), -18, delta=0.6)

    def test_sound_can_be_moved(self):
        for offset, start in ((200, 0.7), (-200, 0.3), (-700, 0)):
            with self.subTest(offset):
                new = self.folder / "new" / f"moved{offset}.mp4"
                engine("--render", self.folder / "hd.mp4", "--record", new, "--from", "0.5", "--to", "2", "--sound-offset-ms", offset)
                self.assertAlmostEqual(sides(new)[2], start, delta=0.05)
                self.assertAlmostEqual(facts(new)[2], 1.5, delta=0.05)

    def test_plays_pictures_and_sound(self):
        for name, size, rate in (("camcorder.avi", (720, 480), 60000 / 1001), ("hd.mp4", (1280, 720), 30), ("silent.mov", (720, 480), 30000 / 1001)):
            with self.subTest(name):
                pictures, sound = self.fifo(f"{name}.pictures"), self.fifo(f"{name}.sound")
                got = {}
                def read(what, path):
                    with open(path, "rb") as pipe:
                        got[what] = pipe.read()
                readers = [threading.Thread(target=read, args=(path.suffix, path), daemon=True) for path in ([pictures] if name == "silent.mov" else [pictures, sound])]
                for reader in readers:
                    reader.start()
                result = engine("--play", self.folder / name, "--from", "0.5", "--to", "2", "--pictures", pictures, "--live-sound", sound)
                for reader in readers:
                    reader.join(5)
                self.assertEqual(result.returncode, 0, result.stderr)
                about = event(result, "PICTURES")
                self.assertEqual((int(about["width"]), int(about["height"])), size)
                self.assertAlmostEqual(len(got[".pictures"]) / (size[0] * size[1] * 4), 1.5 * rate, delta=1)
                if ".sound" in got:
                    self.assertAlmostEqual(len(got[".sound"]) / 4 / 48000, 1.5, delta=0.03)
                    first = next(i for i in range(0, len(got[".sound"]), 4) if abs(int.from_bytes(got[".sound"][i:i + 2], "little", signed=True)) > 1000)
                    self.assertAlmostEqual(first / 4 / 48000, 0.5, delta=0.03)

    def test_pictures_can_pass_through_another_program(self):
        """The other program here doubles the size, by repeating every pixel."""
        out, back = self.fifo("out"), self.fifo("back")
        def enlarge():
            with open(out, "rb") as pictures, open(back, "wb") as enlarged:
                while row := pictures.read(640 * 4):
                    wide = b"".join(row[i:i + 4] * 2 for i in range(0, len(row), 4))
                    enlarged.write(wide + wide)
        helper = threading.Thread(target=enlarge, daemon=True)
        helper.start()
        new = self.folder / "new" / "detour.mp4"
        result = engine("--render", self.folder / "sd.mp4", "--record", new, "--to", "0.2", "--enlarge", "2", "--detour", f"{out}:{back}")
        helper.join(5)
        self.assertEqual(result.returncode, 0, result.stderr)
        video, _, seconds = facts(new)
        self.assertEqual((video["width"], video["height"], video["nb_frames"]), (1280, 960, "6"))
        self.assertSameColours(average_colours(self.folder / "sd.mp4"), average_colours(new))

    def test_giving_up_leaves_nothing_behind(self):
        long = self.folder / "long.mp4"
        ffmpeg("-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=60:d=30", *X264, long)
        before = set(self.folder.rglob("*"))
        out, back = self.folder / "waiting-out", self.folder / "waiting-back"
        os.mkfifo(out), os.mkfifo(back)
        for options in ([], ["--detour", f"{out}:{back}"]):  # the second waits for a program that never comes
            with self.subTest(options), subprocess.Popen([*ENGINE, "--render", long, "--record", self.folder / "given-up.mp4", *options], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as process:
                time.sleep(1)
                self.assertIsNone(process.poll())
                process.send_signal(signal.SIGINT)
                self.assertNotEqual(process.wait(5), 0)
        out.unlink(), back.unlink()
        self.assertEqual(set(self.folder.rglob("*")), before)

    def test_refuses_what_it_cannot_do(self):
        (self.folder / "notes.mp4").write_text("not a movie")
        ffmpeg("-f", "lavfi", "-i", "sine=d=1", self.folder / "song.mp3")
        for name in ("notes.mp4", "song.mp3", "missing.mp4"):
            with self.subTest(name):
                self.assertIn("ERROR code=unreadable", engine("--inspect", self.folder / name).stdout)
        for options in (["--crop", "0:0:720:482"], ["--from", "9"], ["--codec", "ffv1"]):
            with self.subTest(options):
                self.assertEqual(engine("--render", self.folder / "xvid.avi", "--record", self.folder / "new" / "refused.mp4", *options).returncode, 2)
        self.assertNotEqual(engine("--render", self.folder / "xvid.avi", "--record", self.folder / "xvid.avi").returncode, 0, "never replaces a file")

    def test_the_blank_end_of_a_tape_is_left_out(self):
        """Scene 4 plays for 4 seconds and then turns blue."""
        def record(name, *options):
            with subprocess.Popen([*ENGINE, "--simulate", "4", "--record", self.folder / "new" / name, "--control", *options], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as process:
                lines = []
                for line in process.stdout:
                    lines.append(line)
                    if line.startswith("METRICS") and float(line.split()[1].split("=")[1]) > 6 and not process.stdin.closed:
                        process.stdin.write("nonsense\nstop keep=5\n")
                        process.stdin.close()
            return "".join(lines), facts(self.folder / "new" / name)
        with ThreadPoolExecutor(2) as pool:
            runs = [pool.submit(record, "tape.mp4"), pool.submit(record, "tape.mkv", "--codec", "ffv1", "--deinterlace", "off")]
        for run in runs:
            output, (video, audio, seconds) = run.result()
            self.assertIn("END reason=stopped", output)
            self.assertIn("SAVED frames=150", output)
            self.assertAlmostEqual(seconds, 5, delta=0.06)

    def test_a_recording_is_finished_if_the_app_disappears(self):
        path = self.folder / "new" / "orphan.mp4"
        with subprocess.Popen([*ENGINE, "--simulate", "1", "--record", path, "--control"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as process:
            time.sleep(1.5)
            process.stdin.close()
            self.assertEqual(process.wait(20), 0)
        self.assertGreater(facts(path)[2], 0.8)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1], verbosity=1)
