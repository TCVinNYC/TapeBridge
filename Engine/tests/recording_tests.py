#!/usr/bin/env python3
"""Records the simulated tape with the real engine, then checks the finished files.

Usage: recording_tests.py ENGINE [command prefix, such as: arch -x86_64]
Needs ffmpeg and ffprobe on the PATH. They check the results independently of the copy inside the app.
"""
import array
import json
import math
import os
import pathlib
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
import unittest
from concurrent.futures import ThreadPoolExecutor

ENGINE = [*sys.argv[2:], sys.argv[1]] if len(sys.argv) > 1 else []
SECONDS = 2
MASTER = ["--deinterlace", "off"]
CHANGES = ["--crop", "0:60:720:360", "--clean-picture", "--sharpen", "60"]

# File name: (options, then what ffprobe should report)
#            codec, width, height, shape, frame rate, field order, sound
RECORDINGS = {
    "watch.mp4": ([], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "pal.mp4": (["--pal", "--resolution", "square-sd", "--deinterlace", "single", "--rate-control", "bitrate", "--video-kbps", "3000"],
                ("h264", 768, 576, "4:3", "25/1", "progressive", "aac")),
    "wide.mp4": (["--resolution", "720p", "--aspect", "16:9"], ("h264", 1280, 720, "16:9", "60000/1001", "progressive", "aac")),
    "youtube.mp4": (["--resolution", "1080p", "--deinterlace", "single"], ("h264", 1440, 1080, "4:3", "30000/1001", "progressive", "aac")),
    "cropped.mp4": (["--resolution", "square-sd", "--crop", "0:60:720:360"], ("h264", 640, 360, "16:9", "60000/1001", "progressive", "aac")),
    "edit.mov": (["--codec", "prores", *MASTER], ("prores", 720, 480, "4:3", "30000/1001", "bt", "pcm_s16le")),
    "archive.mkv": (["--codec", "ffv1", *MASTER, "--sound", "original"], ("ffv1", 720, 480, "4:3", "30000/1001", "bt", "pcm_s16le")),
    "manual.mp4": (["--sound", "manual", "--gain-db", "-9", "--clean-picture", "--clean-sound"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "even.mp4": (["--sound", "even"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    # The other kinds of file, and masters with changes in them.
    "archive.mp4": (["--container", "mp4", "--crf", "12", "--audio-kbps", "320", "--sound", "original"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "small.mkv": (["--container", "mkv", "--deinterlace", "single"], ("h264", 720, 480, "4:3", "30000/1001", "progressive", "aac")),
    "small.mov": (["--container", "mov"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "edit.mkv": (["--codec", "prores", "--container", "mkv", *MASTER], ("prores", 720, 480, "4:3", "30000/1001", "bt", "pcm_s16le")),
    "changed.mov": (["--codec", "prores", "--prores-profile", "3", *MASTER, *CHANGES], ("prores", 720, 360, "16:9", "30000/1001", "bt", "pcm_s16le")),
    "changed.mkv": (["--codec", "ffv1", *MASTER, *CHANGES], ("ffv1", 720, 360, "16:9", "30000/1001", "bt", "pcm_s16le")),
    "blank.mkv": (["--simulate", "2", "--codec", "ffv1", *MASTER], ("ffv1", 720, 480, "4:3", "30000/1001", "bt", "pcm_s16le")),
}
# Made afterwards: file name: (options, what it should be)
LATER = {
    "copy.mp4": (["--copy-from", "archive.mkv", "--clean-picture"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "trimmed.mp4": (["--copy-from", "archive.mkv", "--crop", "0:60:720:360"], ("h264", 720, 360, "16:9", "60000/1001", "progressive", "aac")),
    "changed.mp4": (["--copy-from", "changed.mkv"], ("h264", 720, 360, "16:9", "60000/1001", "progressive", "aac")),
    "improved.mp4": (["--render", "archive.mkv"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "louder.mp4": (["--fix-sound", "manual.mp4", "--sound", "manual", "--gain-db", "24"], ("h264", 720, 480, "4:3", "60000/1001", "progressive", "aac")),
    "fixed.mkv": (["--fix-sound", "archive.mkv"], ("ffv1", 720, 480, "4:3", "30000/1001", "bt", "pcm_s16le")),
    "fixed.mov": (["--fix-sound", "edit.mov", "--sound", "even"], ("prores", 720, 480, "4:3", "30000/1001", "bt", "pcm_s16le")),
}


def engine(*arguments):
    return subprocess.run([*ENGINE, *map(str, arguments)], capture_output=True, text=True, timeout=120)


def event(result, name):
    line = next(line for line in result.stdout.splitlines() if line.startswith(name + " "))
    return dict(field.split("=") for field in line.split()[1:])


def loudness(path):
    """In LUFS, by FFmpeg's own meter rather than the engine's."""
    report = subprocess.run(["ffmpeg", "-nostats", "-i", path, "-af", "ebur128=framelog=quiet", "-f", "null", "-"], capture_output=True, text=True).stderr
    return float(report.split("Integrated loudness:")[1].split("I:")[1].split()[0])


def sides(path):
    """How loud each side is on average, how alike they are from -1 to 1, and when the first sound starts, in seconds."""
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-f", "s16le", "-ar", "48000", "-ac", "2", "-"])
    samples = array.array("h", raw)
    left, right = samples[0::2], samples[1::2]
    power = [sum(x * x for x in side) for side in (left, right)]
    alike = sum(a * b for a, b in zip(left, right)) / max(1, math.sqrt(power[0] * power[1]))
    start = next((i for i, x in enumerate(left) if abs(x) > 1000), 0) / 48000
    return [math.sqrt(p / max(1, len(left))) for p in power], alike, start


def picture(path):
    """A fingerprint of the encoded picture."""
    return subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-map", "0:v:0", "-c", "copy", "-f", "md5", "-"])


def loudest(path):
    """The highest sample on each side."""
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-f", "s16le", "-ac", "2", "-"])
    samples = array.array("h", raw)
    return [max(map(abs, samples[side::2])) for side in (0, 1)]


def ball_positions(path, row=240):
    """Where the simulated tape's moving ball is in every picture, in pixels from the left, once all of it is in view."""
    line = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-vf", f"crop=720:2:0:{row},format=gray", "-f", "rawvideo", "-"])
    rows = [line[at:at + 720] for at in range(0, len(line), 1440)]
    return [sum(ball) / len(ball) for ball in ([x for x, light in enumerate(row) if light > 180] for row in rows[20:]) if ball]


class MediaTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        cls.folder = pathlib.Path(temporary.name)

        def record(item):
            name, (options, _) = item
            source = [] if "--simulate" in options else ["--simulate", "1"]
            return name, engine("--record", cls.folder / name, *source, "--seconds", SECONDS, *options)

        def make_later(item):
            name, ((job, source, *options), _) = item
            return name, engine(job, cls.folder / source, "--record", cls.folder / name, *options)

        with ThreadPoolExecutor(min(4, max(1, (os.cpu_count() or 1) // 2))) as pool:
            cls.results = dict(pool.map(record, RECORDINGS.items()))
            cls.later = dict(pool.map(make_later, LATER.items()))

    def test_files_are_what_was_asked_for(self):
        for name, expected in {name: want for name, (_, want) in {**RECORDINGS, **LATER}.items()}.items():
            with self.subTest(name):
                report = json.loads(subprocess.check_output(
                    ["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", self.folder / name]))
                video, audio = (next(s for s in report["streams"] if s["codec_type"] == kind) for kind in ("video", "audio"))
                keys = ("codec_name", "width", "height", "display_aspect_ratio", "r_frame_rate", "field_order")
                self.assertEqual((*(video[key] for key in keys), audio["codec_name"]), expected)
                self.assertEqual((audio["sample_rate"], audio["channels"]), ("48000", 2))
                self.assertAlmostEqual(float(report["format"]["duration"]), SECONDS, delta=0.25)

    def test_every_file_decodes_without_errors(self):
        for name in [*RECORDINGS, *LATER]:
            with self.subTest(name):
                result = subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", self.folder / name, "-f", "null", "-"], capture_output=True, text=True)
                self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_events_match_the_protocol(self):
        for name, result in self.results.items():
            with self.subTest(name):
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(event(result, "END"), {"reason": "time_limit"})
                # The simulated tape plays in real time, and a busy or virtual Mac can wake it up to a quarter of a second late.
                self.assertAlmostEqual(int(event(result, "SAVED")["frames"]), SECONDS * (25 if name == "pal.mp4" else 30), delta=7)

    def test_movement_is_even(self):
        # Every picture on tape is two halves, filmed one after the other. In the wrong order, movement jumps back and forth.
        for name in ("watch.mp4", "copy.mp4", "improved.mp4", "changed.mp4", "small.mov"):
            with self.subTest(name):
                places = ball_positions(self.folder / name, row=180 if name == "changed.mp4" else 240)
                self.assertGreater(len(places), 80)
                for before, after in zip(places, places[1:]):
                    self.assertAlmostEqual(after - before, 4, delta=1.5)

    def test_masters_can_include_changes(self):
        # Compared one half of the picture at a time, because a master holds two moments, line by line.
        def halves(path, crop):
            raw = subprocess.check_output(["ffmpeg", "-v", "error", "-ss", "1", "-i", path, "-frames:v", "1", "-vf", f"{crop}format=gray", "-f", "rawvideo", "-"])
            rows = [raw[at:at + 720] for at in range(0, len(raw), 720)]
            return rows[0::2], rows[1::2]

        def grain(rows):  # in the still background, right of the ball
            return statistics.pstdev(row[x] - row[x - 1] for row in rows[8:30] for x in range(400, 700))

        def ball(rows):
            return statistics.mean(x for row in rows[88:92] for x, light in enumerate(row) if light > 180)

        for name in ("changed.mov", "changed.mkv"):
            with self.subTest(name):
                top, bottom = halves(self.folder / name, "")
                was_top, was_bottom = halves(self.folder / "archive.mkv", "crop=720:360:0:60,")
                self.assertAlmostEqual(ball(top) - ball(bottom), 4, delta=1, msg="the two moments aren't mixed")
                self.assertAlmostEqual(ball(was_top) - ball(was_bottom), 4, delta=1)
        # Sharpening brings some grain back, so the filter is judged without it.
        path = self.folder.parent / f"{self.folder.name}-clean.mkv"
        self.addCleanup(path.unlink, missing_ok=True)
        engine("--simulate", "1", "--record", path, "--seconds", SECONDS, "--codec", "ffv1", *MASTER, "--clean-picture")
        clean, _ = halves(path, "crop=720:360:0:60,")
        noisy, _ = halves(self.folder / "archive.mkv", "crop=720:360:0:60,")
        self.assertLess(grain(clean), grain(noisy) * 0.75)

    def test_the_noise_preview_shows_both_versions(self):
        folder = self.folder.parent / f"{self.folder.name}-preview"
        folder.mkdir()
        self.addCleanup(shutil.rmtree, folder)
        picture, movie, half = folder / "picture", folder / "movie.mp4", 720 * 480 * 2
        command = [*ENGINE, "--simulate", "1", "--preview", picture, "--record", movie, "--control"]

        def wait_for(size):
            for _ in range(100):
                time.sleep(0.05)
                if picture.exists() and len(data := picture.read_bytes()) == size:
                    return data
            self.fail(f"no picture of {size} bytes")

        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as process:
            def say(line):
                process.stdin.write(line + "\n")
                process.stdin.flush()
            wait_for(half)
            say("noise-preview on")
            wait_for(half * 2)
            time.sleep(0.6)
            both = wait_for(half * 2)
            say("noise-preview off")
            wait_for(half)
            time.sleep(0.3)
            self.assertEqual(len(picture.read_bytes()), half, "it stays off")
            output, errors = process.communicate(timeout=60)
        self.assertEqual(process.returncode, 0, errors)

        def rows(data):
            return [data[at:at + 1440:2] for at in range(0, half, 1440)]  # brightness only
        before, after = rows(both[:half]), rows(both[half:])

        def grain(picture):
            return statistics.pstdev(picture[y][x] - picture[y][x - 1] for y in range(80, 140) for x in range(20, 700))

        def ball(picture):
            return [x for x, light in enumerate(picture[240]) if light > 180]
        self.assertLess(grain(after), grain(before) * 0.65)
        self.assertAlmostEqual(statistics.mean(ball(before)), statistics.mean(ball(after)), delta=1, msg="both show the same moment")
        self.assertEqual(ball(before)[-1] - ball(before)[0] + 1, len(ball(before)), "one moment, not two")
        # And the recording never noticed.
        places = ball_positions(movie)
        for one, next_one in zip(places, places[1:]):
            self.assertAlmostEqual(next_one - one, 4, delta=1.5)

    def test_lossless_keeps_every_picture_byte(self):
        raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", self.folder / "blank.mkv", "-frames:v", "1",
                                       "-pix_fmt", "yuyv422", "-f", "rawvideo", "-"])
        self.assertEqual(raw, bytes((41, 240, 41, 110)) * (720 * 480 // 2))

    def test_sound(self):
        with self.subTest("an original is untouched"):
            left, right = loudest(self.folder / "archive.mkv")
            self.assertAlmostEqual(left, 30000, delta=100)
            self.assertEqual(right, 0)
        for name in ("edit.mov", "watch.mp4", "copy.mp4", "fixed.mkv", "changed.mkv", "small.mkv"):
            with self.subTest(f"{name} is as loud as intended, on both sides"):
                self.assertAlmostEqual(loudness(self.folder / name), -18, delta=0.5)
                left, right = loudest(self.folder / name)
                self.assertAlmostEqual(left, right, delta=left * 0.03)
        with self.subTest("evened out, without distortion"):
            for side in loudest(self.folder / "even.mp4"):
                self.assertTrue(2000 < side < 32000, side)
        with self.subTest("a volume chosen by hand is what you get"):
            for side in loudest(self.folder / "manual.mp4"):
                self.assertAlmostEqual(side, 30000 * 10 ** (-9 / 20), delta=700)
        with self.subTest("turned up too far, it is held back instead of distorting"):
            for side in loudest(self.folder / "louder.mp4"):
                self.assertTrue(22000 < side < 30000, side)
        with self.subTest("silence isn't turned up"):
            self.assertEqual(loudest(self.folder / "blank.mkv"), [0, 0])

    def test_channels(self):
        # Left: a 440 Hz tone. Right, in turn: a different tone; the same, half as loud; the same, upside down.
        # Each starts after half a second of silence.
        folder = self.folder.parent / f"{self.folder.name}-channels"
        folder.mkdir()
        self.addCleanup(shutil.rmtree, folder)
        tone = "between(t,0.5,3)*0.2*sin(2*PI*440*t)"
        for name, right in (("stereo", "between(t,0.5,3)*0.1*sin(2*PI*700*t)"), ("uneven", f"0.5*{tone}"), ("upside-down", f"-1*{tone}")):
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=720x480:r=30000/1001:d=3", "-f", "lavfi", "-i", f"aevalsrc='{tone}|{right}':s=48000:d=3",
                            "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "pcm_s16le", folder / f"{name}.mov"], check=True)

        def change(source, *options):
            path = folder / f"{source}-{'-'.join(options)}.mov"
            result = engine("--fix-sound", folder / f"{source}.mov", "--record", path, *options)
            self.assertEqual(result.returncode, 0, result.stderr)
            (left, right), alike, start = sides(path)
            return 20 * math.log10(left / right), alike, start, loudness(path)

        cases = [  # tape, options, dB the left is louder, how alike the sides are
            ("stereo", [], 6, 0), ("stereo", ["--channels", "swapped"], -6, 0), ("stereo", ["--channels", "stereo", "--balance-db", "6"], 0, 0),
            ("stereo", ["--channels", "mono"], 0, 1), ("stereo", ["--channels", "left"], 0, 1), ("stereo", ["--channels", "right"], 0, 1),
            ("uneven", [], 0, 1), ("uneven", ["--channels", "stereo"], 6, 1), ("upside-down", [], 0, 1), ("upside-down", ["--channels", "mono"], 0, 1),
            ("upside-down", ["--channels", "stereo"], 0, -1)]
        for source, options, difference, alike in cases:
            with self.subTest(f"{source} {options}"):
                found = change(source, *options)
                self.assertAlmostEqual(found[0], difference, delta=0.3)
                self.assertAlmostEqual(found[1], alike, delta=0.02)
                self.assertAlmostEqual(found[3], -18, delta=0.5, msg="whatever the channels, it is as loud as intended")
        for offset, expected in (("0", 0.5), ("200", 0.7), ("-200", 0.3)):
            with self.subTest(f"moved by {offset} ms"):
                self.assertAlmostEqual(change("stereo", "--sound-offset-ms", offset)[2], expected, delta=0.01)
                self.assertEqual(picture(folder / "stereo.mov"), picture(folder / f"stereo---sound-offset-ms-{offset}.mov"))

    def test_the_engine_measures_loudness_like_ffmpeg(self):
        for name in ("archive.mkv", "watch.mp4", "manual.mp4"):
            with self.subTest(name):
                self.assertAlmostEqual(float(event(engine("--measure", self.folder / name), "SOUND")["lufs"]), loudness(self.folder / name), delta=0.3)

    def test_changing_the_sound_leaves_the_picture_alone(self):
        for before, after in (("manual.mp4", "louder.mp4"), ("archive.mkv", "fixed.mkv"), ("edit.mov", "fixed.mov")):
            with self.subTest(after):
                self.assertEqual(picture(self.folder / before), picture(self.folder / after))

    def test_nothing_is_left_behind_or_replaced(self):
        self.assertEqual({path.name for path in self.folder.iterdir()}, {*RECORDINGS, *LATER})
        for arguments in (["--simulate", "1", "--seconds", "1"], ["--copy-from", self.folder / "archive.mkv"], ["--fix-sound", self.folder / "watch.mp4"]):
            before = (self.folder / "copy.mp4").read_bytes()
            result = engine("--record", self.folder / "copy.mp4", *arguments)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("ERROR code=", result.stdout)
            self.assertEqual((self.folder / "copy.mp4").read_bytes(), before)

    def test_impossible_requests_are_refused(self):
        for options in (["--video-kbps", "1"], ["--codec", "prores", "--resolution", "720p", *MASTER], ["--codec", "h264-hw"],
                        ["--crop", "0:60:720:480"], ["--codec", "ffv1", *MASTER, "--container", "mov"], ["--codec", "prores", *MASTER, "--container", "mp4"], ["--nonsense"]):
            with self.subTest(options):
                result = engine("--simulate", "1", "--record", self.folder / "refused.mp4", *options)
                self.assertEqual(result.returncode, 2)
                self.assertTrue(result.stderr)

    def test_stopping_early_still_saves_the_movie(self):
        path = self.folder.parent / f"{self.folder.name}-stopped.mp4"
        self.addCleanup(path.unlink, missing_ok=True)
        command = [*ENGINE, "--simulate", "1", "--record", path]
        with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as process:
            for line in process.stdout:
                if line.startswith("METRICS") and float(line.split()[1].split("=")[1]) > 1:
                    process.terminate()
                    break
            output = process.stdout.read()
        self.assertIn("END reason=stopped", output)
        self.assertIn("SAVED", output)
        self.assertTrue(path.exists())


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1], verbosity=1)
