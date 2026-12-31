#!/usr/bin/env python3
"""Checks that every folder of code uses only the folders it is meant to. Run by scripts/test.sh.

The table below is the design: each folder, and the others it may use. Nothing may use a folder above itself,
so there are never circles. To let one use another, add it here, which makes the decision visible in review.
What no longer uses another has to be taken out, so the table is also a map of what depends on what.

In Swift, using a folder means naming one of its types or functions. In C, it means including one of its headers.
"""
import pathlib
import re
import sys

DESIGN = {
    # The app. Record and Improve are its two features, and don't know about each other; App joins them.
    "Sources/TapeBridge": {
        "Shared": [],
        "Engine": [],
        "Playback": ["Shared", "Engine"],
        "Models": ["Engine"],
        "Record": ["Shared", "Engine", "Playback"],
        "Improve": ["Shared", "Engine", "Playback", "Models"],
        "App": ["Shared", "Record", "Improve"],
    },
    # Decisions that need no screen or hardware.
    "Sources/TapeBridgeKit": {
        "Picture": [],
        "Sound": [],
        "Models": [],
        "Updates": [],
        "Recording": ["Picture", "Sound"],
        "Clips": ["Picture", "Sound"],
        "Engine": ["Picture", "Sound", "Recording", "Clips"],
        "Input": ["Picture", "Sound", "Engine"],
    },
    # The capture engine. Files directly in src are the program itself and may use anything.
    "Engine/src": {
        "source": [],
        "sound": [],
        "ffmpeg": [],
        "format": ["source"],
        "movie": ["source", "sound", "ffmpeg", "format"],
        "preview": ["source", "ffmpeg", "format"],
    },
}

DECLARATION = re.compile(r"^(?:(?:public|final|indirect|@\w+) )*(?:struct|class|enum|protocol|actor|typealias|func) (\w+)", re.M)


def without_words(swift):
    """The code without its comments and the text it shows, but with what is worked out inside that text."""
    def code_in(match):
        return " ".join(re.findall(r"\\\(([^\"]*)", match.group())) if match.group().startswith('"') else ""
    return re.sub(r'""".*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', code_in, swift, flags=re.S)


def swift_uses(root, modules):
    """Which other modules each file uses, and the name that shows it."""
    code = {file: without_words(file.read_text()) for module in modules for file in (root / module).rglob("*.swift")}
    owners = {}
    for file, text in code.items():
        for name in DECLARATION.findall(text):
            owners.setdefault(name, set()).add(file.relative_to(root).parts[0])
    for name, homes in owners.items():
        if len(homes) > 1:
            yield root, None, None, f"{name} is declared in {' and '.join(sorted(homes))}. Give each its own name."
    for file, text in code.items():
        for name in sorted(set(re.findall(r"\b\w+\b", text)) & owners.keys()):
            yield file, file.relative_to(root).parts[0], min(owners[name]), name


def c_uses(root, modules):
    for file in sorted(root.rglob("*.[ch]")):
        inside = file.relative_to(root).parts
        if len(inside) == 1:
            continue
        for header in re.findall(r'^#include "([^"]+)"', file.read_text(), re.M):
            yield file, inside[0], header.split("/")[0] if "/" in header else "src itself", header


def problems(root, modules):
    folders = {path.name for path in root.iterdir() if path.is_dir()} - {"Resources"}
    if folders != set(modules):
        yield f"{root}: the design and the folders differ: {', '.join(sorted(folders ^ set(modules)))}"
    unused = {(module, used) for module, uses in modules.items() for used in uses}
    for file, module, used, name in (c_uses if root.name == "src" else swift_uses)(root, modules):
        if module is None:
            yield f"{file}: {name}"
        elif used != module and used not in modules.get(module, []):
            yield f"{file}: {module} may not use {used} ({name})"
        unused.discard((module, used))
    for module, used in sorted(unused):
        yield f"{root}: {module} doesn't use {used} any more. Take it out of the design."


def main():
    base = pathlib.Path(__file__).resolve().parent.parent
    for part, modules in DESIGN.items():
        order = list(modules)
        for module, uses in modules.items():
            assert all(order.index(used) < order.index(module) for used in uses), f"{module} is listed before something it uses"
    found = [problem for part, modules in DESIGN.items() for problem in problems(base / part, modules)]
    for problem in found:
        print(problem.replace(f"{base}/", ""))
    if not found:
        print(f"PASS structure: {sum(len(modules) for modules in DESIGN.values())} folders use only what they may")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
