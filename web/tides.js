// tides on the web: the scenes in a browser, with WebGL 2.
//
// A 2D scene's shader is loaded from scenes/<name>/scene.frag, the same file
// Qt compiles, and its Qt header (GLSL 440: the uniform block, the
// qt_TexCoord0 input, fragColor) is rewritten into GLSL ES 3.00 here, line
// for line, so compile errors point at the right lines of the original.
// scenes/<name>/web.js, if there is one, is the scene's Scene.qml for the web:
// its own uniforms, roll() and anything it draws over the picture. A web.js
// with a render() draws the whole scene itself (cables), with the helpers in
// `context` below.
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
// A still frame, for comparing with Qt: ?seed=123&t=40 fixes the random
// values and the time (the intro done).
const PARAMS = new URLSearchParams(location.search);
const STILL = { seed: PARAMS.get("seed"), t: PARAMS.get("t") };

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
// Returns the source, the uniforms (name -> type) of the block and the
// samplers.
function translate(src) {
    const uniforms = {}, samplers = [];
    let out = src.replace(/^#version\s+\d+.*$/m, "#version 300 es");
    out = out.replace(/^[ \t]*layout\s*\([^)]*\)\s*in\s+vec2\s+qt_TexCoord0\s*;/m,
        "precision highp float; precision highp int; in vec2 qt_TexCoord0;");
    out = out.replace(/layout\s*\([^)]*\)\s*out\s+vec4\s+(\w+)\s*;/, "out vec4 $1;");
    out = out.replace(/layout\s*\([^)]*\)\s*uniform\s+sampler2D\s+(\w+)\s*;/g, (m, n) => {
        samplers.push(n);
        return `uniform sampler2D ${n};`;
    });
    out = out.replace(/layout\s*\(\s*std140[^)]*\)\s*uniform\s+\w+\s*\{([\s\S]*?)\}\s*;/, (whole, body) => {
        const lines = body.split("\n").map((line) => line.replace(
            /^(\s*)(float|int|vec[234]|ivec[234]|mat[234])\s+([^;]+);/, (m, ws, type, names) => {
                for (const n of names.split(",")) uniforms[n.trim()] = type;
                return `${ws}uniform ${type} ${names};`;
            }));
        // The block's opening and closing lines go; what's on them stays put.
        return lines.join("\n");
    });
    return { source: out, uniforms, samplers };
}

function compile(type, source, label) {
    const sh = gl.createShader(type);
    gl.shaderSource(sh, source);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
        const log = gl.getShaderInfoLog(sh);
        gl.deleteShader(sh);
        throw new Error(`${label}:\n${log.trim()}`);
    }
    return sh;
}

// A program from two compiled shaders, with the locations of `names`.
function link(vs, fs, names, label) {
    const prog = gl.createProgram();
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
        const log = gl.getProgramInfoLog(prog);
        gl.deleteProgram(prog);
        throw new Error(`${label}:\n${log}`);
    }
    const loc = {};
    for (const n of names) loc[n] = gl.getUniformLocation(prog, n);
    return { prog, loc };
}

const vertexShader = compile(gl.VERTEX_SHADER, VERTEX, "vertex");

// A program for a 2D (ShaderEffect) fragment shader in Qt's GLSL 440.
function program2D(fragSource, label) {
    const { source, uniforms, samplers } = translate(fragSource);
    const fs = compile(gl.FRAGMENT_SHADER, source, label);
    const p = link(vertexShader, fs, [...Object.keys(uniforms), ...samplers], label);
    gl.deleteShader(fs);
    return { ...p, uniforms, samplers };
}

function setUniform(type, loc, v) {
    if (loc === null || loc === undefined || v === undefined) return;
    switch (type) {
        case "float": gl.uniform1f(loc, v); break;
        case "int": gl.uniform1i(loc, v); break;
        case "vec2": gl.uniform2fv(loc, v); break;
        case "vec3": gl.uniform3fv(loc, v); break;
        case "vec4": gl.uniform4fv(loc, v); break;
        case "mat4": gl.uniformMatrix4fv(loc, false, v); break;
    }
}

// Set a 2D program's uniforms from `values`, and draw it over the viewport.
function draw2D(p, values) {
    gl.useProgram(p.prog);
    for (const [n, type] of Object.entries(p.uniforms)) setUniform(type, p.loc[n], values[n]);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
}

const IDENTITY = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

// ------------------------------------------------------------- the scenes

// Errors to show, by what they're about (a file): shown until it's fixed.
const errors = new Map();
function setError(key, message) {
    if (message) errors.set(key, message); else errors.delete(key);
    errorBox.textContent = [...errors.values()].join("\n\n");
}

async function fetchText(url) {
    const res = await fetch(url, { cache: "no-store" });
    if (!res.ok) throw new Error(`${url.pathname}: ${res.status}`);
    return res.text();
}

// Files the current scene watches: { url, text, onChange }.
let watched = [];

// What a scene's web.js gets: the page, the GL context and the helpers.
function context(name) {
    const url = (rel) => new URL(`${name}/${rel}`, ROOT);
    return {
        gl, overlay, compile, link, program2D, draw2D, setUniform, setError,
        width: () => size.w,           // CSS pixels
        height: () => size.h,
        dpr: () => size.dpr,
        url,
        fetchText: (rel) => fetchText(url(rel)),
        // Call onChange(text) whenever rel changes on disk (served locally),
        // after first fetching it; resolves to its text now.
        async watch(rel, onChange) {
            const text = await fetchText(url(rel));
            watched.push({ url: url(rel), text, onChange });
            return text;
        },
    };
}

// A scene with no web.js: just a seed, as most Scene.qml files have.
const plainScene = () => ({
    values: { seed: 0 },
    roll() { this.values.seed = Math.random() * 1000; },
});

let current = null;      // { name, scene, prog, start, introStart }
let loadId = 0;

async function load(name) {
    const id = ++loadId;
    const entry = LIST.find((s) => s.name === name);
    const mod = entry.script ? await import(new URL(`${name}/web.js`, ROOT)) : null;
    const shader = mod && mod.custom ? null : await fetchText(new URL(`${name}/scene.frag`, ROOT));
    if (id !== loadId) return;                  // switched again meanwhile
    if (current && current.scene.dispose) current.scene.dispose();
    overlay.replaceChildren();
    watched = [];
    errors.clear();
    setError();
    const c = { name, scene: null, prog: null };
    const scene = mod ? mod.default(context(name)) : plainScene();
    if (scene.ready) await scene.ready;         // a custom scene's files
    if (id !== loadId) { if (scene.dispose) scene.dispose(); return; }
    c.scene = scene;
    if (!scene.render) {
        const compileIt = (text) => {
            try {
                const next = program2D(text, `${name}/scene.frag`);
                if (c.prog) gl.deleteProgram(c.prog.prog);
                c.prog = next;
                setError("scene.frag");
            } catch (e) {
                setError("scene.frag", e.message);
            }
        };
        compileIt(shader);
        watched.push({ url: new URL(`${name}/scene.frag`, ROOT), text: shader, onChange: compileIt });
    }
    c.start = c.introStart = performance.now();
    current = c;
    scene.roll();
    if (STILL.seed !== null) scene.values.seed = +STILL.seed;
    document.title = "tides: " + name;
    if (location.hash.slice(1) !== name) history.replaceState(null, "", "#" + name);
}

function reroll() {
    if (!current) return;
    current.scene.roll();
    if (STILL.seed !== null) current.scene.values.seed = +STILL.seed;
    current.introStart = performance.now();
}

function step(delta) {
    const i = Math.max(0, SCENES.indexOf(current ? current.name : SCENES[0]));
    load(SCENES[(i + delta + SCENES.length) % SCENES.length]).catch(showError);
    flashHint();
}

function showError(e) {
    setError("load", e.message || String(e));
}

// Served locally: a saved file comes back within a second. A bad shader keeps
// the last good one running and shows the error until it's fixed.
if (LIVE) {
    let busy = false;
    setInterval(async () => {
        if (busy) return;
        busy = true;
        const list = watched;
        for (const w of list) {
            let text;
            try { text = await fetchText(w.url); } catch { continue; }
            if (list !== watched) break;        // switched scene meanwhile
            if (text === w.text) continue;
            w.text = text;
            w.onChange(text);
        }
        busy = false;
    }, 1000);
}

// ------------------------------------------------------------- the window

// Sizes in CSS pixels, as Qt's are in logical pixels: the shaders draw their
// lines `1 / resolution.y` wide, so this keeps them looking as they do in Qt.
// The canvas itself is drawn at the device's pixels (capped at 2x, to keep
// phones cool, or at the scene's maxDpr).
const size = { w: 1, h: 1, dpr: 1 };
function resize() {
    const cap = current && current.scene && current.scene.maxDpr || 2;
    size.dpr = Math.min(window.devicePixelRatio || 1, cap);
    size.w = canvas.clientWidth;
    size.h = canvas.clientHeight;
    const w = Math.max(1, Math.round(size.w * size.dpr)), h = Math.max(1, Math.round(size.h * size.dpr));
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
    v.time = STILL.t !== null ? +STILL.t : (now - c.start) / 1000;
    v.intro = STILL.t !== null ? 1 : easeOutCubic(Math.min(1, (now - c.introStart) / INTRO_MS));
    v.resolution = [size.w, size.h];
    v.qt_Matrix = IDENTITY;
    v.qt_Opacity = 1;
    if (c.scene.frame) c.scene.frame(v);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, canvas.width, canvas.height);
    if (c.scene.render) c.scene.render(v);
    else if (c.prog) draw2D(c.prog, v);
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
