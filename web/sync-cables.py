#!/usr/bin/env python3
"""Bring cables' web port (scenes/cables/web.js) in step with Scene.qml.

    python3 web/sync-cables.py            rewrite web.js's copy of the code
    python3 web/sync-cables.py --check    only say whether it's out of date

web.js carries the View3D's own code (its tweaks, biomes, space, the
network, the camera's path, its roll and the cockpit's sway: from
`property real speed` up to `onTimeChanged`) between two marker lines. This
copies it across again, as plain JS: properties become variables (colours
arrays), Qt's vector types plain arrays, and the camera's position and
rotation camPos and camBasis. A few bindings web.js does by hand
(planetBall, flow, basisQuat) are left out.

It also compares the CustomMaterials' properties in Scene.qml with
MATERIALS in web.js, and lists the ProceduralMesh ids, so a new property or
mesh doesn't go unnoticed: those, and new Models, still need wiring into
web.js by hand (MATERIALS, the mesh builders, render()).

Needs only Python 3.
"""

import re
import sys
from pathlib import Path

CABLES = Path(__file__).resolve().parent.parent / "scenes" / "cables"
QML = CABLES / "Scene.qml"
WEB = CABLES / "web.js"

BEGIN = "    // ---- From Scene.qml, by web/sync-cables.py: edit it there, not here."
END = "    // ---- End of Scene.qml's code."

# Bindings and functions web.js has its own way of doing.
SKIP = re.compile(r"\s*(readonly property (vector4d planetBall|real (flow|trafficFlow))\b|function basisQuat\b)")
# Properties the web runner owns, or that have no meaning there.
NOT_MATERIAL = {"shadingMode", "cullMode", "vertexShader", "fragmentShader", "at"}
# The meshes web.js knows (its builders), by Scene.qml's ids.
KNOWN_MESHES = {"grid", "liningBase", "liningSmall", "fineBase", "fineSmall", "ridersBlock", "collarBlock",
                "cityBlock", "wallFittingsRow", "roofFittingsRow", "stationBlock", "planetMesh",
                "trafficBlock"}


def colour(c):
    if c == "black":
        return "[0, 0, 0]"
    if c == "white":
        return "[1, 1, 1]"
    c = c.lstrip("#")
    if len(c) != 6:
        raise SystemExit(f"sync-cables: can't read colour {c!r}; give it as #rrggbb")
    return "[" + ", ".join(f"0x{c[k:k + 2]} / 255" for k in (0, 2, 4)) + "]"


def skip_block(lines, i):
    """The index past the {...} block starting on line i (or past line i)."""
    depth = lines[i].count("{") - lines[i].count("}")
    while depth > 0:
        i += 1
        depth += lines[i].count("{") - lines[i].count("}")
    return i + 1


def convert(qml):
    src = qml.split("\n")
    try:
        start = next(i for i, l in enumerate(src) if re.match(r"\s*property real speed:", l))
        end = next(i for i, l in enumerate(src) if "onTimeChanged: advance()" in l)
    except StopIteration:
        raise SystemExit("sync-cables: can't find `property real speed` .. `onTimeChanged` in Scene.qml")
    lines = src[start:end]
    out = []
    i = 0
    while i < len(lines):
        l = lines[i]
        if SKIP.match(l):
            # Its comment goes with it.
            while out and out[-1].strip().startswith("//"):
                out.pop()
            if out and not out[-1].strip():
                out.pop()
            i = skip_block(lines, i)
            continue
        l = l[4:] if l.startswith("    ") else l        # the View3D's indent, less create()'s
        l = l.replace("Qt.vector2d", "qv2").replace("Qt.vector3d", "qv3").replace("Qt.vector4d", "qv4")
        l = l.replace("Qt.matrix4x4", "qm4")
        l = l.replace("root.", "")
        l = l.replace("cam.position = local(pos);", "camPos = local(pos);")
        l = l.replace("cam.rotation = basisQuat(right, up, mul(F, -1));", "camBasis = { right, up, forward: F };")
        m = re.match(r"(\s*)(readonly )?property (\w+) (\w+):\s*(.*)$", l)
        if m:
            ind, ro, typ, name, rest = m.groups()
            if typ == "color":
                v = re.match(r'"([^"]*)"(.*)', rest)
                rest = colour(v.group(1)) + v.group(2)
            kw = "const" if ro else "let"
            cm = re.match(r"(.*?)(\s*//.*)?$", rest)
            body, comment = cm.group(1), cm.group(2) or ""
            # A value carried on over the next lines ends itself.
            semi = "" if body.endswith(("[", "{", "(")) else ";"
            l = f"{ind}{kw} {name} = {body}{semi}{comment}"
        elif re.match(r"\s*(property|readonly property|on[A-Z]\w*:|Component\.)", l):
            raise SystemExit(f"sync-cables: can't convert Scene.qml line {start + i + 1}: {l.strip()}")
        out.append(l)
        i += 1
    while out and not out[-1].strip():
        out.pop()
    for n, l in enumerate(out):
        if re.search(r"\bQt\.|\bscene\.|\bcam\.", l):
            print(f"sync-cables: warning: a QML name left in: {l.strip()}", file=sys.stderr)
    return "\n".join(out)


def check_materials(qml, web):
    """Material properties in Scene.qml that web.js's MATERIALS lacks, and back."""
    used = set()
    for block in re.finditer(r"CustomMaterial \{(.*?)\n\s*\}\n", qml, re.S):
        used |= set(re.findall(r"^\s*(?:readonly )?property \w+ (\w+):", block.group(1), re.M))
    used -= NOT_MATERIAL
    m = re.search(r"^const FOG = \{.*?^const UNIFORMS", web, re.S | re.M)
    known = set(re.findall(r'"(\w+)"', m.group(0))) if m else set()
    known |= {f"mouth{i}" for i in range(12)}           # made in a loop there
    problems = []
    if used - known:
        problems.append("material properties not in web.js's MATERIALS: " + ", ".join(sorted(used - known)))
    if known - used:
        problems.append("in MATERIALS but no longer in Scene.qml: " + ", ".join(sorted(known - used)))
    meshes = set(re.findall(r"^\s*(?:ProceduralMesh|\w+Mesh) \{\s*id: (\w+)", qml, re.M))
    meshes |= set(re.findall(r"ProceduralMesh \{\s*\n\s*id: (\w+)", qml))
    meshes |= set(re.findall(r"^\s*\w+Mesh \{ id: (\w+)", qml, re.M))
    if meshes - KNOWN_MESHES:
        problems.append("meshes web.js doesn't build: " + ", ".join(sorted(meshes - KNOWN_MESHES)))
    return problems


def main():
    check = "--check" in sys.argv[1:]
    qml = QML.read_text()
    web = WEB.read_text()
    a, b = web.find(BEGIN), web.find(END)
    if a < 0 or b < a:
        raise SystemExit(f"sync-cables: web.js has lost its marker lines:\n{BEGIN}\n{END}")
    body = convert(qml)
    new = web[:a + len(BEGIN)] + "\n" + body + "\n" + web[b:]
    problems = check_materials(qml, web)
    for p in problems:
        print(f"sync-cables: {p}", file=sys.stderr)
    if new == web:
        print("sync-cables: web.js is up to date with Scene.qml's code")
    elif check:
        print("sync-cables: web.js is out of date: run python3 web/sync-cables.py")
        sys.exit(1)
    else:
        WEB.write_text(new)
        print("sync-cables: updated scenes/cables/web.js; now try it next to Qt (README: Web)")
    if problems:
        sys.exit(1)


if __name__ == "__main__":
    main()
