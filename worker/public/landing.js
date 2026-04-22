// Shipped landing page — static, zero-dep.

const SVG_NS = "http://www.w3.org/2000/svg";
const OVERSCAN = 1;

// Palette + calendar bucketing — keep in sync with
// ios/Shared/DesignSystem/Palette.swift (green.scale) and
// ios/Shared/DesignSystem/CommitGridData.swift (thresholds + biases).
const PAL = { scale: ["#ebedf0", "#9be9a8", "#40c463", "#30a14e", "#216e39"] };

// Mirror of the CSS --mesh-bg values. Kept as RGB triples because the overlay
// uses them inside an rgba() gradient stop.
const MESH_BG_LIGHT = "255,255,255";
const MESH_BG_DARK = "13,17,23";

// ── Brand mark ─────────────────────────────────────────────────────────────
(() => {
  const mark = document.getElementById("brandMark");
  if (!mark) return;
  const P = [
    [1, 2, 3, 1],
    [2, 4, 4, 2],
    [3, 4, 3, 2],
    [1, 2, 2, 1],
  ];
  for (const v of P.flat()) {
    const s = document.createElement("span");
    s.style.background = PAL.scale[v];
    mark.appendChild(s);
  }
})();

// ── Commit calendar ────────────────────────────────────────────────────────
(() => {
  const g = document.getElementById("calGrid");
  if (!g) return;
  const empty = getComputedStyle(document.documentElement)
    .getPropertyValue("--cal-empty")
    .trim();
  const cols = 52,
    rows = 7;
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const i = r * cols + c;
      const x = Math.sin(i * 9301 + 4829) * 233280;
      const v = x - Math.floor(x);
      const momentum = 0.3 + 0.3 * Math.sin((c / cols) * Math.PI * 1.3);
      const weekendBias = r === 0 || r === 6 ? -0.15 : 0;
      const score = v + momentum + weekendBias;
      let lvl = 0;
      if (score > 0.5) lvl = 1;
      if (score > 0.78) lvl = 2;
      if (score > 1.02) lvl = 3;
      if (score > 1.25) lvl = 4;
      if (c === 5 && r > 2) lvl = 0;
      if (c === 17 && r < 4) lvl = 0;
      const span = document.createElement("span");
      span.style.background = lvl === 0 ? empty : PAL.scale[lvl];
      g.appendChild(span);
    }
  }
})();

// ── Shared tilt state ──────────────────────────────────────────────────────
// Mousemove fires at pointer rate (often 1kHz). One listener feeds every Mesh
// instead of each attaching its own.
const tiltTarget = { x: 0, y: 0 };
window.addEventListener("mousemove", (e) => {
  tiltTarget.x = (e.clientX / window.innerWidth - 0.5) * 2;
  tiltTarget.y = (e.clientY / window.innerHeight - 0.5) * 2;
});
window.addEventListener("deviceorientation", (e) => {
  if (e.gamma == null || e.beta == null) return;
  tiltTarget.x = Math.max(-1, Math.min(1, e.gamma / 30));
  tiltTarget.y = Math.max(-1, Math.min(1, (e.beta - 45) / 30));
});

// ── Glow mesh ──────────────────────────────────────────────────────────────
// Mesh vertex math — keep frequencies/weights in sync with
// ios/Shipped/Views/SplashView.swift `drawMesh`. If you change one, change both.
class Mesh {
  constructor(selector, { cellPx = 72, bgAlpha = 0.85, bg = "theme" } = {}) {
    const el = document.querySelector(selector);
    if (!el) return;
    this.el = el;
    this.cellPx = cellPx;
    this.bgAlpha = bgAlpha;
    this.bg = bg; // "theme" → read --mesh-bg; else literal "r,g,b".

    this.size = {
      w: Math.max(100, el.clientWidth || 800),
      h: Math.max(100, el.clientHeight || 600),
    };
    this.tilt = { x: 0, y: 0 };
    this.start = Date.now();
    this.phaseOff = Math.random() * 1000;
    this.themeBg = MESH_BG_LIGHT;
    this.cols = 0;
    this.rows = 0;
    this.totalCols = 0;
    this.totalRows = 0;
    this.paths = [];
    this.hLines = [];
    this.vLines = [];

    this.svg = document.createElementNS(SVG_NS, "svg");
    this.svg.setAttribute("preserveAspectRatio", "none");
    Object.assign(this.svg.style, {
      position: "absolute",
      inset: "0",
      width: "100%",
      height: "100%",
    });
    el.appendChild(this.svg);

    this.overlay = document.createElement("div");
    Object.assign(this.overlay.style, {
      position: "absolute",
      inset: "0",
      pointerEvents: "none",
    });
    el.appendChild(this.overlay);

    this._readTheme();
    this._rebuild();
    this._bindResize();
    this._loop();
  }

  _readTheme() {
    if (this.bg !== "theme") return;
    const v = getComputedStyle(document.documentElement)
      .getPropertyValue("--mesh-bg")
      .trim();
    if (v) this.themeBg = v;
  }

  _bindResize() {
    this.ro = new ResizeObserver((entries) => {
      for (const e of entries) {
        const cr = e.contentRect;
        this.size = {
          w: Math.max(100, cr.width),
          h: Math.max(100, cr.height),
        };
      }
      this._rebuild();
    });
    this.ro.observe(this.el);

    if (this.bg === "theme") {
      const mq = window.matchMedia("(prefers-color-scheme: dark)");
      mq.addEventListener("change", () => {
        this._readTheme();
        this._applyOverlay();
      });
    }
  }

  _rebuild() {
    const { w: W, h: H } = this.size;
    this.svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
    const cols = Math.max(3, Math.round(W / this.cellPx));
    const rows = Math.max(3, Math.round(H / this.cellPx));
    if (cols === this.cols && rows === this.rows) return;
    this.cols = cols;
    this.rows = rows;
    this.totalCols = cols + OVERSCAN * 2;
    this.totalRows = rows + OVERSCAN * 2;

    while (this.svg.firstChild) this.svg.removeChild(this.svg.firstChild);
    this.paths = [];
    this.hLines = [];
    this.vLines = [];

    const fill = PAL.scale[3];
    const stroke = PAL.scale[4];

    for (let i = 0; i < this.totalRows * this.totalCols; i++) {
      const p = document.createElementNS(SVG_NS, "path");
      p.setAttribute("fill", fill);
      this.svg.appendChild(p);
      this.paths.push(p);
    }
    const makeLine = (arr) => {
      const l = document.createElementNS(SVG_NS, "line");
      l.setAttribute("stroke", stroke);
      l.setAttribute("stroke-width", "1.1");
      l.setAttribute("stroke-linecap", "round");
      this.svg.appendChild(l);
      arr.push(l);
    };
    const hCount = (this.totalRows + 1) * this.totalCols;
    const vCount = (this.totalCols + 1) * this.totalRows;
    for (let i = 0; i < hCount; i++) makeLine(this.hLines);
    for (let i = 0; i < vCount; i++) makeLine(this.vLines);

    this._applyOverlay();
  }

  _applyOverlay() {
    const bg = this.bg === "theme" ? this.themeBg : this.bg;
    this.overlay.style.background = `radial-gradient(ellipse at center, transparent 20%, rgba(${bg},${this.bgAlpha}) 95%)`;
  }

  _loop() {
    const frame = () => {
      this.tilt.x += (tiltTarget.x - this.tilt.x) * 0.06;
      this.tilt.y += (tiltTarget.y - this.tilt.y) * 0.06;

      const t = (Date.now() - this.start) / 1000 + this.phaseOff;
      const tt = t * 0.4;
      const { w: W, h: H } = this.size;
      const { cols, rows, totalCols, totalRows } = this;

      const verts = new Array(totalRows + 1);
      for (let r = 0; r <= totalRows; r++) {
        const row = new Array(totalCols + 1);
        for (let c = 0; c <= totalCols; c++) {
          const u = (c - OVERSCAN) / cols;
          const v = (r - OVERSCAN) / rows;
          const h =
            Math.sin(v * 3.2 + tt * 0.8) * 0.6 +
            Math.sin(u * 2.4 + v * 2.1 + tt * 0.55) * 0.45 +
            Math.cos(u * 4.1 - tt * 0.4) * 0.25 +
            Math.sin(u * 6.0 + v * 1.5 + tt * 1.1) * 0.12;
          const dy = h * 28;
          const squeeze = 1 + h * 0.05;
          const cx = (u - 0.5) * squeeze + 0.5;
          const dx = Math.sin(v * 3.0 + tt * 0.6) * 6;
          const edgeFalloff = Math.max(
            0,
            1 - Math.abs(u - 0.5) * 0.6 - Math.abs(v - 0.5) * 0.4,
          );
          const parallaxX = this.tilt.x * 20 * edgeFalloff;
          const parallaxY = this.tilt.y * 16 * edgeFalloff;
          row[c] = { x: cx * W + dx + parallaxX, y: v * H + dy + parallaxY, h };
        }
        verts[r] = row;
      }

      let qi = 0;
      for (let r = 0; r < totalRows; r++) {
        for (let c = 0; c < totalCols; c++) {
          const p00 = verts[r][c];
          const p10 = verts[r][c + 1];
          const p11 = verts[r + 1][c + 1];
          const p01 = verts[r + 1][c];
          const avgH = (p00.h + p10.h + p11.h + p01.h) / 4;
          const norm = (avgH + 1.5) / 3;
          const i = r * cols + c;
          const seed = Math.abs((Math.sin(i * 12.9 + 4.3) * 1000) % 1);
          const seed2 = Math.abs((Math.sin(i * 7.1 + 1.7) * 1000) % 1);
          const seed3 = Math.abs((Math.sin(i * 3.3 + 9.1) * 1000) % 1);
          const b1 = (Math.sin(tt * 0.55 + seed * 6.28) + 1) / 2;
          const b2 = (Math.sin(tt * 0.85 + seed2 * 6.28 + r * 0.3) + 1) / 2;
          const b3 = (Math.sin(tt * 1.05 + seed3 * 6.28 + c * 0.4) + 1) / 2;
          const intensity = 0.22 * norm + 0.3 * b1 + 0.22 * b2 + 0.14 * b3;
          const fillOp = 0.05 + intensity * 0.22;
          const path = this.paths[qi++];
          path.setAttribute(
            "d",
            `M ${p00.x} ${p00.y} L ${p10.x} ${p10.y} L ${p11.x} ${p11.y} L ${p01.x} ${p01.y} Z`,
          );
          path.setAttribute("opacity", fillOp);
        }
      }

      let hi = 0;
      for (let r = 0; r <= totalRows; r++) {
        for (let c = 0; c < totalCols; c++) {
          const a = verts[r][c],
            b = verts[r][c + 1];
          const avgH = (a.h + b.h) / 2;
          const norm = (avgH + 1.5) / 3;
          const wig = (Math.sin(tt * 0.8 + (r * cols + c) * 0.7) + 1) / 2;
          const op = 0.16 + norm * 0.3 + wig * 0.06;
          const l = this.hLines[hi++];
          l.x1.baseVal.value = a.x;
          l.y1.baseVal.value = a.y;
          l.x2.baseVal.value = b.x;
          l.y2.baseVal.value = b.y;
          l.setAttribute("stroke-opacity", op);
        }
      }

      let vi = 0;
      for (let c = 0; c <= totalCols; c++) {
        for (let r = 0; r < totalRows; r++) {
          const a = verts[r][c],
            b = verts[r + 1][c];
          const avgH = (a.h + b.h) / 2;
          const norm = (avgH + 1.5) / 3;
          const wig = (Math.sin(tt * 0.8 + (r * cols + c) * 0.7 + 1.3) + 1) / 2;
          const op = 0.16 + norm * 0.3 + wig * 0.06;
          const l = this.vLines[vi++];
          l.x1.baseVal.value = a.x;
          l.y1.baseVal.value = a.y;
          l.x2.baseVal.value = b.x;
          l.y2.baseVal.value = b.y;
          l.setAttribute("stroke-opacity", op);
        }
      }

      this.raf = requestAnimationFrame(frame);
    };
    this.raf = requestAnimationFrame(frame);
  }
}

new Mesh("#heroMesh", { cellPx: 64, bgAlpha: 0.72 });
new Mesh("#phoneMesh", { cellPx: 56, bgAlpha: 0.12 });
new Mesh("#ctaMesh", { cellPx: 72, bgAlpha: 0.5, bg: MESH_BG_DARK });
