(() => {
  const $ = id => document.getElementById(id);
  const app = $("app"), view = $("view"), capture = $("capture"), captureImg = $("captureImg");
  const editor = $("editor"), canvas = $("canvas"), ctx = canvas.getContext("2d"), textInput = $("textInput");

  const TOOLS = {
    V: ["Select", "Click a mark to select it. Drag to move, Delete removes, arrows nudge."],
    A: ["Arrow", "Drag to point at something. Shift snaps to 45°."],
    T: ["Text", "Click and type. Return commits, Shift+Return adds a line."],
    R: ["Rectangle", "Drag to frame what matters. Shift makes a square."],
    O: ["Oval", "Drag to circle it. Shift makes a perfect circle."],
    P: ["Pencil", "Draw freehand."],
    H: ["Highlighter", "Mark text like a real marker: it multiplies, never hides."],
    B: ["Pixelate", "Drag over secrets. Blocks are too coarse to read back."],
    N: ["Steps", "Click to drop numbered badges. They count up on their own."],
    S: ["Spotlight", "Drag to keep one part bright and dim the rest."],
    C: ["Crop", "Drag the area to keep. Return applies, Esc cancels."],
  };
  const COLORS = ["#ef4444", "#f97316", "#facc15", "#22c55e", "#22d3ee", "#6366f1", "#a855f7", "#ffffff", "#0f172a"];
  const SIZES = [{ line: 2, font: 16, badge: 11 }, { line: 4, font: 24, badge: 14 }, { line: 8, font: 40, badge: 20 }];
  const KIND = { A: "arrow", R: "rect", O: "oval", P: "pencil", H: "highlight", B: "blur", S: "spot", C: "crop" };

  let mode = "capture", active = false;
  let base = null, unit = 2, annos = [], undoStack = [], redoStack = [];
  let tool = "A", color = COLORS[0], sizeIndex = 1, selected = null;
  let drag = null, crop = null, editingText = null, hover = null;

  const sampler = document.createElement("canvas");
  const sctx = sampler.getContext("2d", { willReadFrequently: true });

  function loadSample() {
    sampler.width = captureImg.naturalWidth;
    sampler.height = captureImg.naturalHeight;
    sctx.drawImage(captureImg, 0, 0);
  }
  captureImg.complete && captureImg.naturalWidth ? loadSample() : captureImg.addEventListener("load", loadSample);

  function hexAt(source, x, y) {
    const c = source.getContext("2d", { willReadFrequently: true });
    const px = Math.max(0, Math.min(source.width - 1, Math.floor(x)));
    const py = Math.max(0, Math.min(source.height - 1, Math.floor(y)));
    const [r, g, b] = c.getImageData(px, py, 1, 1).data;
    return "#" + [r, g, b].map(v => v.toString(16).padStart(2, "0")).join("").toUpperCase();
  }

  function setStatus(name, text) {
    $("toolName").textContent = t(name);
    $("toolText").textContent = t(text);
  }

  // ---------- capture mode ----------
  const cH = $("cH"), cV = $("cV"), cSel = $("cSel"), cSize = $("cSize"), cLp = $("cLp"), cZ = $("cZ"), cHint = $("cHint");
  let start = null;

  function captureLocal(e) {
    const r = capture.getBoundingClientRect();
    return { x: Math.max(0, Math.min(r.width, e.clientX - r.left)), y: Math.max(0, Math.min(r.height, e.clientY - r.top)), w: r.width, h: r.height };
  }

  capture.addEventListener("pointermove", e => {
    const p = captureLocal(e);
    cH.style.top = p.y + "px";
    cV.style.left = p.x + "px";
    const f = 10;
    cZ.style.backgroundSize = `${p.w * f}px ${p.h * f}px`;
    cZ.style.backgroundPosition = `${60 - p.x * f}px ${48 - p.y * f}px`;
    if (sampler.width) {
      const hex = hexAt(sampler, p.x / p.w * sampler.width, p.y / p.h * sampler.height);
      $("cSw").style.background = hex;
      $("cHex").textContent = hex;
      $("infoHex").textContent = hex;
    }
    cLp.style.display = "block";
    cLp.style.left = (p.x + 140 > p.w ? p.x - 136 : p.x + 16) + "px";
    cLp.style.top = (p.y + 140 > p.h ? p.y - 136 : p.y + 16) + "px";
    if (!start) return;
    const r = norm(start.x, start.y, p.x - start.x, p.y - start.y);
    cSel.style.display = "block";
    Object.assign(cSel.style, { left: r.x + "px", top: r.y + "px", width: r.w + "px", height: r.h + "px" });
    const k = sampler.width / 2 / p.w;
    cSize.style.display = "block";
    cSize.textContent = `${Math.round(r.w * k)} × ${Math.round(r.h * k)}`;
    cSize.style.left = r.x + r.w / 2 + "px";
    cSize.style.top = Math.min(r.y + r.h + 10, p.h - 34) + "px";
    $("infoSize").textContent = cSize.textContent;
  });
  capture.addEventListener("pointerdown", e => {
    if (e.button !== 0) return;
    capture.setPointerCapture(e.pointerId);
    start = captureLocal(e);
    cHint.style.opacity = 0;
  });
  capture.addEventListener("pointerup", e => {
    if (!start) return;
    const p = captureLocal(e);
    const r = norm(start.x, start.y, p.x - start.x, p.y - start.y);
    start = null;
    cSel.style.display = cSize.style.display = "none";
    if (!sampler.width) return;
    const k = sampler.width / p.w;
    if (r.w < 6 || r.h < 6) return openImage(sampler, 2);
    const out = document.createElement("canvas");
    out.width = Math.round(r.w * k);
    out.height = Math.round(r.h * k);
    out.getContext("2d").drawImage(sampler, r.x * k, r.y * k, out.width, out.height, 0, 0, out.width, out.height);
    showToast(t("✓ Captured — in the app it's on your clipboard now"));
    openImage(out, 2);
  });
  capture.addEventListener("pointerleave", () => { if (!start) cLp.style.display = "none"; });
  capture.addEventListener("contextmenu", e => { e.preventDefault(); start = null; cSel.style.display = cSize.style.display = "none"; });

  function enterCapture() {
    commitText();
    mode = "capture";
    capture.style.display = "block";
    editor.classList.remove("on");
    cHint.style.opacity = 1;
    $("infoSize").textContent = "—";
    setStatus("Capture", "The screen is frozen. Drag to select, or click for the whole screen.");
    refreshButtons();
  }

  function openImage(source, scale) {
    base = copyCanvas(source);
    unit = scale || Math.max(1, Math.round(base.width / 1000));
    annos = [];
    undoStack = [];
    redoStack = [];
    selected = null;
    crop = null;
    mode = "edit";
    active = true;
    capture.style.display = "none";
    editor.classList.add("on");
    pickTool(tool === "C" ? "A" : tool);
    $("infoHex").textContent = t("Tab copies a color");
    layout();
    render();
  }

  function copyCanvas(source, sx = 0, sy = 0, sw = source.width, sh = source.height) {
    const c = document.createElement("canvas");
    c.width = Math.max(1, Math.round(sw));
    c.height = Math.max(1, Math.round(sh));
    c.getContext("2d").drawImage(source, sx, sy, sw, sh, 0, 0, c.width, c.height);
    return c;
  }

  // ---------- geometry ----------
  function norm(x, y, w, h) {
    return { x: Math.min(x, x + w), y: Math.min(y, y + h), w: Math.abs(w), h: Math.abs(h) };
  }

  function bounds(a) {
    switch (a.kind) {
      case "arrow": return norm(a.x1, a.y1, a.x2 - a.x1, a.y2 - a.y1);
      case "pencil": case "highlight": {
        const xs = a.pts.map(p => p[0]), ys = a.pts.map(p => p[1]);
        const pad = a.kind === "highlight" ? a.line * 2.5 : a.line;
        return { x: Math.min(...xs) - pad, y: Math.min(...ys) - pad, w: Math.max(...xs) - Math.min(...xs) + pad * 2, h: Math.max(...ys) - Math.min(...ys) + pad * 2 };
      }
      case "counter": return { x: a.x - a.r, y: a.y - a.r, w: a.r * 2, h: a.r * 2 };
      case "text": {
        ctx.font = font(a.font);
        const lines = a.text.split("\n");
        const w = Math.max(...lines.map(l => ctx.measureText(l).width));
        return { x: a.x, y: a.y, w: w + 8 * unit, h: lines.length * a.font * 1.15 };
      }
      default: return norm(a.x, a.y, a.w, a.h);
    }
  }

  function segDist(px, py, x1, y1, x2, y2) {
    const dx = x2 - x1, dy = y2 - y1, len = dx * dx + dy * dy;
    const t = len ? Math.max(0, Math.min(1, ((px - x1) * dx + (py - y1) * dy) / len)) : 0;
    return Math.hypot(px - (x1 + t * dx), py - (y1 + t * dy));
  }

  function hit(a, p) {
    const slop = 6 * unit;
    if (a.kind === "arrow") return segDist(p.x, p.y, a.x1, a.y1, a.x2, a.y2) < a.line * 2 + slop;
    if (a.kind === "rect" || a.kind === "oval") {
      const b = bounds(a);
      const inside = p.x > b.x - slop && p.x < b.x + b.w + slop && p.y > b.y - slop && p.y < b.y + b.h + slop;
      const deep = p.x > b.x + slop && p.x < b.x + b.w - slop && p.y > b.y + slop && p.y < b.y + b.h - slop;
      return inside && !deep;
    }
    if (a.kind === "pencil" || a.kind === "highlight") {
      for (let i = 1; i < a.pts.length; i++) {
        if (segDist(p.x, p.y, ...a.pts[i - 1], ...a.pts[i]) < a.line * (a.kind === "highlight" ? 2.5 : 1) + slop) return true;
      }
      return false;
    }
    const b = bounds(a);
    return p.x >= b.x && p.x <= b.x + b.w && p.y >= b.y && p.y <= b.y + b.h;
  }

  function topmost(p) {
    for (let i = annos.length - 1; i >= 0; i--) if (hit(annos[i], p)) return annos[i];
    return null;
  }

  function translate(a, dx, dy) {
    if (a.kind === "arrow") { a.x1 += dx; a.y1 += dy; a.x2 += dx; a.y2 += dy; }
    else if (a.pts) a.pts = a.pts.map(([x, y]) => [x + dx, y + dy]);
    else { a.x += dx; a.y += dy; }
  }

  // ---------- drawing ----------
  const font = size => `800 ${size}px -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif`;

  function isLight(hex) {
    const n = parseInt(hex.slice(1), 16);
    return (0.299 * (n >> 16) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) > 160;
  }

  function drawArrow(c, a) {
    const dx = a.x2 - a.x1, dy = a.y2 - a.y1, len = Math.hypot(dx, dy);
    if (len < 1) return;
    const ux = dx / len, uy = dy / len, nx = -uy, ny = ux;
    const head = Math.min(len * 0.6, a.line * 3.2 + 10 * unit);
    const wing = head * 0.62;
    const bx = a.x2 - ux * head, by = a.y2 - uy * head;
    const tail = a.line * 0.35, neck = a.line * 0.95;
    c.beginPath();
    c.moveTo(a.x1 + nx * tail, a.y1 + ny * tail);
    c.lineTo(bx + nx * neck, by + ny * neck);
    c.lineTo(bx + nx * wing, by + ny * wing);
    c.lineTo(a.x2, a.y2);
    c.lineTo(bx - nx * wing, by - ny * wing);
    c.lineTo(bx - nx * neck, by - ny * neck);
    c.lineTo(a.x1 - nx * tail, a.y1 - ny * tail);
    c.closePath();
    c.fillStyle = a.color;
    c.lineJoin = "round";
    c.lineWidth = unit;
    c.strokeStyle = a.color;
    c.fill();
    c.stroke();
  }

  function smooth(c, pts) {
    c.beginPath();
    c.moveTo(...pts[0]);
    for (let i = 1; i < pts.length - 1; i++) {
      const mx = (pts[i][0] + pts[i + 1][0]) / 2, my = (pts[i][1] + pts[i + 1][1]) / 2;
      c.quadraticCurveTo(pts[i][0], pts[i][1], mx, my);
    }
    c.lineTo(...pts[pts.length - 1]);
  }

  function drawPixelate(c, a, source) {
    const r = norm(a.x, a.y, a.w, a.h);
    if (r.w < 1 || r.h < 1) return;
    const block = 10 * unit;
    const small = document.createElement("canvas");
    small.width = Math.max(1, Math.ceil(r.w / block));
    small.height = Math.max(1, Math.ceil(r.h / block));
    small.getContext("2d").drawImage(source, r.x, r.y, r.w, r.h, 0, 0, small.width, small.height);
    c.save();
    c.imageSmoothingEnabled = false;
    c.drawImage(small, 0, 0, small.width, small.height, r.x, r.y, small.width * block, small.height * block);
    c.restore();
  }

  function drawScene(c, forScreen) {
    c.clearRect(0, 0, base.width, base.height);
    c.drawImage(base, 0, 0);
    annos.filter(a => a.kind === "blur").forEach(a => drawPixelate(c, a, base));
    const spots = annos.filter(a => a.kind === "spot");
    if (spots.length) {
      c.save();
      c.beginPath();
      c.rect(0, 0, base.width, base.height);
      spots.forEach(s => { const r = norm(s.x, s.y, s.w, s.h); c.roundRect(r.x, r.y, r.w, r.h, 6 * unit); });
      c.fillStyle = "rgba(0, 0, 0, 0.55)";
      c.fill("evenodd");
      c.restore();
    }
    for (const a of annos) {
      if (a.kind === "blur" || a.kind === "spot") continue;
      if (forScreen && editingText && editingText.anno === a) continue;
      c.save();
      c.strokeStyle = c.fillStyle = a.color;
      c.lineWidth = a.line;
      c.lineCap = c.lineJoin = "round";
      if (a.kind !== "highlight" && a.kind !== "text") { c.shadowColor = "rgba(0,0,0,0.28)"; c.shadowBlur = 3 * unit; c.shadowOffsetY = unit; }
      switch (a.kind) {
        case "arrow": drawArrow(c, a); break;
        case "rect": { const r = norm(a.x, a.y, a.w, a.h); c.beginPath(); c.roundRect(r.x, r.y, r.w, r.h, 3 * unit); c.stroke(); break; }
        case "oval": { const r = norm(a.x, a.y, a.w, a.h); c.beginPath(); c.ellipse(r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2, 0, 0, Math.PI * 2); c.stroke(); break; }
        case "pencil": smooth(c, a.pts); c.stroke(); break;
        case "highlight":
          c.globalCompositeOperation = "multiply";
          c.globalAlpha = 0.55;
          c.lineWidth = a.line * 5;
          c.lineCap = "butt";
          smooth(c, a.pts);
          c.stroke();
          break;
        case "counter":
          c.beginPath(); c.arc(a.x, a.y, a.r, 0, Math.PI * 2); c.fill();
          c.shadowColor = "transparent";
          c.lineWidth = 2 * unit; c.strokeStyle = "#fff"; c.stroke();
          c.fillStyle = isLight(a.color) ? "#0f172a" : "#fff";
          c.font = font(a.r * 1.15); c.textAlign = "center"; c.textBaseline = "middle";
          c.fillText(String(a.n), a.x, a.y + a.r * 0.06);
          break;
        case "text":
          c.font = font(a.font); c.textBaseline = "top";
          c.lineWidth = Math.max(2, a.font / 6);
          c.strokeStyle = isLight(a.color) ? "#0f172a" : "#ffffff";
          a.text.split("\n").forEach((line, i) => {
            c.strokeText(line, a.x + 4 * unit, a.y + i * a.font * 1.15);
            c.fillText(line, a.x + 4 * unit, a.y + i * a.font * 1.15);
          });
          break;
      }
      c.restore();
    }
    if (!forScreen) return;
    if (crop) {
      const r = norm(crop.x, crop.y, crop.w, crop.h);
      c.save();
      c.beginPath();
      c.rect(0, 0, base.width, base.height);
      c.rect(r.x, r.y, r.w, r.h);
      c.fillStyle = "rgba(2, 6, 23, 0.6)";
      c.fill("evenodd");
      c.setLineDash([6 * unit, 4 * unit]);
      c.strokeStyle = "#22d3ee";
      c.lineWidth = 1.5 * unit;
      c.strokeRect(r.x, r.y, r.w, r.h);
      c.restore();
    }
    const sel = selected && annos.includes(selected) ? selected : null;
    if (sel && !editingText) {
      const b = bounds(sel), pad = 4 * unit;
      c.save();
      c.setLineDash([5 * unit, 4 * unit]);
      c.strokeStyle = "#22d3ee";
      c.lineWidth = unit;
      c.strokeRect(b.x - pad, b.y - pad, b.w + pad * 2, b.h + pad * 2);
      c.restore();
    }
  }

  function render() {
    if (mode !== "edit") return;
    if (canvas.width !== base.width || canvas.height !== base.height) {
      canvas.width = base.width;
      canvas.height = base.height;
      layout();
    }
    drawScene(ctx, true);
    $("infoSize").textContent = `${Math.round(base.width / unit)}×${Math.round(base.height / unit)}pt`;
    refreshButtons();
  }

  function layout() {
    if (!base) return;
    const availW = view.clientWidth - 48, availH = view.clientHeight - 48;
    const w = base.width / unit, h = base.height / unit;
    const fit = Math.min(1, availW / w, availH / h);
    canvas.style.width = w * fit + "px";
    canvas.style.height = h * fit + "px";
  }
  addEventListener("resize", () => { layout(); placeTextInput(); });

  // ---------- history ----------
  function snapshot() { return { base, annos: structuredClone(annos) }; }
  function record() { undoStack.push(snapshot()); if (undoStack.length > 80) undoStack.shift(); redoStack = []; }
  function restore(s) { base = s.base; annos = s.annos; selected = null; render(); }
  function undo() { commitText(); if (undoStack.length) { redoStack.push(snapshot()); restore(undoStack.pop()); } }
  function redo() { if (redoStack.length) { undoStack.push(snapshot()); restore(redoStack.pop()); } }

  // ---------- editor pointer ----------
  function imagePoint(e) {
    const r = canvas.getBoundingClientRect();
    return { x: (e.clientX - r.left) * canvas.width / r.width, y: (e.clientY - r.top) * canvas.height / r.height };
  }

  canvas.addEventListener("pointerdown", e => {
    if (e.button !== 0 || mode !== "edit") return;
    e.preventDefault();
    active = true;
    if (editingText) { commitText(); return; }
    canvas.setPointerCapture(e.pointerId);
    const p = imagePoint(e);
    const size = SIZES[sizeIndex];
    const line = size.line * unit;
    if (tool === "V") {
      selected = topmost(p);
      if (selected && e.altKey) { record(); selected = structuredClone(selected); annos.push(selected); drag = { kind: "move", last: p, recorded: true }; }
      else drag = selected ? { kind: "move", last: p, recorded: false } : null;
      render();
      return;
    }
    if (tool === "T") {
      const existing = topmost(p);
      if (existing && existing.kind === "text") return openText(existing);
      return openText({ kind: "text", x: p.x, y: p.y - size.font * unit * 0.6, text: "", font: size.font * unit, color, line });
    }
    if (tool === "N") {
      record();
      const n = annos.filter(a => a.kind === "counter").reduce((m, a) => Math.max(m, a.n), 0) + 1;
      annos.push({ kind: "counter", x: p.x, y: p.y, r: size.badge * unit, n, color, line });
      render();
      return;
    }
    if (tool === "C") {
      crop = { x: p.x, y: p.y, w: 0, h: 0 };
      drag = { kind: "crop", start: p };
      setStatus("Crop", "Return applies the crop, Esc cancels.");
      return;
    }
    const kind = KIND[tool];
    const a = kind === "arrow" ? { kind, x1: p.x, y1: p.y, x2: p.x, y2: p.y }
      : (kind === "pencil" || kind === "highlight") ? { kind, pts: [[p.x, p.y]] }
      : { kind, x: p.x, y: p.y, w: 0, h: 0 };
    Object.assign(a, { color: kind === "highlight" && color === "#ef4444" ? "#facc15" : color, line });
    record();
    annos.push(a);
    selected = null;
    drag = { kind: "draw", anno: a, start: p };
  });

  canvas.addEventListener("pointermove", e => {
    if (mode !== "edit") return;
    const p = imagePoint(e);
    hover = p;
    const hex = hexAt(base, p.x, p.y);
    $("infoHex").textContent = `${hex} · ${t("Tab to copy")}`;
    canvas.style.cursor = tool === "V" ? (topmost(p) ? "move" : "default") : tool === "T" ? "text" : "crosshair";
    if (!drag) return;
    if (drag.kind === "move") {
      if (!drag.recorded) { record(); drag.recorded = true; }
      translate(selected, p.x - drag.last.x, p.y - drag.last.y);
      drag.last = p;
    } else if (drag.kind === "crop") {
      const s = drag.start;
      crop = { x: s.x, y: s.y, w: Math.max(-s.x, Math.min(base.width - s.x, p.x - s.x)), h: Math.max(-s.y, Math.min(base.height - s.y, p.y - s.y)) };
    } else {
      const a = drag.anno;
      let dx = p.x - drag.start.x, dy = p.y - drag.start.y;
      if (a.kind === "arrow") {
        if (e.shiftKey) {
          const ang = Math.round(Math.atan2(dy, dx) / (Math.PI / 4)) * (Math.PI / 4), len = Math.hypot(dx, dy);
          dx = Math.cos(ang) * len; dy = Math.sin(ang) * len;
        }
        a.x2 = drag.start.x + dx; a.y2 = drag.start.y + dy;
      } else if (a.pts) {
        a.pts.push([p.x, p.y]);
      } else {
        if (e.shiftKey && (a.kind === "rect" || a.kind === "oval")) {
          const m = Math.max(Math.abs(dx), Math.abs(dy));
          dx = Math.sign(dx || 1) * m; dy = Math.sign(dy || 1) * m;
        }
        a.w = dx; a.h = dy;
      }
    }
    render();
  });

  canvas.addEventListener("pointerup", () => {
    if (!drag) return;
    if (drag.kind === "draw") {
      const a = drag.anno, b = bounds(a);
      const tiny = a.pts ? a.pts.length < 2 : (b.w < 4 * unit && b.h < 4 * unit);
      if (tiny) { annos.pop(); undoStack.pop(); }
    }
    if (drag.kind === "crop") {
      const r = norm(crop.x, crop.y, crop.w, crop.h);
      if (r.w < 8 || r.h < 8) { crop = null; pickTool("C"); }
    }
    drag = null;
    render();
  });

  function applyCrop() {
    if (!crop) return;
    const r = norm(crop.x, crop.y, crop.w, crop.h);
    record();
    base = copyCanvas(base, r.x, r.y, r.w, r.h);
    annos.forEach(a => translate(a, -r.x, -r.y));
    crop = null;
    layout();
    pickTool("V");
    render();
    showToast(t("✓ Cropped"));
  }

  // ---------- text ----------
  function openText(anno) {
    editingText = { anno, isNew: !annos.includes(anno), before: anno.text };
    textInput.value = anno.text;
    textInput.style.color = anno.color;
    textInput.style.display = "block";
    placeTextInput();
    render();
    textInput.focus();
    textInput.select();
  }

  function placeTextInput() {
    if (!editingText) return;
    const a = editingText.anno, r = canvas.getBoundingClientRect(), v = editor.getBoundingClientRect();
    const k = r.width / canvas.width;
    textInput.style.left = r.left - v.left + a.x * k + "px";
    textInput.style.top = r.top - v.top + a.y * k + "px";
    textInput.style.fontSize = a.font * k + "px";
    textInput.style.webkitTextStroke = "";
    autosize();
  }

  function autosize() {
    textInput.style.height = "auto";
    textInput.style.width = "auto";
    const lines = textInput.value.split("\n");
    textInput.rows = lines.length;
    textInput.style.width = Math.max(60, Math.max(...lines.map(l => l.length)) * parseFloat(textInput.style.fontSize) * 0.62 + 24) + "px";
  }

  function commitText(cancel) {
    if (!editingText) return;
    const { anno, isNew, before } = editingText;
    const text = textInput.value.replace(/\s+$/, "");
    editingText = null;
    textInput.style.display = "none";
    if (!cancel && text) {
      if (text !== before) {
        record();
        anno.text = text;
        if (isNew) annos.push(anno);
      }
      selected = anno;
    } else if (!isNew && !cancel && !text) {
      record();
      annos = annos.filter(a => a !== anno);
    }
    render();
  }

  textInput.addEventListener("input", autosize);
  textInput.addEventListener("keydown", e => {
    e.stopPropagation();
    if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); commitText(); }
    if (e.key === "Escape") { e.preventDefault(); commitText(true); }
  });
  textInput.addEventListener("blur", () => setTimeout(() => commitText(), 0));

  // ---------- toolbar ----------
  const toolButtons = [...document.querySelectorAll("[data-tool]")];
  function pickTool(k) {
    commitText();
    if (k !== "C") crop = null;
    tool = k;
    toolButtons.forEach(b => b.classList.toggle("on", b.dataset.tool === k));
    if (mode === "edit") setStatus(TOOLS[k][0], TOOLS[k][1]);
    if (k !== "V") selected = null;
    if (mode === "edit") render();
  }
  toolButtons.forEach(b => b.addEventListener("click", () => {
    if (mode === "capture") openImage(sampler, 2);
    pickTool(b.dataset.tool);
  }));

  const pop = $("pop"), palette = $("palette"), swatch = $("swatch");
  COLORS.forEach(c => {
    const b = document.createElement("button");
    b.style.background = c;
    b.title = c;
    b.addEventListener("click", ev => { ev.stopPropagation(); setColor(c); palette.classList.remove("open"); });
    pop.appendChild(b);
  });
  function setColor(c) {
    color = c;
    swatch.style.background = c;
    [...pop.children].forEach(b => b.classList.toggle("on", b.title === c));
    if (selected && annos.includes(selected)) { record(); selected.color = c; render(); }
  }
  swatch.addEventListener("click", ev => { ev.stopPropagation(); palette.classList.toggle("open"); });
  document.addEventListener("click", () => palette.classList.remove("open"));
  setColor(color);

  const sizeButtons = [...document.querySelectorAll("[data-size]")];
  sizeButtons.forEach(b => b.addEventListener("click", () => {
    sizeIndex = Number(b.dataset.size);
    sizeButtons.forEach(x => x.classList.toggle("on", x === b));
    if (selected && annos.includes(selected)) {
      record();
      const s = SIZES[sizeIndex];
      selected.line = s.line * unit;
      if (selected.kind === "text") selected.font = s.font * unit;
      if (selected.kind === "counter") selected.r = s.badge * unit;
      render();
    }
  }));

  const act = name => document.querySelector(`[data-act="${name}"]`);
  function refreshButtons() {
    const editing = mode === "edit";
    act("copy").disabled = act("save").disabled = !editing;
    act("undo").disabled = !editing || !undoStack.length;
    act("redo").disabled = !editing || !redoStack.length;
  }

  function exportBlob() {
    commitText();
    const out = document.createElement("canvas");
    out.width = base.width;
    out.height = base.height;
    const saved = { crop, selected };
    crop = null;
    drawScene(out.getContext("2d"), false);
    crop = saved.crop;
    return new Promise(resolve => out.toBlob(resolve, "image/png"));
  }

  async function copyImage() {
    if (mode !== "edit") return;
    try {
      const blob = await exportBlob();
      await navigator.clipboard.write([new ClipboardItem({ "image/png": blob })]);
      showToast(t("✓ Image copied to clipboard"));
    } catch {
      showToast(t("Your browser blocked the copy — try Download"));
    }
  }

  async function saveImage() {
    if (mode !== "edit") return;
    const blob = await exportBlob();
    const a = document.createElement("a");
    const stamp = new Date().toISOString().slice(0, 19).replace(/[-:T]/g, "");
    a.href = URL.createObjectURL(blob);
    a.download = `Amazshot-${stamp}.png`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
    showToast(t("✓ Saved PNG"));
  }

  act("copy").addEventListener("click", copyImage);
  act("save").addEventListener("click", saveImage);
  act("undo").addEventListener("click", undo);
  act("redo").addEventListener("click", redo);
  act("recapture").addEventListener("click", enterCapture);
  $("useWhole").addEventListener("click", () => { openImage(sampler, 2); app.scrollIntoView({ behavior: "smooth", block: "center" }); });

  // ---------- your own image ----------
  function loadFile(file) {
    if (!file || !file.type.startsWith("image/")) return;
    const img = new Image();
    img.onload = () => {
      openImage(img, Math.max(1, Math.round(img.naturalWidth / 1400)));
      URL.revokeObjectURL(img.src);
      showToast(t("✓ Opened your image — it stays in this tab"));
    };
    img.src = URL.createObjectURL(file);
  }
  $("fileInput").addEventListener("change", e => loadFile(e.target.files[0]));
  document.addEventListener("paste", e => {
    const item = [...(e.clipboardData?.items || [])].find(i => i.type.startsWith("image/"));
    if (item) { e.preventDefault(); loadFile(item.getAsFile()); app.scrollIntoView({ behavior: "smooth", block: "center" }); }
  });
  app.addEventListener("dragover", e => { e.preventDefault(); app.classList.add("drop-on"); });
  app.addEventListener("dragleave", () => app.classList.remove("drop-on"));
  app.addEventListener("drop", e => { e.preventDefault(); app.classList.remove("drop-on"); loadFile(e.dataTransfer.files[0]); });

  // ---------- keyboard ----------
  document.addEventListener("pointerdown", e => { active = app.contains(e.target); }, true);
  new IntersectionObserver(([entry]) => { if (!entry.isIntersecting) active = false; }, { threshold: 0.3 }).observe(app);

  document.addEventListener("keydown", e => {
    if (!active || editingText || e.target.matches("input, textarea")) return;
    const cmd = e.metaKey || e.ctrlKey;
    const key = e.key.length === 1 ? e.key.toUpperCase() : e.key;
    if (mode === "capture") {
      if (key === "Enter") { e.preventDefault(); openImage(sampler, 2); }
      return;
    }
    if (cmd && key === "Z") { e.preventDefault(); e.shiftKey ? redo() : undo(); return; }
    if (cmd && key === "C") { e.preventDefault(); copyImage(); return; }
    if (cmd && key === "S") { e.preventDefault(); saveImage(); return; }
    if (cmd) return;
    if (key === " ") { e.preventDefault(); return; }
    if (TOOLS[key]) { e.preventDefault(); pickTool(key); return; }
    if (key === "Enter" && crop) { e.preventDefault(); applyCrop(); return; }
    if (key === "Escape") {
      e.preventDefault();
      if (crop) { crop = null; render(); } else if (selected) { selected = null; render(); } else enterCapture();
      return;
    }
    if (key === "Tab" && hover) {
      e.preventDefault();
      const hex = hexAt(base, hover.x, hover.y);
      navigator.clipboard.writeText(hex).then(() => showToast(`${t("✓ Copied")} ${hex}`));
      return;
    }
    if ((key === "Backspace" || key === "Delete") && selected) {
      e.preventDefault();
      record();
      annos = annos.filter(a => a !== selected);
      selected = null;
      render();
      return;
    }
    const nudge = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[key];
    if (nudge && selected) {
      e.preventDefault();
      record();
      const step = (e.shiftKey ? 10 : 1) * unit;
      translate(selected, nudge[0] * step, nudge[1] * step);
      render();
    }
  });

  pickTool("A");
  enterCapture();
})();
