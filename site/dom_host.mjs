// Minimal zero-dependency browser DOM & Web API bridge for `sidra-lang/html.sdr`.
// All HTML ASTs, VDOM diffing, event routing, and Islands/MVU state run in pure Sidra.

const SVG_NS = "http://www.w3.org/2000/svg";
const enc = new TextEncoder();

export function installDomHost(win = globalThis) {
  const doc = win.document;
  const nodes = [null];
  const nodeIds = new WeakMap();
  const freeIds = [];
  const listeners = new Map();
  const observers = new Map();
  let nextLid = 1;
  let nextOid = 1;

  const reg = (el) => {
    if (!el) return 0n;
    const existing = nodeIds.get(el);
    if (existing !== undefined) return BigInt(existing);
    const id = freeIds.length ? freeIds.pop() : nodes.length;
    nodes[id] = el;
    nodeIds.set(el, id);
    return BigInt(id);
  };
  const get = (id) => nodes[Number(id)] || null;

  const host = {
    byId(id) { return reg(doc.getElementById(id)); },
    query(sel) { return reg(doc.querySelector(sel)); },
    queryIn(pid, sel) { const p = get(pid); return p ? reg(p.querySelector(sel)) : 0n; },
    queryAllCount(sel) { return BigInt(doc.querySelectorAll(sel).length); },
    queryAllAt(sel, idx) { return reg(doc.querySelectorAll(sel)[Number(idx)] || null); },
    createEl(tag) { return reg(doc.createElement(tag)); },
    createSvgEl(tag) { return reg(doc.createElementNS(SVG_NS, tag)); },
    createText(s) { return reg(doc.createTextNode(s)); },
    release(id) {
      const idx = Number(id);
      const el = nodes[idx];
      if (el) { nodeIds.delete(el); nodes[idx] = null; freeIds.push(idx); }
    },
    setText(id, s) { const n = get(id); if (n) n.textContent = s; },
    getText(id) { const n = get(id); return n ? (n.textContent || "") : ""; },
    setHtml(id, html) { const n = get(id); if (n) n.innerHTML = html; },
    setAttr(id, k, v) {
      const n = get(id);
      if (!n) return;
      if (k === "value" && "value" in n) n.value = v;
      n.setAttribute(k, v);
    },
    getAttr(id, k) { const n = get(id); return (n && n.getAttribute(k)) || ""; },
    removeAttr(id, k) { const n = get(id); if (n) n.removeAttribute(k); },
    setBoolAttr(id, k, on) {
      const n = get(id);
      if (!n) return;
      if (k === "checked" || k === "disabled" || k === "selected") n[k] = !!on;
      if (on) n.setAttribute(k, ""); else n.removeAttribute(k);
    },
    addClass(id, c) { const n = get(id); if (n && c) n.classList.add(c); },
    removeClass(id, c) { const n = get(id); if (n && c) n.classList.remove(c); },
    setStyle(id, k, v) { const n = get(id); if (n && n.style) n.style[k] = v; },
    forceReflow(id) { const n = get(id); if (n) void n.offsetWidth; },
    appendChild(pid, cid) { const p = get(pid), c = get(cid); if (p && c) p.appendChild(c); },
    insertBefore(pid, cid, rid) { const p = get(pid), c = get(cid), r = get(rid); if (p && c) p.insertBefore(c, r); },
    replaceChild(pid, nid, oid) { const p = get(pid), n = get(nid), o = get(oid); if (p && n && o) p.replaceChild(n, o); },
    removeChild(pid, cid) { const p = get(pid), c = get(cid); if (p && c && c.parentNode === p) p.removeChild(c); },
    clearChildren(pid) { const p = get(pid); if (p) p.textContent = ""; },
    on(id, ev, cb) {
      const n = get(id);
      if (!n) return 0n;
      const fn = (e) => {
        const t = e && e.target;
        cb(
          enc.encode(ev),
          enc.encode(e && typeof e.key === "string" ? e.key : ""),
          enc.encode(t && typeof t.value === "string" ? t.value : ""),
          !!(t && t.checked)
        );
      };
      n.addEventListener(ev, fn);
      const lid = nextLid++;
      listeners.set(lid, [n, ev, fn]);
      return BigInt(lid);
    },
    off(lid) {
      const rec = listeners.get(Number(lid));
      if (!rec) return;
      rec[0].removeEventListener(rec[1], rec[2]);
      listeners.delete(Number(lid));
    },
    setTimeout(ms, cb) { return BigInt(win.setTimeout(() => cb(), Number(ms))); },
    clearTimeout(tid) { win.clearTimeout(Number(tid)); },
    raf(cb) { return BigInt(win.requestAnimationFrame((ts) => cb(ts))); },
    cancelRaf(rid) { win.cancelAnimationFrame(Number(rid)); },
    reducedMotion() { return !!(win.matchMedia && win.matchMedia("(prefers-reduced-motion: reduce)").matches); },
    winWidth() { return BigInt(win.innerWidth || 0); },
    winHeight() { return BigInt(win.innerHeight || 0); },
    rectTop(id) { const n = get(id); return n && n.getBoundingClientRect ? n.getBoundingClientRect().top : 0.0; },
    onResize(cb) {
      const fn = () => cb();
      win.addEventListener("resize", fn);
      const lid = nextLid++;
      listeners.set(lid, [win, "resize", fn]);
      return BigInt(lid);
    },
    observeIntersect(id, threshold, once, cb) {
      const n = get(id);
      if (!n) return 0n;
      if (typeof win.IntersectionObserver !== "function") { cb(); return 0n; }
      const oid = nextOid++;
      const obs = new win.IntersectionObserver((entries) => {
        for (const e of entries) {
          if (e.isIntersecting) {
            cb();
            if (once) { obs.disconnect(); observers.delete(oid); }
            break;
          }
        }
      }, { threshold });
      obs.observe(n);
      observers.set(oid, obs);
      return BigInt(oid);
    },
    unobserve(oid) {
      const obs = observers.get(Number(oid));
      if (obs) { obs.disconnect(); observers.delete(Number(oid)); }
    },
    copyText(text, onOk, onErr) {
      const fallback = () => {
        try {
          const ta = doc.createElement("textarea");
          ta.value = text;
          ta.style.position = "fixed";
          ta.style.opacity = "0";
          doc.body.appendChild(ta);
          ta.select();
          const ok = doc.execCommand("copy");
          doc.body.removeChild(ta);
          if (ok) onOk(); else onErr();
        } catch (_) { onErr(); }
      };
      if (win.navigator && win.navigator.clipboard && win.navigator.clipboard.writeText) {
        win.navigator.clipboard.writeText(text).then(() => onOk(), fallback);
      } else fallback();
    },
  };
  win.__sidra_dom = host;
  return host;
}

if (typeof globalThis !== "undefined" && typeof globalThis.document !== "undefined") {
  installDomHost(globalThis);
}
