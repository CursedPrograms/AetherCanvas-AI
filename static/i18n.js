// Language packs: static/lang/<code>.txt, "English text = translation" lines. The page is
// written in English; this swaps the text of labels, buttons, menus and the cards the app adds
// later (a MutationObserver), by exact match, so prompts and model names are never touched.
// English is the fallback for anything a pack leaves out.
(() => {
  "use strict";
  const LANGS = ["en", "ja", "zh", "es", "ko", "fr", "de", "ru", "sr", "af", "yua", "pdc"];
  const NAMES = { en: "English", ja: "日本語", zh: "中文", es: "Español", ko: "한국어", fr: "Français", de: "Deutsch",
                  ru: "Русский", sr: "Српски", af: "Afrikaans", yua: "Maaya t'aan", pdc: "Deitsch" };
  const SKIP = "textarea, script, style, code, #prompt, #negative, .quick, .rsel-info, .model-info";
  let pack = {};
  const en = new WeakMap();      // text node -> its English text
  const enAttr = new WeakMap();  // element -> {placeholder, title} in English

  async function load(code) {
    if (code === "en") return {};
    const r = await fetch(`/static/lang/${code}.txt`, { cache: "no-cache" });
    if (!r.ok) return {};
    const out = {};
    for (const raw of (await r.text()).split(/\r?\n/)) {
      if (!raw.trim() || raw.trimStart().startsWith("#")) continue;
      const i = raw.indexOf(" = ");
      if (i > 0) out[raw.slice(0, i).trim()] = raw.slice(i + 3).trim();
    }
    return out;
  }

  function translateText(node) {
    if (!en.has(node)) {
      const t = node.nodeValue.trim();
      if (!t || !/[A-Za-z]/.test(t)) return;
      en.set(node, node.nodeValue);
    }
    const orig = en.get(node), key = orig.trim();
    const want = pack[key] ? orig.replace(key, pack[key]) : orig;
    if (node.nodeValue !== want) node.nodeValue = want;
  }

  function translateAttrs(el) {
    if (!el.getAttribute) return;
    let a = enAttr.get(el);
    if (!a) { a = { placeholder: el.getAttribute("placeholder"), title: el.getAttribute("title") }; enAttr.set(el, a); }
    for (const k of ["placeholder", "title"]) {
      if (a[k] == null) continue;
      const want = pack[a[k].trim()] || a[k];
      if (el.getAttribute(k) !== want) el.setAttribute(k, want);
    }
  }

  function walk(root) {
    if (root.nodeType === 3) { if (!root.parentElement?.closest(SKIP)) translateText(root); return; }
    if (root.nodeType !== 1 || root.closest(SKIP)) return;
    translateAttrs(root);
    const tw = document.createTreeWalker(root, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, {
      acceptNode: (n) => n.nodeType === 1 && n.matches(SKIP) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT,
    });
    for (let n = tw.nextNode(); n; n = tw.nextNode()) n.nodeType === 3 ? translateText(n) : translateAttrs(n);
  }

  let observing = false;
  const observer = new MutationObserver((muts) => {
    observer.disconnect();
    for (const m of muts) {
      if (m.type === "characterData") { en.delete(m.target); translateText(m.target); }
      else for (const n of m.addedNodes) walk(n);
    }
    observer.observe(document.body, { childList: true, subtree: true, characterData: true });
  });

  async function use(code) {
    if (!LANGS.includes(code)) code = "en";
    pack = await load(code);
    document.documentElement.lang = code;
    observer.disconnect();
    walk(document.body);
    observer.observe(document.body, { childList: true, subtree: true, characterData: true });
    observing = true;
    localStorage.setItem("aether.lang", code);
  }

  const sel = document.getElementById("langSelect");
  for (const c of LANGS) sel.add(new Option(NAMES[c], c));
  sel.value = localStorage.getItem("aether.lang") || "en";
  sel.addEventListener("change", () => use(sel.value));
  use(sel.value);
})();
