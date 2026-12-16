// tides on the web: the 2D scenes in a browser, with WebGL 2.
//
// Each scene's shader is loaded from scenes/<name>/scene.frag, the same file
// Qt compiles, and its Qt header (GLSL 440: the uniform block, the
// qt_TexCoord0 input, fragColor) is rewritten into GLSL ES 3.00 here, line
// for line, so compile errors point at the right lines of the original.
// scenes/<name>/web.js, if there is one, is the scene's Scene.qml for the web:
// its own uniforms, roll() and anything it draws over the picture.
//
// Click or R: new random values + replay the intro. [ and ]: previous / next
// scene. F or a double click: full screen. The scene is in the address
// (#ravine). Served from localhost, a saved shader is reloaded within a second.

// scenes.json: the scenes in order; "script" when it has a web.js.
const LIST = await (await fetch("scenes.json")).json();
const SCENES = LIST.map((s) => s.name);
const ROOT = new URL("../scenes/", import.meta.url);
const INTRO_MS = 2200;
const LIVE = ["localhost", "127.0.0.1", "[::1]", ""].includes(location.hostname);

const canvas = document.getElementById("view");
const overlay = document.getElementById("overlay");
const hint = document.getElementById("hint");
const errorBox = document.getElementById("error");

const gl = canvas.getContext("webgl2", { antialias: false, alpha: false, preserveDrawingBuffer: false });
if (!gl) {
    errorBox.textContent = "This browser can't run WebGL 2.";
    throw new Error("no WebGL 2");
}

// ------------------------------------------------------------ the shaders

// A full-screen triangle. qt_TexCoord0 runs 0..1 from the top left, as in a
// Qt ShaderEffect.
const VERTEX = `#version 300 es
out vec2 qt_TexCoord0;
void main() {
    vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0);
    qt_TexCoord0 = vec2(0.5 * (p.x + 1.0), 0.5 * (1.0 - p.y));
    gl_Position = vec4(p, 0.0, 1.0);
}`;

// Qt's GLSL 440 header to GLSL ES 3.00, keeping every line where it was.
// Returns the source and the uniforms (name -> type) of the block.
function translate(src) {
    const uniforms = {};
    let out = src.replace(/^#version\s+\d+.*$/m, "#version 300 es");
    out = out.replace(/^[ \t]*layout\s*\([^)]*\)\s*in\s+vec2\s+qt_TexCoord0\s*;/m,
        "precision highp float; precision highp int; in vec2 qt_TexCoord0;");
    out = out.replace(/layout\s*\([^)]*\)\s*out\s+vec4\s+(\w+)\s*;/, "out vec4 $1;");
    out = out.replace(/layout\s*\([^)]*\)\s*uniform\s+(sampler2D\s+\w+\s*;)/g, "uniform $1");
    out = out.replace(/layout\s*\(\s*std140[^)]*\)\s*uniform\s+\w+\s*\{([\s\S]*?)\}\s*;/, (whole, body) => {
        const lines = body.split("\n").map((line) => line.replace(
            /^(\s*)(float|int|vec[234]|ivec[234]|mat[234])\s+([^;]+);/, (m, ws, type, names) => {
                for (const n of names.split(",")) uniforms[n.trim()] = type;
                return `${ws}uniform ${type} ${names};`;
            }));
        // The block's opening and closing lines go; what's on them stays put.
        return lines.join("\n");
    });
    return { source: out, uniforms };
}

function compile(type, source) {
    const sh = gl.createShader(type);
    gl.shaderSource(sh, source);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
        const log = gl.getShaderInfoLog(sh);
        gl.deleteShader(sh);
        throw new Error(log);
    }
    return sh;
}

const vertexShader = compile(gl.VERTEX_SHADER, VERTEX);

// A program for a scene's fragment shader, with its uniforms' locations.
function program(fragSource, name) {
    const { source, uniforms } = translate(fragSource);
    let fs;
    try {
        fs = compile(gl.FRAGMENT_SHADER, source);
    } catch (e) {
        throw new Error(`${name}/scene.frag:\n${e.message.trim()}`);
    }
    const prog = gl.createProgram();
    gl.attachShader(prog, vertexShader);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    gl.deleteShader(fs);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS))
        throw new Error(`${name}/scene.frag:\n${gl.getProgramInfoLog(prog)}`);
    const loc = {};
    for (const n of Object.keys(uniforms)) loc[n] = gl.getUniformLocation(prog, n);
    return { prog, uniforms, loc };
}

function setUniform(type, loc, v) {
    if (loc === null || v === undefined) return;
    switch (type) {
        case "float": gl.uniform1f(loc, v); break;
        case "int": gl.uniform1i(loc, v); break;
        case "vec2": gl.uniform2fv(loc, v); break;
        case "vec3": gl.uniform3fv(loc, v); break;
        case "vec4": gl.uniform4fv(loc, v); break;
        case "mat4": gl.uniformMatrix4fv(loc, false, v); break;
    }
}

const IDENTITY = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

// ------------------------------------------------------------- the scenes

// A scene with no web.js: just a seed, as most Scene.qml files have.
const plainScene = () => ({
    values: { seed: 0 },
    roll() { this.values.seed = Math.random() * 1000; },
});

let current = null;      // { name, shader, scene, prog, start, introStart }
let loadId = 0;

async function fetchText(url) {
    const res = await fetch(url, { cache: "no-store" });
    if (!res.ok) throw new Error(`${url.pathname}: ${res.status}`);
    return res.text();
}

async function load(name) {
    const id = ++loadId;
    const shader = await fetchText(new URL(`${name}/scene.frag`, ROOT));
    const entry = LIST.find((s) => s.name === name);
    const mod = entry.script ? await import(new URL(`${name}/web.js`, ROOT)) : null;
    if (id !== loadId) return;                  // switched again meanwhile
    if (current && current.scene.dispose) current.scene.dispose();
    overlay.replaceChildren();
    const scene = mod ? mod.default({ overlay, width: () => size.w, height: () => size.h }) : plainScene();
    let prog = null;
    try {
        prog = program(shader, name);
        errorBox.textContent = "";
    } catch (e) {
        errorBox.textContent = e.message;
    }
    const now = performance.now();
    current = { name, shader, scene, prog, start: now, introStart: now };
    scene.roll();
    document.title = "tides: " + name;
    if (location.hash.slice(1) !== name) history.replaceState(null, "", "#" + name);
}

function reroll() {
    if (!current) return;
    current.scene.roll();
    current.introStart = performance.now();
}

function step(delta) {
    const i = Math.max(0, SCENES.indexOf(current ? current.name : SCENES[0]));
    load(SCENES[(i + delta + SCENES.length) % SCENES.length]).catch(showError);
    flashHint();
}

function showError(e) {
    errorBox.textContent = e.message || String(e);
}

// Served locally: a saved shader comes back within a second. A bad one keeps
// the last good one running and shows the error until it's fixed.
if (LIVE) {
    setInterval(async () => {
        if (!current) return;
        const c = current;
        let text;
        try { text = await fetchText(new URL(`${c.name}/scene.frag`, ROOT)); } catch { return; }
        if (c !== current || text === c.shader) return;
        c.shader = text;
        try {
            const next = program(text, c.name);
            if (c.prog) gl.deleteProgram(c.prog.prog);
            c.prog = next;
            errorBox.textContent = "";
        } catch (e) {
            errorBox.textContent = e.message;
        }
    }, 1000);
}

// ------------------------------------------------------------- the window

// Sizes in CSS pixels, as Qt's are in logical pixels: the shaders draw their
// lines `1 / resolution.y` wide, so this keeps them looking as they do in Qt.
// The canvas itself is drawn at the device's pixels (capped at 2x, to keep
// phones cool).
const size = { w: 1, h: 1 };
function resize() {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    size.w = canvas.clientWidth;
    size.h = canvas.clientHeight;
    const w = Math.max(1, Math.round(size.w * dpr)), h = Math.max(1, Math.round(size.h * dpr));
    if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
    }
}

const easeOutCubic = (t) => 1 - Math.pow(1 - t, 3);

function frame(now) {
    requestAnimationFrame(frame);
    resize();
    const c = current;
    if (!c) return;
    const v = c.scene.values;
    v.time = (now - c.start) / 1000;
    v.intro = easeOutCubic(Math.min(1, (now - c.introStart) / INTRO_MS));
    v.resolution = [size.w, size.h];
    v.qt_Matrix = IDENTITY;
    v.qt_Opacity = 1;
    if (c.scene.frame) c.scene.frame(v);
    if (!c.prog) return;
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.useProgram(c.prog.prog);
    for (const [n, type] of Object.entries(c.prog.uniforms)) setUniform(type, c.prog.loc[n], v[n]);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
}

// Scene name and keys, shown for a few seconds after a switch.
let hintTimer = 0;
function flashHint() {
    const name = current ? current.name : "";
    const touch = matchMedia("(pointer: coarse)").matches;
    hint.textContent = touch
        ? "tap new roll   ·   swipe switch scene"
        : `${name}   ·   R new roll   ·   [ ] switch scene   ·   F full screen`;
    hint.className = "shown";
    clearTimeout(hintTimer);
    hintTimer = setTimeout(() => { hint.className = "fading"; }, 2700);
}

function toggleFullScreen() {
    if (document.fullscreenElement) document.exitFullscreen();
    else document.documentElement.requestFullscreen?.().catch(() => {});
}

addEventListener("keydown", (e) => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    if (e.key === "r" || e.key === "R") reroll();
    else if (e.key === "]") step(1);
    else if (e.key === "[") step(-1);
    else if (e.key === "f" || e.key === "F") toggleFullScreen();
    else return;
    e.preventDefault();
});

// Pointer: hovering for scenes that react to it, click for a new roll, and
// on touch screens a sideways swipe to switch scenes.
let down = null;
canvas.addEventListener("pointermove", (e) => {
    if (e.pointerType === "mouse" && current && current.scene.pointer) current.scene.pointer(e.clientX, e.clientY);
});
canvas.addEventListener("pointerleave", () => {
    if (current && current.scene.pointer) current.scene.pointer(-1, -1);
});
canvas.addEventListener("pointerdown", (e) => { down = { x: e.clientX, y: e.clientY }; });
canvas.addEventListener("pointerup", (e) => {
    if (!down) return;
    const dx = e.clientX - down.x, dy = e.clientY - down.y;
    down = null;
    if (Math.abs(dx) > 60 && Math.abs(dx) > 2 * Math.abs(dy)) step(dx < 0 ? 1 : -1);
    else if (Math.hypot(dx, dy) < 10) reroll();
});
canvas.addEventListener("dblclick", toggleFullScreen);

addEventListener("hashchange", () => {
    const name = location.hash.slice(1);
    if (SCENES.includes(name) && (!current || current.name !== name)) load(name).catch(showError);
});

const first = location.hash.slice(1);
await load(SCENES.includes(first) ? first : SCENES[0]).catch(showError);
flashHint();
requestAnimationFrame(frame);
