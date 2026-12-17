# tides

Procedural animated scenes for the desktop: login splash, animated wallpaper,
or just something to look at. Each scene is a GLSL fragment shader drawn by
[Quickshell](https://quickshell.org) on a Wayland layer, so it runs on the GPU
and needs no images.

## Usage

```bash
tides preview [scene]      # live preview window
tides splash [scene]       # login splash, fades out on `tides done`
tides background [scene]   # animated wallpaper
tides reload background [scene]  # restart the wallpaper (keeps its scene)
tides screensaver [scene]  # full screen above windows; any input closes it
tides done                 # fade out a running splash
tides greeter-preview      # the login screen in a window (pretend logins)
tides lock [scene] [saver] # lock the session with the login screen
tides lock-preview [scene] [saver]  # the lock screen in a window
sudo tides greeter-install # install the login screen for greetd
tides new <name>           # new scene from template/
tides plasma [scene]       # package as a Plasma wallpaper (login screen)
tides build [scene]        # compile shaders (all if no scene given)
tides list                 # list scenes
```

The default scene is `planet-ring`.

### Preview window

- Saving a scene's `scene.frag` recompiles it and swaps it in without closing
  the window. Compile errors show in red at the top until the next good save.
- Edits to the QML files reload in place too.
- **Click** or **R**: new random values and replay the intro.
- **[** and **]**: previous / next scene.
- **Hover** a planet-ring satellite for a box about a real spacecraft that
  went to Saturn. This works on the wallpaper too, over empty desktop.

### Windows and macOS

Quickshell only runs on Linux, but the scenes are plain Qt Quick, so
`play.py` plays them in the same preview window anywhere Qt runs. It uses
[PySide6](https://pypi.org/project/PySide6/), which brings Qt, Qt Quick 3D
and the `qsb` shader compiler; Qt draws with Direct3D on Windows and Metal
on macOS.

```bash
pip install PySide6
python play.py [scene]     # default planet-ring
python play.py --list
```

The keys are the preview's (click or **R**, **[** and **]**), plus **F**,
**F11** or a double click for full screen and **Esc** to leave it or quit.
Saving a scene's shader recompiles it and swaps it in, with compile errors
shown in red; edits to QML files need a restart. `Player.qml` is the window.
The other modes (splash, wallpaper, screensaver, login and lock screens)
need Quickshell and stay Linux-only.

### Web

`web/` plays planet-ring, ravine and cables in a browser with WebGL 2,
from the same shader files Qt uses. A 2D scene's `scene.frag` is loaded as
it is and its Qt header rewritten into GLSL ES 3.00 at load time, keeping
the line numbers. A scene's `web.js`, if it has one, is its `Scene.qml` for
the web: its own uniforms, `roll()` and anything it draws on top
(planet-ring's satellite boxes). Keep the two in step.

cables' `web.js` draws the whole scene itself. Its network, camera and roll
code is `Scene.qml`'s, as it is there; its meshes are the same
ProceduralMesh builders; and its shaders (`wall.*`, `pipes.*`, `space.*`
and `effect.frag`) are loaded unchanged, with a prelude standing in for Qt
Quick 3D's built-in names (`VERTEX`, `INSTANCE_DATA`, `CAMERA_POSITION`,
`FRAGCOLOR`, ...).

After changing cables' `Scene.qml`, run:

```bash
python3 web/sync-cables.py          # --check: only say if web.js is behind
```

It copies the View3D's code (tweaks, biomes, space, network, camera, roll,
sway) into `web.js` again, between its two marker lines, and says which
material properties or meshes `web.js` doesn't know yet. Those it can't do
itself: a new material property goes into `MATERIALS` in `web.js`, and a
new mesh or Model into its builders and `render()`. As in Qt, the view is
drawn with 4x MSAA into a layer with the cockpit on top, and the glow and
grain read its mipmaps.

Serve the repository root (the page reads `../scenes/`) and open `web/`:

```bash
python3 -m http.server 8000     # then http://localhost:8000/web/
```

The keys are the preview's (click or **R**, **[** and **]**), plus **F** or a
double click for full screen; on a touch screen, tap for a new roll and
swipe sideways to switch. The scene is in the address (`web/#ravine`), and
`?seed=123&t=40` holds a still frame, for comparing with Qt. Served from
localhost, a saved shader is reloaded within a second, with compile errors
in red. The scenes are listed in `web/scenes.json`, with `"script": true`
for one that has a `web.js`. ribbons isn't on the web yet.

cables is as heavy in a browser as in Qt: it wants a real GPU, and on a
weak one the page can stop responding. On a phone it draws a lighter view
(no fine lining or riders by the ship, the canvas at no more than 1.5x);
`?quality=low` or `?quality=full` picks either anywhere. To see where the time goes, add
`?profile` (each part of the view timed, logged to the console every ten
frames; `?profile=vertex` draws into a few pixels, leaving roughly the
vertex shaders' share) and `?skip=wallFittingsRow,liningSmall` to leave meshes out
(by their names in `web.js`'s `render()`) and see what they add. Its `hash11` (in `pipes.frag`) is a
sine hash, so some colours (which of the six light cables is bluer or
greener) differ from GPU to GPU, in Qt as well as on the web.

### Login screen (greetd)

`Greeter.qml` is a full login screen for [greetd](https://sr.ht/~kennylevinsen/greetd/):
a scene behind a Share Tech Mono clock and a gradient-outlined password field,
colours from the theme's `theme.json`, no avatar, one user and one session
(Hyprland). It runs inside [cage](https://github.com/cage-kiosk/cage), a
compositor that shows one app full screen. Needs `greetd`, `cage` and
`ttf-sharetech-mono-nerd`.

`tides greeter-preview` shows it in a window: any password "logs in" (fades to
black and back) except `wrong`, which shows the error state.

After 150 seconds without input (as hypridle on the desktop) the login screen
clears the password field and plays the screensaver, the `ravine` scene, until
a key or the mouse wakes it. `TIDES_SAVER_AFTER` (seconds, `0` turns it off) and
`TIDES_SAVER_SCENE` change that; try `TIDES_SAVER_AFTER=5 tides greeter-preview`.
The screensaver (here and on the desktop) plays until something wakes it; with
`TIDES_SAVER_DARK` set to some seconds it fades to plain black after that long
and stops drawing.
The mouse cursor is hidden while the screensaver plays.

`sudo tides greeter-install` copies the runner, scenes and current theme to
`/usr/local/share/tides` (greetd's `greeter` user can't read home folders),
writes `greeter.sh` and `session.sh` there, and points
`/etc/greetd/config.toml` at it (the original is kept as `config.toml.orig`).
Re-run it after changing the greeter or its scene. Then make greetd the login
manager:

```bash
sudo systemctl disable plasmalogin   # or whichever is active
sudo systemctl enable greetd
```

`--vt 2` installs it on VT 2 instead, to try it next to the current login
manager (`sudo systemctl start greetd`, then Ctrl+Alt+F2).

Notes:

- greetd joins the session command's arguments with spaces and runs them
  through `sh`, so the session is one plain path: `session.sh`, which clears
  the console and starts Hyprland with its startup output discarded.
- The greeter's own output goes to `/tmp/tides-greeter/greeter.log`, not the
  console, which would otherwise flash between login and Hyprland.
- Don't restart greetd while logged in through it: that ends the session.

### Lock screen

`tides lock` puts the login screen (`Greeter.qml`) on a Wayland session lock
and checks the password with PAM (`/etc/pam.d/hyprlock`). Point your idle
daemon and lock key at it instead of hyprlock.

It has a screensaver state that plays `saver` full screen with no clock or
field; any key, click or mouse movement fades back to the normal screen.

- If `tides screensaver` is up when the session locks, the lock screen starts
  in that state and carries on with the screensaver's scene, random values
  and time (read over IPC), then closes it.
- `tides screensaver` while locked switches the lock screen to that state,
  since a screensaver couldn't be seen under the lock.
- A second `tides lock` does nothing.
- If the lock isn't confirmed within 5 s, or Quickshell exits with an error
  while locked, it falls back to `hyprlock`. For hyprlock to take over from a
  crashed lock, set Hyprland's `misc:allow_session_lock_restore`.

`tides lock-preview planet-ring ravine` shows it in a window, with pretend
unlocks as in the greeter preview.

### Login screen (Plasma Login Manager)

Before greetd, the Plasma Login Manager greeter showed the scene as a Plasma
wallpaper plugin. It can't run Quickshell, but it shows Plasma wallpaper plugins, so
`tides plasma <scene>` wraps a scene as one in `dist/plasma/tides.<scene>/`
(`plasma/main.qml` is the wrapper). Install it system-wide, since the greeter
runs as its own user, then pick it under System Settings → Login Screen
(`kcmshell6 kcm_plasmalogin`):

```bash
tides plasma planet-ring
sudo rm -rf /usr/share/plasma/wallpapers/tides.planet-ring
sudo cp -r dist/plasma/tides.planet-ring /usr/share/plasma/wallpapers/
```

Re-run these after changing the scene; the greeter only sees the installed copy.

## Layout

```
tides            the command (symlink it into your PATH)
play.py          plays the scenes without Quickshell (Windows, macOS)
Player.qml       play.py's window
web/             the scenes in a browser (WebGL 2); sync-cables.py
                 brings cables' web.js in step with its Scene.qml
shell.qml        runner: windows, modes, hot reload, keys
SceneView.qml    loads a scene and drives its time, intro and shader reloads
SceneClock.qml   the clock both of these run scenes on
Saver.qml        the screensaver: fade to black, scene, wake on input
Greeter.qml      the greetd login screen
scenes/<name>/
  scene.frag     the shader
  Scene.qml      a ShaderEffect: the shared uniforms, the scene's own
                 uniforms, and roll() for its random values
  web.js         the same for the web page, if the scene needs more than a seed
template/        copied by `tides new`
plasma/main.qml  Plasma wallpaper wrapper used by `tides plasma`
```

## Writing a scene

Every scene declares the shared uniforms, in both `scene.frag` and
`Scene.qml` (the template has them):

| Uniform      | Meaning                                    |
|--------------|--------------------------------------------|
| `time`       | seconds since the scene started            |
| `intro`      | 0 → 1 over 2.2 s, for reveal animations; replayed on each new roll in the preview |
| `seed`       | 0–1000, set by the scene's `roll()`        |
| `resolution` | size in pixels                             |

A scene can also react to hovering: give `Scene.qml` a `pointer` property
(a `point`, x < 0 when the pointer is away). The preview and the wallpaper
set it; the other modes don't, since there any movement wakes or is the
login screen's.

To add a scene-specific uniform, declare it in the shader's uniform block and
as a property with the same name in `Scene.qml`. Random values go in that
file's `roll()`, which runs on every launch and on every R in the preview.

Scenes are self-contained: `Scene.qml` imports only `QtQuick`. (Quickshell
doesn't resolve imports of other folders in this repo from a file loaded by
path, which is why there's no shared base component.)

Shaders are compiled with `qsb` (from `qt6-shadertools`) into
`scene.frag.qsb`, which is not committed: `tides` builds it when missing or
out of date. A scene may also have `effect.frag`, a 2D shader it lays
over its whole picture (a `ShaderEffect` as a layer effect), built the same
way to `effect.frag.qsb`.

GLSL notes: the compiled shader includes GLSL ES 1.0 for some drivers, which
doesn't allow constant arrays. Write values out or use functions instead.

## Scenes

| Scene         | Description                                                    |
|---------------|----------------------------------------------------------------|
| `planet-ring` | Large outline planet with a randomly tilted ring over a liquid horizon, small satellites orbiting it (hover one for a real Saturn spacecraft), and reflected stars. |
| `ravine`      | Slow flight down a snaking ravine standing in the same liquid: layered cliff sections whose shapes drift from cliffs to slopes, peaks and ledges. |
