// Mark – Vorschau-Logik. Wird von Swift über window.Mark gesteuert und meldet sich
// über webkit.messageHandlers.mark zurück.
"use strict";

(() => {
  const post = (msg) => {
    try { window.webkit.messageHandlers.mark.postMessage(msg); } catch (_) { /* außerhalb der App */ }
  };

  const loaded = {};
  function loadScript(name) {
    if (!loaded[name]) {
      loaded[name] = new Promise((resolve, reject) => {
        const s = document.createElement("script");
        s.src = "mark://app/vendor/" + name;
        s.onload = resolve;
        s.onerror = () => reject(new Error(name + " konnte nicht geladen werden"));
        document.head.appendChild(s);
      });
    }
    return loaded[name];
  }

  const content = () => document.getElementById("content");
  const cssVar = (name) => getComputedStyle(document.documentElement).getPropertyValue("--mark-" + name).trim();

  // ---------------------------------------------------------------------------
  // Syntax-Highlighting (highlight.js, nur bei Bedarf geladen)

  // Je Codeblock das eingefärbte HTML. Begrenzt nach Zeichen, nicht nur nach Anzahl: In der
  // Vorschau einer Quelltextdatei ist jede Fassung des ganzen Dokuments ein eigener Eintrag.
  const highlightCache = new Map();
  const HIGHLIGHT_CACHE_LIMIT = 4e6;
  let highlightCacheSize = 0;

  function dropHighlight(key) {
    highlightCacheSize -= key.length + highlightCache.get(key).length;
    highlightCache.delete(key);
  }

  function rememberHighlight(key, html) {
    highlightCache.set(key, html);
    highlightCacheSize += key.length + html.length;
    // Der neueste Eintrag bleibt immer, auch wenn er allein zu groß ist.
    while (highlightCache.size > 1 && (highlightCache.size > 500 || highlightCacheSize > HIGHLIGHT_CACHE_LIMIT)) {
      dropHighlight(highlightCache.keys().next().value);
    }
  }

  // Letzte Fassung einer Quelltextdatei; ältere braucht niemand mehr.
  let sourceKey = null;

  async function highlightCode(root) {
    const blocks = root.querySelectorAll('pre > code[class*="language-"]:not(.language-mermaid)');
    if (!blocks.length) return;
    try { await loadScript("highlight.min.js"); } catch (e) { return; }
    const hljs = window.hljs;
    hljs.configure({ ignoreUnescapedHTML: true, throwUnescapedHTML: false });
    for (const el of blocks) {
      const lang = (el.className.match(/language-([\w#+.-]+)/) || [])[1];
      if (!lang || !hljs.getLanguage(lang)) continue;
      const key = lang + "\u0000" + el.textContent;
      let html = highlightCache.get(key);
      if (html === undefined) {
        html = hljs.highlight(el.textContent, { language: lang, ignoreIllegals: true }).value;
        rememberHighlight(key, html);
      }
      if (el.parentElement.classList.contains("source")) {
        if (sourceKey !== null && sourceKey !== key && highlightCache.has(sourceKey)) dropHighlight(sourceKey);
        sourceKey = key;
      }
      el.innerHTML = html;
      el.classList.add("hljs");
    }
  }

  // ---------------------------------------------------------------------------
  // Mermaid (nur geladen, wenn das Dokument ein Diagramm enthält)

  const mermaidCache = new Map();
  let mermaidThemeKey = "";
  let mermaidCounter = 0;

  function mermaidConfig() {
    const dark = document.documentElement.classList.contains("dark");
    return {
      startOnLoad: false,
      securityLevel: "strict",
      theme: "base",
      fontFamily: "-apple-system, BlinkMacSystemFont, sans-serif",
      themeVariables: {
        darkMode: dark,
        background: cssVar("background"),
        fontFamily: "-apple-system, BlinkMacSystemFont, sans-serif",
        primaryColor: cssVar("surface"),
        primaryTextColor: cssVar("text-strong"),
        primaryBorderColor: cssVar("accent"),
        secondaryColor: cssVar("accent-soft"),
        tertiaryColor: cssVar("background"),
        lineColor: cssVar("muted"),
        textColor: cssVar("text"),
        noteBkgColor: cssVar("surface"),
        noteTextColor: cssVar("text"),
        noteBorderColor: cssVar("border"),
      },
    };
  }

  async function renderMermaid(root) {
    const blocks = root.querySelectorAll("pre > code.language-mermaid");
    if (!blocks.length) return;
    await loadScript("mermaid.min.js");
    const mermaid = window.mermaid;
    const themeKey = document.documentElement.className;
    if (themeKey !== mermaidThemeKey) {
      mermaid.initialize(mermaidConfig());
      mermaidThemeKey = themeKey;
      mermaidCache.clear();
    }
    for (const code of blocks) {
      const pre = code.parentElement;
      const source = code.textContent;
      const box = document.createElement("div");
      box.className = "mermaid-diagram";
      for (const attr of ["data-sourcepos"]) {
        if (pre.hasAttribute(attr)) box.setAttribute(attr, pre.getAttribute(attr));
      }
      let svg = mermaidCache.get(source);
      if (svg === undefined) {
        try {
          const result = await mermaid.render("mark-mermaid-" + (++mermaidCounter), source);
          svg = result.svg;
        } catch (e) {
          svg = null;
          box.dataset.error = String(e && e.message ? e.message : e);
        }
        mermaidCache.set(source, svg);
        if (mermaidCache.size > 100) mermaidCache.delete(mermaidCache.keys().next().value);
      }
      if (svg) {
        box.innerHTML = svg;
      } else {
        const err = document.createElement("pre");
        err.className = "mermaid-error";
        err.textContent = "Mermaid-Fehler: " + (box.dataset.error || "Diagramm ungültig") + "\n\n" + source;
        box.appendChild(err);
      }
      if (pre.isConnected) pre.replaceWith(box);
    }
    // Von mermaid.render hinterlassene Hilfselemente entfernen.
    document.querySelectorAll('body > [id^="dmark-mermaid-"], body > [id^="mark-mermaid-"]').forEach((n) => n.remove());
  }

  // ---------------------------------------------------------------------------
  // Überschriften-IDs (GitHub-Stil) für Links wie [Text](#abschnitt)

  function addHeadingIds(root) {
    const seen = new Map();
    for (const h of root.querySelectorAll("h1, h2, h3, h4, h5, h6")) {
      if (h.id) continue;
      let slug = h.textContent.trim().toLowerCase()
        .replace(/[^\p{L}\p{N}\s_-]/gu, "")
        .replace(/\s/g, "-");
      const n = seen.get(slug) || 0;
      seen.set(slug, n + 1);
      if (n) slug += "-" + n;
      h.id = slug;
    }
  }

  // ---------------------------------------------------------------------------
  // Synchroner Bildlauf über data-sourcepos

  let anchors = null;
  let programmaticScrollUntil = 0;

  function buildAnchors() {
    const list = [];
    const scrollY = window.scrollY;
    for (const el of content().querySelectorAll("[data-sourcepos]")) {
      const m = /^(\d+):\d+-(\d+):\d+/.exec(el.getAttribute("data-sourcepos"));
      if (!m) continue;
      const rect = el.getBoundingClientRect();
      if (rect.height === 0 && rect.width === 0) continue;
      list.push({ line: +m[1], top: rect.top + scrollY, endLine: +m[2], bottom: rect.bottom + scrollY });
    }
    list.sort((a, b) => a.line - b.line || a.top - b.top);
    // Nur Anker mit wachsender Position behalten (verschachtelte Blöcke).
    const mono = [];
    for (const a of list) {
      const last = mono[mono.length - 1];
      if (last && a.line === last.line) continue;
      if (last && a.top < last.top) continue;
      mono.push(a);
    }
    const lastEl = mono[mono.length - 1];
    mono.unshift({ line: 1, top: 0 });
    // Endanker: Unterkante des letzten Blocks (ohne den Leerraum unter dem Inhalt).
    mono.push({ line: (lastEl ? lastEl.endLine : 1) + 1, top: lastEl ? lastEl.bottom : 0 });
    anchors = mono;
    return anchors;
  }

  function topOffset() { return 12; }

  function scrollToLine(line) {
    if (line <= 1) {
      programmaticScrollUntil = performance.now() + 120;
      window.scrollTo(0, 0);
      return;
    }
    const a = anchors || buildAnchors();
    if (line >= END_LINE) {
      // Editor steht am Ende: Ende des Inhalts unten zeigen.
      programmaticScrollUntil = performance.now() + 120;
      window.scrollTo(0, Math.max(0, a[a.length - 1].top - window.innerHeight + 48));
      return;
    }
    let i = 0;
    while (i < a.length - 2 && a[i + 1].line <= line) i++;
    const from = a[i], to = a[i + 1];
    const span = Math.max(1, to.line - from.line);
    const frac = Math.min(1, Math.max(0, (line - from.line) / span));
    const y = from.top + frac * (to.top - from.top) - topOffset();
    programmaticScrollUntil = performance.now() + 120;
    window.scrollTo(0, Math.max(0, y));
  }

  const END_LINE = 1e9;

  function lineAtTop() {
    const a = anchors || buildAnchors();
    if (window.scrollY > 0 && window.scrollY + window.innerHeight >= a[a.length - 1].top + 40) return END_LINE;
    const y = window.scrollY + topOffset();
    let i = 0;
    while (i < a.length - 2 && a[i + 1].top <= y) i++;
    const from = a[i], to = a[i + 1];
    const h = Math.max(1, to.top - from.top);
    const frac = Math.min(1, Math.max(0, (y - from.top) / h));
    return from.line + frac * (to.line - from.line);
  }

  let scrollReportPending = false;
  window.addEventListener("scroll", () => {
    if (performance.now() < programmaticScrollUntil) return;
    if (scrollReportPending) return;
    scrollReportPending = true;
    requestAnimationFrame(() => {
      scrollReportPending = false;
      post({ type: "scroll", line: lineAtTop() });
    });
  }, { passive: true });

  // Beim Zoomen (pageZoom) die oberste Zeile festhalten und danach wiederherstellen.
  let heldLine = null;
  let heldTimer = 0;

  function holdLine() {
    if (heldLine === null) heldLine = lineAtTop();
    programmaticScrollUntil = performance.now() + 400;
    clearTimeout(heldTimer);
    heldTimer = setTimeout(() => { heldLine = null; }, 400);
  }

  function restoreLine() {
    if (heldLine === null) return;
    anchors = null;
    scrollToLine(heldLine);
    programmaticScrollUntil = performance.now() + 400;
  }

  window.addEventListener("resize", () => {
    anchors = null;
    restoreLine();
  });

  // ---------------------------------------------------------------------------
  // Links: Sprungmarken innerhalb der Seite selbst behandeln, Rest an Swift.

  document.addEventListener("click", (event) => {
    const link = event.target.closest && event.target.closest("a[href]");
    if (!link) return;
    const href = link.getAttribute("href");
    if (href.startsWith("#")) {
      event.preventDefault();
      const id = decodeURIComponent(href.slice(1));
      const target = document.getElementById(id) || document.getElementsByName(id)[0];
      if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
    }
  });

  // ---------------------------------------------------------------------------
  // Export: Die Vorschau zeigt rohes HTML aus dem Dokument; ihre CSP verhindert dort jede
  // Ausführung. Eine exportierte Datei hat diesen Schutz nicht von selbst, deshalb werden
  // aktive Elemente, Eventhandler und Skript-URLs vor dem Serialisieren entfernt.

  const ACTIVE_ELEMENTS = "script, noscript, iframe, frame, frameset, object, embed, applet, " +
    "form, base, meta, link, portal, template";
  const URL_ATTRIBUTES = new Set(["href", "src", "xlink:href", "action", "formaction", "poster",
    "background", "cite", "data", "codebase", "dynsrc", "lowsrc", "ping"]);
  const SAFE_DATA_URL = /^data:image\/(png|gif|jpe?g|webp|avif|bmp);/;

  function isUnsafeURL(value) {
    // Steuerzeichen und Leerraum entfernen, wie es Browser beim Auswerten tun.
    const v = value.replace(/[\u0000-\u0020\u007f]+/g, "").toLowerCase();
    if (/^(javascript|vbscript|livescript|mocha):/.test(v)) return true;
    return v.startsWith("data:") && !SAFE_DATA_URL.test(v);
  }

  // Relative Verweise für einen anderen Zielordner umrechnen (from/to: Ordner als file:-URL).
  const RELOCATE_ATTRIBUTES = ["href", "src", "poster", "xlink:href"];

  function relocate(value, from, to) {
    const v = value.trim();
    if (!v || v.startsWith("#") || v.startsWith("/") || v.startsWith("?") ||
        /^[a-z][a-z0-9+.-]*:/i.test(v)) return value;
    let target;
    try { target = new URL(v, from); } catch (e) { return value; }
    const source = target.pathname.split("/");
    const destination = new URL(to).pathname.split("/");
    destination.pop(); // Ordner-URL endet auf "/"
    let common = 0;
    while (common < destination.length && common < source.length - 1 &&
           source[common] === destination[common]) common++;
    const path = "../".repeat(destination.length - common) + source.slice(common).join("/");
    return path + target.search + target.hash;
  }

  function exportableHTML(paths) {
    const clone = content().cloneNode(true);
    clone.querySelectorAll(ACTIVE_ELEMENTS).forEach((n) => n.remove());
    // SVG-Animationen, die Verweise austauschen, ebenfalls entfernen.
    clone.querySelectorAll("animate, set, animateMotion, animateTransform").forEach((n) => {
      const target = (n.getAttribute("attributeName") || "").toLowerCase();
      if (target.endsWith("href") || target.startsWith("on")) n.remove();
    });
    for (const el of clone.querySelectorAll("*")) {
      for (const attr of [...el.attributes]) {
        const name = attr.name.toLowerCase();
        if (name.startsWith("on") || name === "srcdoc" || name === "formaction") {
          el.removeAttribute(attr.name);
        } else if (URL_ATTRIBUTES.has(name) || name.endsWith(":href")) {
          if (isUnsafeURL(attr.value)) el.removeAttribute(attr.name);
        } else if (name === "srcset" && /javascript:|data:(?!image\/)/i.test(attr.value)) {
          el.removeAttribute(attr.name);
        }
      }
    }
    if (paths && paths.from && paths.to && paths.from !== paths.to) {
      for (const el of clone.querySelectorAll("[href], [src], [poster], [*|href]")) {
        for (const name of RELOCATE_ATTRIBUTES) {
          const attr = el.getAttributeNode(name);
          if (attr) attr.value = relocate(attr.value, paths.from, paths.to);
        }
      }
    }
    return clone.innerHTML;
  }

  // ---------------------------------------------------------------------------
  // Öffentliche Schnittstelle

  let updateSerial = 0;

  window.Mark = {
    async update(html, options) {
      const serial = ++updateSerial;
      const opts = options || {};
      const root = content();
      root.innerHTML = html;
      addHeadingIds(root);
      anchors = null;
      root.querySelectorAll("img").forEach((img) => {
        if (!img.complete) img.addEventListener("load", () => { anchors = null; }, { once: true });
      });
      if (typeof opts.line === "number") scrollToLine(opts.line);
      if (opts.code) await highlightCode(root);
      if (serial !== updateSerial) return;
      if (opts.mermaid) {
        try { await renderMermaid(root); } catch (e) { console.error(e); }
        if (serial !== updateSerial) return;
        anchors = null;
        if (typeof opts.line === "number") scrollToLine(opts.line);
      }
      post({ type: "rendered" });
    },

    setPalette(css) {
      document.getElementById("mark-palette").textContent = css;
    },

    setAppearance(mode) {
      const root = document.documentElement;
      root.classList.toggle("dark", mode === "dark");
      root.classList.toggle("light", mode !== "dark");
    },

    setBase(url) {
      document.getElementById("mark-base").setAttribute("href", url);
    },

    scrollToLine(line) { scrollToLine(line); },
    lineAtTop() { return lineAtTop(); },
    holdLine() { holdLine(); },
    restoreLine() { restoreLine(); },

    /** Gerenderter Inhalt für den HTML-Export (mit eingefärbtem Code und Diagrammen als SVG). */
    renderedHTML(paths) { return exportableHTML(paths); },
  };

  document.addEventListener("DOMContentLoaded", () => post({ type: "ready" }));
})();
