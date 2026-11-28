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
tides screensaver [scene]  # full screen above windows; any input closes it
tides done                 # fade out a running splash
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

### Login screen (Plasma Login Manager)

The greeter can't run Quickshell, but it shows Plasma wallpaper plugins, so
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
shell.qml        runner: windows, modes, hot reload, keys; drives each
                 scene's time, intro and shader reloads
scenes/<name>/
  scene.frag     the shader
  Scene.qml      a ShaderEffect: the shared uniforms, the scene's own
                 uniforms, and roll() for its random values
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

To add a scene-specific uniform, declare it in the shader's uniform block and
as a property with the same name in `Scene.qml`. Random values go in that
file's `roll()`, which runs on every launch and on every R in the preview.

Scenes are self-contained: `Scene.qml` imports only `QtQuick`. (Quickshell
doesn't resolve imports of other folders in this repo from a file loaded by
path, which is why there's no shared base component.)

Shaders are compiled with `qsb` (from `qt6-shadertools`) into
`scene.frag.qsb`, which is not committed: `tides` builds it when missing or
out of date.

GLSL notes: the compiled shader includes GLSL ES 1.0 for some drivers, which
doesn't allow constant arrays. Write values out or use functions instead.

## Scenes

| Scene         | Description                                                    |
|---------------|----------------------------------------------------------------|
| `planet-ring` | Outline planet with a randomly tilted ring over a liquid horizon, with reflected stars. |
| `ravine`      | Slow flight down a snaking ravine standing in the same liquid: layered cliff sections whose shapes drift from cliffs to slopes, peaks and ledges. |
