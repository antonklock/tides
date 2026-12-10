// ribbons: polished metal ribbons flying away through an endless white room,
// the camera following. Each ribbon's head bobs up and down and drifts a
// little side to side; its body follows the path the head took, and casts a
// soft shadow on the floor where it dips low. The room has no walls or floor
// to draw: the background is white and so is everything far away, so floor
// and room run together.
//
// Drawn with Qt Quick 3D instead of a single fragment shader: each ribbon is
// a flat strip that ribbon.vert bends into shape every frame (ribbon.frag
// shades it as metal), and a second copy laid flat on the floor makes its
// shadow (shadow.frag).
//
// World: the floor is y = 0, the ribbons fly towards -z, and the camera
// stays near z = 0 while the room moves past (only the ribbons show that it
// does). Everything that grows with time is worked out here in double
// precision and handed to the shaders as wrapped phases.

import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

View3D {
    id: scene

    // Shared properties: the runner (SceneView) drives time, intro and
    // revision. revision reloads the shaders after an edit.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    // Watched by the preview: saving one reloads the shaders.
    readonly property var shaderFiles: ["ribbon.vert", "ribbon.frag", "shadow.frag"]

    // ------------------------------------------------------------- tweaks
    property int count: 6                  // number of ribbons
    property real thickness: 0.9           // band width, world units (the camera is ~2 up)
    property var colors: ["D53174", "E73642", "FA6523", "FAA27D"]
    property real speed: 3.2               // world units per second, ribbons and camera alike
    property real speedVariation: 0.1      // each ribbon speeds up and slows down by this
                                           // fraction of speed, but stays with the camera:
    property real nearest: 2.5             // its head is always this far ahead of the camera
    property real farthest: 7.5            // and never farther than this
    property real roughness: 0.18          // 0 = mirror; blurs the reflections
    property real saturation: 1.8          // 1 = as reflected; higher = more colour
    property real shadowStrength: 0.45     // darkness where a ribbon touches the floor
    property real shadowFalloff: 2.2       // how fast the shadow fades as it rises
    property real shadowSoftness: 1.0      // how much it spreads as it rises

    // ---------------------------------------------------------- the ribbons
    // One set of random values per ribbon, made from the seed by roll() (and
    // again if count changes): lane, height, wave sizes and speeds, twist,
    // how far ahead of the camera its head flies.
    property var params: []

    function rng(s) {
        // mulberry32: the same seed always gives the same scene.
        let a = Math.floor(s * 7919) >>> 0;
        return function () {
            a = (a + 0x6D2B79F5) >>> 0;
            let t = a;
            t = Math.imul(t ^ (t >>> 15), t | 1);
            t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
        };
    }

    function makeParams() {
        const r = rng(seed + 1);
        const range = (a, b) => a + (b - a) * r();
        const n = Math.max(1, count);
        const spacing = Math.min(1.1, 6.0 / n);
        const shift = Math.floor(r() * colors.length);
        const out = [];
        for (let i = 0; i < n; i++) {
            const a1 = range(0.30, 0.55);          // big slow bob
            const a2 = range(0.06, 0.16);          // small quick one on top
            // Low enough to dip close to the floor at the bottom of a bob.
            const low = range(0.04, 0.35);
            const y = low + a1 + a2 + thickness / 2;
            out.push({
                base: Qt.vector3d((i - (n - 1) / 2) * spacing + range(-0.15, 0.15),
                                  y, range(-Math.PI, Math.PI)),
                amp: Qt.vector4d(a1, a2, range(0.2, 0.5), range(0.8, 1.8)),
                freq: Qt.vector4d(range(0.22, 0.36), range(0.7, 1.1),
                                  range(0.12, 0.22), range(0.15, 0.4)),
                offset: Qt.vector4d(r() * 6.283, r() * 6.283, r() * 6.283, r() * 6.283),
                lead: range(0.25, 0.75),           // where in nearest..farthest it centres
                surgeFreq: range(0.12, 0.24),      // how often it pulls ahead and drops back
                surgePhase: r() * 6.283,
                color: hexColor(colors[(i + shift) % colors.length])
            });
        }
        params = out;
    }

    function hexColor(h) {
        const v = parseInt(String(h).replace("#", ""), 16);
        return Qt.vector3d(((v >> 16) & 255) / 255, ((v >> 8) & 255) / 255, (v & 255) / 255);
    }

    // How far ahead of the camera ribbon p's head is now. The ribbons and
    // the camera travel at the same speed; on top of that each head pulls
    // ahead and drops back on a slow sine, which is its speed varying by up
    // to speedVariation. The sine is kept within nearest..farthest (a
    // smaller swing if need be), so however long it runs no ribbon leaves.
    // During the intro the heads start behind the camera and fly out past it.
    function leadOf(p) {
        const centre = nearest + p.lead * (farthest - nearest);
        const room = Math.min(centre - nearest, farthest - centre);
        const swing = Math.min(speedVariation * speed / p.surgeFreq, room);
        return centre + swing * Math.sin(p.surgeFreq * time + p.surgePhase)
             - (1 - intro) * 16;
    }

    function wrap(a) {
        const t = 2 * Math.PI;
        return a - Math.floor(a / t) * t;
    }

    // The phases ribbon.vert needs: frequency times distance the head has
    // travelled, plus the ribbon's own offsets.
    function phaseOf(p) {
        const s = speed * time + leadOf(p);
        return Qt.vector4d(wrap(p.freq.x * s + p.offset.x), wrap(p.freq.y * s + p.offset.y),
                           wrap(p.freq.z * s + p.offset.z), wrap(p.freq.w * s + p.offset.w));
    }

    // Where ribbon p's head is (ribbon.vert at u = 0).
    function headAt(p) {
        const ph = phaseOf(p);
        return Qt.vector3d(p.base.x + p.amp.z * Math.sin(ph.z),
                           p.base.y + p.amp.x * Math.sin(ph.x) + p.amp.y * Math.sin(ph.y),
                           -leadOf(p));
    }

    function roll() {
        seed = Math.random() * 1000;
        makeParams();
    }
    onCountChanged: makeParams()
    onThicknessChanged: makeParams()
    onColorsChanged: makeParams()
    Component.onCompleted: if (params.length === 0) makeParams()

    // ------------------------------------------------------------ the room
    environment: SceneEnvironment {
        backgroundMode: SceneEnvironment.Color
        clearColor: "white"
        antialiasingMode: SceneEnvironment.MSAA
        antialiasingQuality: SceneEnvironment.VeryHigh
        tonemapMode: SceneEnvironment.TonemapModeNone
    }

    // ---------------------------------------------------------- the camera
    // Above and behind the ribbons, looking at where their heads are. It
    // leans with them a little but much less than they move, so it reads as
    // following rather than being fixed to them.
    camera: cam
    PerspectiveCamera {
        id: cam
        fieldOfView: 42
        clipNear: 0.05
        clipFar: 200
    }

    function updateCamera() {
        if (params.length === 0) return;
        let hx = 0, hy = 0, hz = 0;
        for (const p of params) {
            const h = headAt(p);
            hx += h.x; hy += h.y; hz += h.z;
        }
        hx /= params.length; hy /= params.length; hz /= params.length;
        cam.position = Qt.vector3d(0.35 * hx + 0.25 * Math.sin(0.1 * time),
                                   1.95 + 0.25 * hy + 0.1 * Math.sin(0.14 * time + 1.0),
                                   4.0);
        cam.lookAt(Qt.vector3d(0.7 * hx, 0.2 * hy, hz - 2.0));
    }
    onTimeChanged: updateCamera()
    onParamsChanged: updateCamera()

    // --------------------------------------------------------- the meshes
    // A flat strip, `segments` long and two vertices across. UV0.x runs 0
    // (head) to 1 (tail), UV0.y 0 to 1 across. The positions are only the
    // rough extent, for culling: ribbon.vert puts the vertices in place.
    readonly property int segments: 700
    readonly property real ribbonLength: 34

    ProceduralMesh {
        id: strip
        primitiveMode: ProceduralMesh.TriangleStrip
        Component.onCompleted: {
            const pos = [], uv = [], nrm = [];
            for (let i = 0; i <= scene.segments; i++) {
                const t = i / scene.segments;
                for (let j = 0; j < 2; j++) {
                    pos.push(Qt.vector3d(j * 2 - 1, 1, t * scene.ribbonLength - 12));
                    uv.push(Qt.vector2d(t, j));
                    nrm.push(Qt.vector3d(0, 1, 0));
                }
            }
            positions = pos;
            uv0s = uv;
            normals = nrm;
        }
    }

    Repeater3D {
        model: scene.params.length

        Node {
            id: ribbon
            required property int index
            readonly property var p: scene.params[index]
            readonly property vector4d phase: { scene.time; scene.intro; return scene.phaseOf(p); }
            readonly property real lead: { scene.time; scene.intro; return scene.leadOf(p); }

            // The ribbon.
            Model {
                geometry: strip
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    cullMode: Material.NoCulling
                    vertexShader: Qt.resolvedUrl("ribbon.vert") + "?rev=" + scene.revision
                    fragmentShader: Qt.resolvedUrl("ribbon.frag") + "?rev=" + scene.revision

                    property real shadowPass: 0
                    property real ribbonLength: scene.ribbonLength
                    property real halfWidth: scene.thickness / 2
                    property real shadowSoftness: scene.shadowSoftness
                    property vector3d base: ribbon.p.base
                    property vector4d amp: ribbon.p.amp
                    property vector4d freq: ribbon.p.freq
                    property vector4d phase: ribbon.phase
                    property real lead: ribbon.lead
                    property vector3d color: ribbon.p.color
                    property real roughness: scene.roughness
                    property real saturation: scene.saturation
                    property real floorLevel: 0.95
                    property real wallLevel: 0.5
                    property real ceilingLevel: 0.10
                    property real softboxLevel: 2.5
                    property real edgeWhite: 0.35
                    property real fogStart: 14
                    property real fogRange: 28
                }
            }

            // Its shadow on the floor, under it, so drawn after it is.
            Model {
                geometry: strip
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    cullMode: Material.NoCulling
                    depthDrawMode: Material.NeverDepthDraw
                    sourceBlend: CustomMaterial.One
                    destinationBlend: CustomMaterial.OneMinusSrcAlpha
                    vertexShader: Qt.resolvedUrl("ribbon.vert") + "?rev=" + scene.revision
                    fragmentShader: Qt.resolvedUrl("shadow.frag") + "?rev=" + scene.revision

                    property real shadowPass: 1
                    property real ribbonLength: scene.ribbonLength
                    property real halfWidth: scene.thickness / 2
                    property real shadowSoftness: scene.shadowSoftness
                    property vector3d base: ribbon.p.base
                    property vector4d amp: ribbon.p.amp
                    property vector4d freq: ribbon.p.freq
                    property vector4d phase: ribbon.phase
                    property real lead: ribbon.lead
                    property real shadowStrength: scene.shadowStrength
                    property real shadowFalloff: scene.shadowFalloff
                    property real shadowTint: 0.25
                    property real fogStart: 14
                    property real fogRange: 28
                }
            }
        }
    }
}
