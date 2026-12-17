#!/usr/bin/env python3
"""tides player: play the scenes in a window on Windows, macOS or Linux.

    pip install PySide6
    python play.py [scene]       # default: planet-ring
    python play.py --list

The same window as `tides preview`, without Quickshell: Qt (from PySide6)
draws the scenes, and its qsb compiles the shaders. Saving a scene's
shader recompiles it and swaps it in; compile errors show in red.
"""

import sys
from pathlib import Path
import subprocess

from PySide6.QtCore import QObject, Property, Signal, Slot, QFileSystemWatcher, QTimer, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine
import PySide6

ROOT = Path(__file__).resolve().parent
SCENES = ROOT / "scenes"
DEFAULT_SCENE = "planet-ring"
# The scene's own 2D shaders, compiled to .qsb beside them. Qt Quick 3D
# scenes' shaders (listed in their shaderFiles) are compiled by Quick3D.
COMPILED = ("scene.frag", "effect.frag")
SHADER_SUFFIXES = (".frag", ".vert")


def qsb_path():
    """The qsb that ships in the PySide6 wheel (where pyside6-qsb finds it)."""
    exe = Path(PySide6.__file__).resolve().parent / ("qsb.exe" if sys.platform == "win32" else "qsb")
    return str(exe) if exe.exists() else "qsb"


def scene_names():
    return sorted(p.name for p in SCENES.iterdir() if (p / "Scene.qml").is_file())


def build(scene, only_stale=False):
    """Compile a scene's 2D shaders. Returns compiler errors, or ""."""
    errors = []
    for name in COMPILED:
        src = SCENES / scene / name
        out = src.with_name(name + ".qsb")
        if not src.exists():
            continue
        if only_stale and out.exists() and out.stat().st_mtime >= src.stat().st_mtime:
            continue
        # Several targets, as in `tides build`: Qt picks the one for the
        # platform's graphics API (OpenGL, Direct3D 11 or Metal).
        res = subprocess.run(
            [qsb_path(), "--glsl", "100 es,120,150", "--hlsl", "50", "--msl", "12",
             "-o", str(out), str(src)],
            capture_output=True, text=True)
        if res.returncode != 0:
            errors.append((res.stderr or res.stdout).strip() or f"qsb failed on {name}")
    return "\n".join(errors)


class Tides(QObject):
    sceneChanged = Signal()
    errorChanged = Signal()
    reloaded = Signal()

    def __init__(self, scene):
        super().__init__()
        self._scene = scene
        self._error = ""
        self._watcher = QFileSystemWatcher(self)
        self._watcher.fileChanged.connect(self._changed)
        self._watcher.directoryChanged.connect(self._changed)
        # Editors save in bursts (or by replacing the file): wait a moment.
        self._debounce = QTimer(self, singleShot=True, interval=150)
        self._debounce.timeout.connect(self._rebuild)
        self._pending = set()
        self._stamps = {}
        self._start()

    def _start(self):
        self._set_error(build(self._scene, only_stale=True))
        old = self._watcher.files() + self._watcher.directories()
        if old:
            self._watcher.removePaths(old)
        folder = SCENES / self._scene
        self._watcher.addPath(str(folder))
        self._watch_files()

    def _shader_files(self):
        folder = SCENES / self._scene
        return [p for p in folder.iterdir() if p.suffix in SHADER_SUFFIXES]

    def _watch_files(self):
        # Editors that save by replacing the file drop it from the watcher;
        # the folder watch notices and this adds it back.
        files = self._shader_files()
        watched = set(self._watcher.files())
        new = [str(p) for p in files if str(p) not in watched]
        if new:
            self._watcher.addPaths(new)
        for p in files:
            self._stamps.setdefault(str(p), p.stat().st_mtime)

    def _changed(self, path):
        self._watch_files()
        for p in self._shader_files():
            stamp = p.stat().st_mtime
            if self._stamps.get(str(p)) != stamp:
                self._stamps[str(p)] = stamp
                self._pending.add(p.name)
        if self._pending:
            self._debounce.start()

    def _rebuild(self):
        changed, self._pending = self._pending, set()
        if changed & set(COMPILED):
            err = build(self._scene)
            self._set_error(err)
            if err:
                return
        else:
            self._set_error("")
        self.reloaded.emit()

    def _set_error(self, text):
        if text != self._error:
            self._error = text
            self.errorChanged.emit()

    def _get_scene(self):
        return self._scene

    def _put_scene(self, scene):
        if scene == self._scene or scene not in scene_names():
            return
        self._scene = scene
        self._stamps = {}
        self._start()
        self.sceneChanged.emit()

    scene = Property(str, _get_scene, _put_scene, notify=sceneChanged)
    error = Property(str, lambda self: self._error, notify=errorChanged)
    scenes = Property(list, lambda self: scene_names(), constant=True)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    if "--list" in sys.argv or "-l" in sys.argv:
        print("\n".join(scene_names()))
        return 0
    if "--help" in sys.argv or "-h" in sys.argv:
        print(__doc__.strip())
        return 0
    scene = args[0] if args else DEFAULT_SCENE
    if scene not in scene_names():
        print(f"no scene '{scene}' (scenes: {', '.join(scene_names())})", file=sys.stderr)
        return 1

    app = QGuiApplication(sys.argv)
    app.setApplicationName("tides")
    tides = Tides(scene)
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("tides", tides)
    engine.load(QUrl.fromLocalFile(str(ROOT / "Player.qml")))
    if not engine.rootObjects():
        return 1
    code = app.exec()
    # The engine goes first, so the window's bindings never see tides gone.
    del engine
    return code


if __name__ == "__main__":
    sys.exit(main())
