(function () {
  "use strict";

  const glyphs = window.JUXU_GLYPHS || [];
  const showcase = window.JUXU_SHOWCASE || [];
  const sentences = window.JUXU_SENTENCES || [];
  const reducedMotion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  /* ========================================================================
     1. HERO AMBIENT GLYPH & CODE BACKDROP (STRICTLY SCOPED TO HERO)
     ======================================================================== */

  const fieldEl = document.getElementById("ambient-field");
  const readoutCharEl = document.getElementById("readout-char");
  const readoutCodesEl = document.getElementById("readout-codes");
  const modeButtons = document.querySelectorAll(".mode-tab");

  let currentMode = "mixed";
  let pinnedIndex = -1;
  let cellEls = [];

  function formatBackdropCode(item, idx, mode) {
    if (mode === "wubi86") return item.wb86;
    if (mode === "cangjie5") return item.cj5 + " " + item.cj5_roots;
    if (mode === "pinyin") return item.py;
    // Mixed: rhythmic alternating Wubi 86 letter codes & Cangjie 5 letters + roots
    const col = idx % 12;
    const row = Math.floor(idx / 12);
    if ((row + col) % 2 === 0) {
      return item.wb86;
    }
    return item.cj5 + " " + item.cj5_roots;
  }

  function renderReadout(item) {
    if (!item || !readoutCharEl || !readoutCodesEl) return;
    readoutCharEl.textContent = item.ch;
    readoutCodesEl.innerHTML =
      "<span>五笔86 <code>" + item.wb86 + "</code></span>" +
      "<span class=\"ledger__sep\">/</span>" +
      "<span>五笔98 <code>" + item.wb98 + "</code></span>" +
      "<span class=\"ledger__sep\">/</span>" +
      "<span>仓颉五代 <code>" + item.cj5 + "</code> " + item.cj5_roots + "</span>" +
      "<span class=\"ledger__sep\">/</span>" +
      "<span>小鹤音形 <code>" + item.flypy + "</code></span>" +
      "<span class=\"ledger__sep\">/</span>" +
      "<span>拼音 <code>" + item.py + "</code></span>";
  }

  function computeGridShape() {
    const w = window.innerWidth;
    if (w <= 640) return { cols: 5, rows: 5 };
    if (w <= 1024) return { cols: 8, rows: 6 };
    return { cols: 12, rows: 6 };
  }

  // Quiet breathing zone directly behind foreground copy (flat tonal modulation, zero gradients/boxes)
  function isQuietCell(idx, cols, rows) {
    const r = Math.floor(idx / cols);
    const c = idx % cols;
    if (cols === 12) {
      // Desktop: hero text sits on left-middle rows 1..4, cols 0..5
      return r >= 1 && r <= 4 && c >= 0 && c <= 5;
    }
    if (cols === 8) {
      return r >= 1 && r <= 4 && c >= 0 && c <= 4;
    }
    // Mobile: central editorial clearing
    return r >= 1 && r <= 4 && c >= 0 && c <= 3;
  }

  function buildAmbientField() {
    if (!fieldEl || !glyphs.length) return;
    const { cols, rows } = computeGridShape();
    const total = Math.min(cols * rows, glyphs.length);

    fieldEl.innerHTML = "";
    cellEls = [];

    const frag = document.createDocumentFragment();
    for (let i = 0; i < total; i++) {
      const item = glyphs[i];
      const cell = document.createElement("div");
      cell.className = "glyph-cell" + (isQuietCell(i, cols, rows) ? " glyph-cell--quiet" : "");
      if (i === pinnedIndex) cell.classList.add("is-pinned");
      cell.dataset.idx = String(i);

      const chEl = document.createElement("span");
      chEl.className = "glyph-cell__char";
      chEl.textContent = item.ch;

      const codeEl = document.createElement("span");
      codeEl.className = "glyph-cell__code";
      codeEl.textContent = formatBackdropCode(item, i, currentMode);

      cell.appendChild(chEl);
      cell.appendChild(codeEl);

      cell.addEventListener("mouseenter", function () {
        renderReadout(item);
      });

      cell.addEventListener("click", function () {
        if (pinnedIndex === i) {
          pinnedIndex = -1;
          cell.classList.remove("is-pinned");
        } else {
          if (pinnedIndex >= 0 && cellEls[pinnedIndex]) {
            cellEls[pinnedIndex].classList.remove("is-pinned");
          }
          pinnedIndex = i;
          cell.classList.add("is-pinned");
          renderReadout(item);
        }
      });

      cellEls.push(cell);
      frag.appendChild(cell);
    }

    fieldEl.appendChild(frag);
  }

  function updateBackdropCodes() {
    for (let i = 0; i < cellEls.length; i++) {
      const codeEl = cellEls[i].querySelector(".glyph-cell__code");
      if (codeEl && glyphs[i]) {
        codeEl.textContent = formatBackdropCode(glyphs[i], i, currentMode);
      }
    }
  }

  modeButtons.forEach(function (btn) {
    btn.addEventListener("click", function () {
      const next = btn.dataset.mode;
      if (!next || next === currentMode) return;
      currentMode = next;
      modeButtons.forEach(function (b) {
        const active = b.dataset.mode === currentMode;
        b.classList.toggle("is-active", active);
        b.setAttribute("aria-selected", active ? "true" : "false");
      });
      updateBackdropCodes();
    });
  });

  if (fieldEl) {
    buildAmbientField();
    if (glyphs[0]) renderReadout(glyphs[0]);
    let resizeTimer = null;
    let lastCols = computeGridShape().cols;
    window.addEventListener("resize", function () {
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(function () {
        const nowCols = computeGridShape().cols;
        if (nowCols !== lastCols) {
          lastCols = nowCols;
          pinnedIndex = -1;
          buildAmbientField();
        }
      }, 160);
    });
  }

  /* ========================================================================
     2. LIVE WHOLE-SENTENCE TYPING & CONTEXT DECODING ANIMATION
     ======================================================================== */

  const stageTagEl = document.getElementById("stage-tag");
  const stageContextEl = document.getElementById("stage-context");
  const stageStreamEl = document.getElementById("stage-stream");
  const stageOutputEl = document.getElementById("stage-output");
  const stageCandsEl = document.getElementById("stage-candidates");
  const stageMetricEl = document.getElementById("stage-metric");
  const sentenceTabs = document.querySelectorAll("[data-sentence]");

  let activeSentenceIdx = 0;
  let stageTimer = null;
  let stageRunToken = 0;

  function setSentenceTabState(idx) {
    sentenceTabs.forEach(function (t) {
      const on = Number(t.dataset.sentence) === idx;
      t.classList.toggle("is-active", on);
      t.setAttribute("aria-selected", on ? "true" : "false");
    });
  }

  function renderCandidates(s, progressText) {
    if (!stageCandsEl) return;
    const primary = progressText || s.alt1;
    stageCandsEl.innerHTML =
      "<span class=\"cand-item cand-item--primary\"><span class=\"cand-item__idx\">1</span><span>" + primary + "</span></span>" +
      "<span class=\"cand-item\"><span class=\"cand-item__idx\">2</span><span>" + s.alt2 + "</span></span>" +
      "<span class=\"cand-item\"><span class=\"cand-item__idx\">3</span><span>" + s.alt3 + "</span></span>";
  }

  function renderCompletedSentence(idx) {
    const s = sentences[idx];
    if (!s || !stageOutputEl || !stageStreamEl) return;

    stageTagEl.textContent = s.tag;
    stageContextEl.textContent = s.context;
    stageMetricEl.textContent = s.metric;

    // Stream
    stageStreamEl.innerHTML = "";
    s.tokens.forEach(function (tk) {
      if (tk.space) return;
      const sp = document.createElement("span");
      sp.className = "stage__code-chunk";
      sp.textContent = tk.code;
      stageStreamEl.appendChild(sp);
    });
    const caret = document.createElement("span");
    caret.className = "stage__caret";
    stageStreamEl.appendChild(caret);

    // Output
    stageOutputEl.innerHTML = "";
    s.tokens.forEach(function (tk) {
      const wrap = document.createElement("span");
      wrap.className = "stage-token is-visible" + (tk.space ? " stage-token--space" : "") + (tk.en ? " stage-token--en" : "");
      if (!tk.space) {
        wrap.innerHTML =
          "<span class=\"stage-token__glyph\">" + tk.ch + "</span>" +
          "<span class=\"stage-token__sub\">" + tk.sub + "</span>";
      }
      stageOutputEl.appendChild(wrap);
    });

    renderCandidates(s, s.alt1);
  }

  function playSentence(idx, autoAdvance) {
    const s = sentences[idx];
    if (!s || !stageOutputEl || !stageStreamEl) return;

    clearTimeout(stageTimer);
    stageRunToken += 1;
    const runId = stageRunToken;
    activeSentenceIdx = idx;
    setSentenceTabState(idx);

    if (reducedMotion) {
      renderCompletedSentence(idx);
      return;
    }

    stageTagEl.textContent = s.tag;
    stageContextEl.textContent = s.context;
    stageMetricEl.textContent = s.metric;
    stageStreamEl.innerHTML = "";
    stageOutputEl.innerHTML = "";

    const caret = document.createElement("span");
    caret.className = "stage__caret";
    stageStreamEl.appendChild(caret);

    // Build step sequence: type each token's letters, then commit crisp Songti character
    let tIndex = 0;
    let charPos = 0;
    let activeChunk = null;
    let activeGhost = null;
    let committedText = "";

    renderCandidates(s, s.alt1);

    function step() {
      if (runId !== stageRunToken) return;

      if (tIndex >= s.tokens.length) {
        renderCandidates(s, s.alt1);
        if (autoAdvance) {
          stageTimer = setTimeout(function () {
            if (runId !== stageRunToken) return;
            playSentence((idx + 1) % sentences.length, true);
          }, 4200);
        }
        return;
      }

      const tk = s.tokens[tIndex];

      if (tk.space) {
        const spEl = document.createElement("span");
        spEl.className = "stage-token stage-token--space is-visible";
        stageOutputEl.appendChild(spEl);
        committedText += " ";
        tIndex += 1;
        charPos = 0;
        stageTimer = setTimeout(step, 55);
        return;
      }

      if (charPos === 0) {
        activeChunk = document.createElement("span");
        activeChunk.className = "stage__code-chunk is-active";
        stageStreamEl.insertBefore(activeChunk, caret);

        activeGhost = document.createElement("span");
        activeGhost.className = "stage-token is-visible is-composing" + (tk.en ? " stage-token--en" : "");
        activeGhost.innerHTML = "<span class=\"stage-token__glyph\"></span><span class=\"stage-token__sub\"></span>";
        stageOutputEl.appendChild(activeGhost);
      }

      charPos += 1;
      const partial = tk.code.slice(0, charPos);
      activeChunk.textContent = partial;
      activeGhost.querySelector(".stage-token__glyph").textContent = partial;

      if (charPos < tk.code.length) {
        stageTimer = setTimeout(step, tk.en ? 65 : 85);
      } else {
        // Resolve code into crisp Songti glyph
        stageTimer = setTimeout(function () {
          if (runId !== stageRunToken) return;
          activeChunk.classList.remove("is-active");
          activeGhost.classList.remove("is-composing");
          activeGhost.classList.remove("is-visible");
          activeGhost.querySelector(".stage-token__glyph").textContent = tk.ch;
          activeGhost.querySelector(".stage-token__sub").textContent = tk.sub;
          // Trigger smooth crisp settle
          void activeGhost.offsetWidth;
          activeGhost.classList.add("is-visible");

          committedText += tk.ch;
          renderCandidates(s, committedText);

          tIndex += 1;
          charPos = 0;
          stageTimer = setTimeout(step, 120);
        }, 95);
      }
    }

    // Start immediately with first token visible so first paint is never empty
    step();
  }

  sentenceTabs.forEach(function (tab) {
    tab.addEventListener("click", function () {
      const idx = Number(tab.dataset.sentence);
      if (!Number.isNaN(idx)) {
        playSentence(idx, true);
      }
    });
  });

  if (sentences.length && stageOutputEl) {
    // Render completed initial state immediately, then begin subtle loop once visible
    renderCompletedSentence(0);
    if (!reducedMotion && "IntersectionObserver" in window) {
      let started = false;
      const obs = new IntersectionObserver(
        function (entries) {
          entries.forEach(function (e) {
            if (e.isIntersecting && !started) {
              started = true;
              obs.disconnect();
              stageTimer = setTimeout(function () {
                playSentence(0, true);
              }, 1400);
            }
          });
        },
        { threshold: 0.25 }
      );
      obs.observe(stageOutputEl);
    }
  }

  /* ========================================================================
     3. INTERACTIVE 9-SCHEME SINGLE-CHARACTER COMPARATOR (WITH CODE MORPH)
     ======================================================================== */

  const pickerEl = document.getElementById("comparator-picker");
  const compGlyphEl = document.getElementById("comp-glyph");
  const compPyEl = document.getElementById("comp-py");
  const compGridEl = document.getElementById("comp-grid");

  let activeShowcaseIdx = 0;
  let morphTimer = null;

  function schemeRowsFor(item) {
    return [
      { label: "全拼", val: item.py, roots: "" },
      { label: "小鹤双拼", val: item.sp, roots: "" },
      { label: "小鹤音形", val: item.flypy, roots: "" },
      { label: "五笔 86", val: item.wb86, roots: item.wb86_short !== item.wb86 ? "简 " + item.wb86_short : "" },
      { label: "五笔 98", val: item.wb98, roots: "" },
      { label: "新世纪（06）五笔", val: item.wb06, roots: "" },
      { label: "仓颉三代", val: item.cj3, roots: "" },
      { label: "仓颉五代", val: item.cj5, roots: item.cj5_roots },
      { label: "仓颉六代", val: item.cj6, roots: "" }
    ];
  }

  function renderComparator(idx, animate) {
    const item = showcase[idx];
    if (!item || !compGridEl || !compGlyphEl || !compPyEl) return;
    activeShowcaseIdx = idx;

    if (pickerEl) {
      pickerEl.querySelectorAll(".char-pick").forEach(function (b, i) {
        const on = i === idx;
        b.classList.toggle("is-active", on);
        b.setAttribute("aria-selected", on ? "true" : "false");
      });
    }

    const rows = schemeRowsFor(item);

    if (!animate || reducedMotion || !compGridEl.children.length) {
      compGlyphEl.textContent = item.ch;
      compPyEl.textContent = item.py;
      compGridEl.innerHTML = rows
        .map(function (r) {
          return (
            "<div class=\"comp-cell\">" +
            "<dt class=\"comp-cell__label\">" + r.label + "</dt>" +
            "<dd class=\"comp-cell__val\"><span class=\"comp-cell__code\">" + r.val + "</span>" +
            (r.roots ? "<span class=\"comp-cell__roots\">" + r.roots + "</span>" : "") +
            "</dd></div>"
          );
        })
        .join("");
      return;
    }

    // Crisp restrained decode transition (160ms)
    clearTimeout(morphTimer);
    compGlyphEl.classList.add("is-switching");
    const cells = compGridEl.querySelectorAll(".comp-cell");
    const alphabet = "abcdefghijklmnopqrstuvwxyz";

    let frame = 0;
    const totalFrames = 4;

    function tick() {
      frame += 1;
      if (frame < totalFrames) {
        rows.forEach(function (r, i) {
          const codeSpan = cells[i] && cells[i].querySelector(".comp-cell__code");
          if (!codeSpan) return;
          if (i === 0) return; // keep accented pinyin clean
          let scrambled = "";
          for (let k = 0; k < r.val.length; k++) {
            scrambled += k < frame ? r.val[k] : alphabet[(i * 7 + k * 5 + frame * 3) % alphabet.length];
          }
          codeSpan.textContent = scrambled;
        });
        morphTimer = setTimeout(tick, 38);
      } else {
        compGlyphEl.textContent = item.ch;
        compPyEl.textContent = item.py;
        compGlyphEl.classList.remove("is-switching");
        rows.forEach(function (r, i) {
          const dd = cells[i] && cells[i].querySelector(".comp-cell__val");
          if (!dd) return;
          dd.innerHTML =
            "<span class=\"comp-cell__code\">" + r.val + "</span>" +
            (r.roots ? "<span class=\"comp-cell__roots\">" + r.roots + "</span>" : "");
        });
      }
    }

    morphTimer = setTimeout(tick, 35);
  }

  if (pickerEl && showcase.length) {
    showcase.forEach(function (item, idx) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "char-pick" + (idx === 0 ? " is-active" : "");
      btn.setAttribute("role", "tab");
      btn.setAttribute("aria-selected", idx === 0 ? "true" : "false");
      btn.textContent = item.ch;
      btn.addEventListener("click", function () {
        if (idx !== activeShowcaseIdx) {
          renderComparator(idx, true);
        }
      });
      pickerEl.appendChild(btn);
    });
    renderComparator(0, false);
  }

  /* ========================================================================
     4. SCROLL-TRIGGERED EDITORIAL CHARACTER REVEAL & HAIRLINE DRAW
     ======================================================================== */

  if (!reducedMotion && "IntersectionObserver" in window) {
    const lines = document.querySelectorAll("[data-draw-line]");
    const lineObs = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (e) {
          if (e.isIntersecting) {
            e.target.classList.add("is-drawn");
            lineObs.unobserve(e.target);
          }
        });
      },
      { threshold: 0.1 }
    );

    lines.forEach(function (ln) {
      const rect = ln.getBoundingClientRect();
      if (rect.top > window.innerHeight * 0.96) {
        ln.classList.add("will-draw");
        lineObs.observe(ln);
      }
    });

    const revealEls = document.querySelectorAll("[data-reveal-chars]");
    const charObs = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (e) {
          if (e.isIntersecting) {
            const units = e.target.querySelectorAll(".char-unit");
            units.forEach(function (u, i) {
              u.style.transitionDelay = Math.min(i * 22, 320) + "ms";
              u.classList.remove("is-pre");
              u.classList.add("is-in");
            });
            charObs.unobserve(e.target);
          }
        });
      },
      { threshold: 0.12 }
    );

    revealEls.forEach(function (el) {
      const rect = el.getBoundingClientRect();
      // Only animate headings below initial fold so above-fold never flickers
      if (rect.top <= window.innerHeight * 0.96) return;

      const nodes = Array.from(el.childNodes);
      const frag = document.createDocumentFragment();
      nodes.forEach(function (node) {
        if (node.nodeType === Node.TEXT_NODE) {
          const chars = Array.from(node.textContent || "");
          chars.forEach(function (c) {
            if (c === "\n" || c === " ") {
              frag.appendChild(document.createTextNode(c));
            } else {
              const span = document.createElement("span");
              span.className = "char-unit is-pre";
              span.textContent = c;
              frag.appendChild(span);
            }
          });
        } else {
          frag.appendChild(node.cloneNode(true));
        }
      });
      el.innerHTML = "";
      el.appendChild(frag);
      charObs.observe(el);
    });
  }

  /* ========================================================================
     5. ONE-CLICK CLIPBOARD COPY
     ======================================================================== */

  document.querySelectorAll("[data-copy-target]").forEach(function (btn) {
    const defaultLabel = btn.textContent;
    btn.addEventListener("click", function () {
      const targetId = btn.getAttribute("data-copy-target");
      const targetEl = targetId && document.getElementById(targetId);
      if (!targetEl) return;
      const text = targetEl.textContent.trim();

      function markDone() {
        btn.textContent = "已复制 ✓";
        btn.classList.add("is-copied");
        setTimeout(function () {
          btn.textContent = defaultLabel;
          btn.classList.remove("is-copied");
        }, 1800);
      }

      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(markDone).catch(function () {
          fallbackCopy(text, markDone);
        });
      } else {
        fallbackCopy(text, markDone);
      }
    });
  });

  function fallbackCopy(text, onSuccess) {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand("copy");
      onSuccess();
    } catch (_) {
      // ignore
    }
    document.body.removeChild(ta);
  }
})();
