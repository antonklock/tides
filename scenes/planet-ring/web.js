// planet-ring for the web (web/tides.js): Scene.qml's uniforms, roll() and
// satellite hover callout, as JavaScript and HTML. Keep the two in step: the
// maths here follows Scene.qml (and through it satPos() / satShown() and
// ring() in scene.frag), the callout the same layout and timings.

const SPACECRAFT = [
    { name: "CASSINI", agency: "NASA · ESA · ASI", role: "Saturn orbiter · 2004–2017",
      fact: "Circled Saturn 294 times with 127 Titan flybys, then dived into its atmosphere on 15 Sep 2017." },
    { name: "HUYGENS", agency: "ESA", role: "Titan lander · 2005",
      fact: "Rode with Cassini and landed on Titan on 14 Jan 2005, sending 72 minutes of data from the surface." },
    { name: "PIONEER 11", agency: "NASA", role: "Flyby · 1 Sep 1979",
      fact: "The first spacecraft at Saturn. Passed about 21,000 km above the clouds and found the F ring." },
    { name: "VOYAGER 1", agency: "NASA", role: "Flyby · 12 Nov 1980",
      fact: "Passed 6,490 km from Titan, then 126,000 km above Saturn's cloud tops." },
    { name: "VOYAGER 2", agency: "NASA", role: "Flyby · 25 Aug 1981",
      fact: "Came within 100,800 km of the cloud tops, on its way to Uranus and Neptune." },
];

// These match the constants in scene.frag.
const HORIZON = -0.14;
const PLANET_R = 0.5390625;
const PLANET_LIFT = 0.35;
const PLANET_Y = HORIZON + PLANET_LIFT * PLANET_R;
const SAT_PERIOD = 180;
const SAT_SPREAD = 0.25;

const BLUE = "#26BBD9", GREEN = "#29D398", CYAN = "#59E1E3";
const FONT = "'ShureTechMono Nerd Font', 'Share Tech Mono', monospace";

const el = (tag, style) => {
    const e = document.createElement(tag);
    Object.assign(e.style, { position: "absolute", left: "0", top: "0" }, style);
    return e;
};

export default function create({ overlay, width, height }) {
    const v = {
        seed: 0,
        ringTilt: 0.33,
        ringFlat: 0.24,
        sat0: [1.10, 0.40, 0.25, 1],
        sat1: [1.18, -0.70, 0.15, -1],
        sat2: [1.22, 0.10, 0.35, 1],
        satTiming: [170, 190, 200, 0.3],
    };
    let craftOf = [0, 1, 2];
    let pointer = { x: -1, y: -1 };
    let hovered = -1, tracked = -1, shownCraft = 0;
    let satX = 0, satY = 0;
    // The callout's draw-in, 0..1: in over 320 ms (out cubic), out over
    // 300 ms (in quad), as Scene.qml's two animations.
    let reveal = 0, revealFrom = 0, revealAt = 0, revealing = false;

    // ----------------------------------------------------------- the callout
    const root = el("div", { width: "100%", height: "100%", display: "none" });
    const ring = el("div", { borderRadius: "50%", boxSizing: "border-box", borderStyle: "solid", borderColor: CYAN });
    const diag = el("div", { transformOrigin: "0 50%", background: `linear-gradient(to right, ${CYAN}, ${BLUE})` });
    const level = el("div", { background: BLUE });
    const box = el("div", { boxSizing: "border-box", background: `linear-gradient(to right, ${BLUE}, ${GREEN})` });
    const inner = el("div", { position: "static", background: "#05090b" });
    const name = el("div", { position: "static", color: CYAN, fontFamily: FONT });
    const meta = el("div", { position: "static", color: "#6F6F70", fontFamily: FONT });
    const fact = el("div", { position: "static", color: "#CBCED0", fontFamily: FONT, lineHeight: "1.2" });
    inner.append(name, meta, fact);
    box.append(inner);
    root.append(ring, diag, level, box);
    overlay.append(root);

    // ------------------------------------------------------------- the maths
    // Satellite k now: screen position in CSS pixels, and whether it can be
    // seen (not behind the planet or the front of the ring, not below the
    // horizon).
    function satState(k, time) {
        const o = [v.sat0, v.sat1, v.sat2][k];
        const period = v.satTiming[k];
        const tMid = (v.satTiming[3] + k / 3) * SAT_PERIOD;
        const th = -0.5 * Math.PI + o[3] * 2 * Math.PI * (time - tMid) / period;
        const rx = o[0] * Math.cos(th), ry = o[0] * o[2] * Math.sin(th);
        const c = Math.cos(o[1]), s = Math.sin(o[1]);
        const sx = c * rx - s * ry, sy = s * rx + c * ry;
        let visible = !(Math.sin(th) >= 0 && Math.hypot(sx, sy) < 1);
        const rc = Math.cos(v.ringTilt), rs = Math.sin(v.ringTilt);
        const ex = rc * sx + rs * sy, ey = (-rs * sx + rc * sy) / v.ringFlat;
        const rho = Math.hypot(ex, ey);
        const inBand = rho > 1.30 && rho < 2.05 && !(rho > 1.62 && rho < 1.72);
        if (inBand && ey < 0) visible = false;
        const y = PLANET_Y + sy * PLANET_R;
        if (y < HORIZON) visible = false;
        const h = height();
        return { x: width() / 2 + sx * PLANET_R * h, y: h * (0.5 - y), visible };
    }

    const scale = () => Math.max(0.9, Math.sqrt(height() / 1080));

    function updateHover(time, intro) {
        const u = scale();
        const hitR = 30 * u, holdR = 46 * u;
        let best = -1, bestD = 1e9, bx = 0, by = 0;
        for (let k = 0; pointer.x >= 0 && intro >= 0.9 && k < 3; k++) {
            const st = satState(k, time);
            if (!st.visible) continue;
            const d = Math.hypot(st.x - pointer.x, st.y - pointer.y);
            if (d < (k === hovered ? holdR : hitR) && d < bestD) {
                best = k; bestD = d; bx = st.x; by = st.y;
            }
        }
        if (best >= 0) {
            satX = bx;
            satY = by;
            if (best !== hovered) {
                shownCraft = craftOf[best];
                tracked = best;
                reveal = 0;
                revealFrom = 0;
                revealAt = performance.now();
                revealing = true;
                fill();
            }
        } else if (tracked >= 0 && reveal > 0) {
            const st = satState(tracked, time);
            satX = st.x;
            satY = st.y;
        }
        if (best < 0 && hovered >= 0) {
            revealFrom = reveal;
            revealAt = performance.now();
            revealing = false;
        }
        hovered = best;
    }

    function fill() {
        const c = SPACECRAFT[shownCraft];
        name.textContent = c.name;
        meta.textContent = c.agency + "   " + c.role;
        fact.textContent = c.fact;
    }

    function animateReveal(now) {
        if (revealing) {
            const t = Math.min(1, (now - revealAt) / 320);
            reveal = 1 - Math.pow(1 - t, 3);
            if (t >= 1) revealing = false;
        } else if (hovered < 0 && reveal > 0) {
            const t = Math.min(1, (now - revealAt) / 300);
            reveal = revealFrom * (1 - t * t);
        }
    }

    function layout() {
        root.style.display = reveal > 0 ? "block" : "none";
        if (reveal <= 0) return;
        const u = scale();
        const thin = Math.max(1, Math.round(u));
        const ringR = 5 * u, diagLen = 24 * u, levelLen = Math.round(14 * u);
        const boxW = Math.round(184 * u);
        const pad = Math.round(7 * u), reach = Math.round(12 * u);

        // The box's text first: its height decides which way the callout
        // goes. The inner box sits `thin` in from the gradient, which shows
        // only round its edge.
        inner.style.margin = thin + "px";
        inner.style.padding = pad - thin + "px";
        name.style.fontSize = Math.round(11 * u) + "px";
        name.style.letterSpacing = Math.round(1.6 * u) + "px";
        meta.style.fontSize = Math.round(8 * u) + "px";
        meta.style.letterSpacing = Math.round(0.8 * u) + "px";
        meta.style.marginTop = Math.round(2 * u) + "px";
        fact.style.fontSize = Math.round(9 * u) + "px";
        fact.style.marginTop = 2 * Math.round(2 * u) + Math.round(u) + "px";
        box.style.width = boxW + "px";
        const boxH = box.offsetHeight;

        const W = width();
        const dirX = satX + diagLen + levelLen + boxW + 16 * u > W ? -1 : 1;
        const dirY = satY - diagLen - boxH < 16 * u ? 1 : -1;
        const x0 = satX + dirX * ringR * Math.SQRT1_2;
        const y0 = satY + dirY * ringR * Math.SQRT1_2;
        const x1 = Math.round(satX + dirX * diagLen);
        const y1 = Math.round(satY + dirY * diagLen);
        const x2 = x1 + dirX * levelLen;
        const p1 = Math.min(1, reveal / 0.45);
        const p2 = Math.max(0, Math.min(1, (reveal - 0.45) / 0.25));
        const pBox = Math.max(0, (reveal - 0.6) / 0.4);

        const rw = 2 * ringR * (0.6 + 0.4 * p1);
        Object.assign(ring.style, {
            width: rw + "px", height: rw + "px", borderWidth: thin + "px", opacity: p1,
            transform: `translate(${satX - rw / 2}px, ${satY - rw / 2}px)`,
        });

        const ey = y1 + thin / 2;
        const len = Math.hypot(x1 - x0, ey - y0);
        const angle = Math.atan2(ey - y0, x1 - x0);
        Object.assign(diag.style, {
            width: len * p1 + "px", height: thin + "px",
            transform: `translate(${x0}px, ${y0 - thin / 2}px) rotate(${angle}rad)`,
        });

        const lw = Math.round(levelLen * p2);
        Object.assign(level.style, {
            width: lw + "px", height: thin + "px",
            transform: `translate(${dirX > 0 ? x1 : x1 - lw}px, ${y1}px)`,
        });

        const bx = dirX > 0 ? x2 : x2 - boxW;
        const by = dirY < 0 ? y1 - boxH + reach : y1 - reach;
        Object.assign(box.style, { opacity: pBox, transform: `translate(${bx}px, ${by}px)` });
    }

    return {
        values: v,

        // New random values: on every load, and on R / click.
        roll() {
            v.seed = Math.random() * 1000;
            v.ringTilt = (3 + Math.random() * 26) * Math.PI / 180 * (Math.random() < 0.5 ? -1 : 1);
            v.ringFlat = 0.16 + Math.random() * 0.16;
            const sats = [], periods = [];
            for (let k = 0; k < 3; k++) {
                const a = 1.08 + 0.17 * Math.random();
                const tilt = (Math.random() * 2 - 1) * 75 * Math.PI / 180;
                const maxFlat = Math.min((PLANET_LIFT - 0.12) / (a * Math.cos(tilt)), 0.9 / a);
                const squash = 0.05 + (maxFlat - 0.05) * Math.random();
                const dir = Math.random() < 0.5 ? -1 : 1;
                sats.push([a, tilt, squash, dir]);
                periods.push(SAT_PERIOD * (1 + SAT_SPREAD * (Math.random() * 2 - 1)));
            }
            [v.sat0, v.sat1, v.sat2] = sats;
            v.satTiming = [periods[0], periods[1], periods[2], Math.random()];
            const order = [...SPACECRAFT.keys()];
            for (let i = order.length - 1; i > 0; i--) {
                const j = Math.floor(Math.random() * (i + 1));
                [order[i], order[j]] = [order[j], order[i]];
            }
            craftOf = order.slice(0, 3);
            hovered = -1;
            tracked = -1;
            reveal = 0;
            revealing = false;
        },

        // Pointer in CSS pixels; x < 0 = the pointer left.
        pointer(x, y) { pointer = { x, y }; },

        // Every frame, with the uniforms just set (time, intro).
        frame({ time, intro }) {
            const now = performance.now();
            if (pointer.x >= 0 || reveal > 0 || hovered >= 0) updateHover(time, intro);
            animateReveal(now);
            layout();
        },

        dispose() { root.remove(); },
    };
}
