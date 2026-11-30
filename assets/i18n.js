// Ladybird 设置页国际化 (i18n) 引擎
// SPDX-License-Identifier: BSD-2-Clause
//
// 设计要点:
//   1. 以英文原文作为 key，遍历 DOM 文本节点与常用属性进行就地替换。
//   2. 保存每个被改写节点的原文，切换到英文时可无损还原。
//   3. 用 MutationObserver 捕获 JS 动态插入/修改的内容（如搜索引擎列表、站点例外）。
//   4. 语言偏好存于 localStorage，并通过 ladybird.sendMessage 与 C++ 后端双向同步。

const DICTIONARIES = {
    "en": {},
    "zh-CN": null, // 延迟加载
};

// 支持 UI 语言值: "auto"(跟随系统) / "en" / "zh-CN"
const SUPPORTED = ["auto", "en", "zh-CN"];
const STORAGE_KEY = "ladybird_ui_language";

let currentLanguage = "auto";
let resolvedLanguage = "en";
let started = false;
let observer = null;
// C++ 后端下发的 uiLanguage（权威来源）。安装器会在安装时把向导语言写进
// 后端设置，因此它优先于本页 localStorage 里的旧值，避免重装后语言回跳。
let backendLanguage = null;

// 保存原文: Map<Node, String>（文本节点）, Map<Element, Map<attr, String>>（属性）
const originals = new Map();
const attributeOriginals = new WeakMap();

// 需要翻译的属性
// data-title 用于 CSS content: attr(data-title) 生成的分区标题
const TEXT_ATTRIBUTES = ["title", "placeholder", "aria-label", "alt", "data-title"];

async function loadDictionary(lang) {
    if (lang === "en") return {};
    if (DICTIONARIES[lang]) return DICTIONARIES[lang];
    try {
        const module = await import(`./locales/${lang}.js`);
        DICTIONARIES[lang] = module.default ?? {};
        return DICTIONARIES[lang];
    } catch (error) {
        console.error(`i18n: 无法加载语言包 ${lang}`, error);
        return {};
    }
}

function resolveLanguage(pref) {
    if (pref !== "auto") return pref;
    const nav = (navigator.language || "en").toLowerCase();
    if (nav.startsWith("zh")) return "zh-CN";
    return "en";
}

// 归一化弯引号/省略号，避免因引号写法不同导致匹配失败
function normalizeKey(text) {
    return text
        .replace(/[\u2018\u2019\u02BC]/g, "'")
        .replace(/[\u201C\u201D]/g, '"')
        .replace(/\u2026/g, "…");
}

function lookup(dict, key) {
    if (dict[key] !== undefined) return dict[key];
    const normalized = normalizeKey(key);
    if (normalized !== key && dict[normalized] !== undefined) return dict[normalized];
    // 也尝试字典键归一化后匹配
    for (const k of Object.keys(dict)) {
        if (normalizeKey(k) === normalized) return dict[k];
    }
    return undefined;
}

function translateTextNode(node, dict) {
    const raw = node.nodeValue;
    if (!raw || !raw.trim()) return;
    const key = raw.trim();
    const translated = lookup(dict, key);
    if (!translated || translated === key) return;
    if (!originals.has(node)) originals.set(node, raw);
    // 保留首尾空白
    const leading = raw.match(/^\s*/)[0];
    const trailing = raw.match(/\s*$/)[0];
    node.nodeValue = leading + translated + trailing;
}

function translateAttributes(element, dict) {
    for (const attr of TEXT_ATTRIBUTES) {
        const value = element.getAttribute(attr);
        if (!value) continue;
        const translated = lookup(dict, value);
        if (!translated || translated === value) continue;
        let saved = attributeOriginals.get(element);
        if (!saved) {
            saved = new Map();
            attributeOriginals.set(element, saved);
        }
        if (!saved.has(attr)) saved.set(attr, value);
        element.setAttribute(attr, translated);
    }
}

function translateTree(root, dict) {
    if (!dict || Object.keys(dict).length === 0) return;
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    let node;
    while ((node = walker.nextNode())) {
        translateTextNode(node, dict);
    }
    // 元素属性（含 root 自身）
    if (root.nodeType === Node.ELEMENT_NODE) translateAttributes(root, dict);
    root.querySelectorAll?.("*").forEach(element => translateAttributes(element, dict));
}

function restoreTree(root) {
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    let node;
    while ((node = walker.nextNode())) {
        if (originals.has(node)) {
            node.nodeValue = originals.get(node);
            originals.delete(node);
        }
    }
    const restoreAttributes = element => {
        const saved = attributeOriginals.get(element);
        if (!saved) return;
        for (const [attr, originalValue] of saved)
            element.setAttribute(attr, originalValue);
        saved.clear();
    };
    restoreAttributes(root);
    root.querySelectorAll?.("*").forEach(restoreAttributes);
}

function applyLanguage(lang) {
    const dict = DICTIONARIES[resolvedLanguage] || {};
    // 先还原，再重译，避免叠加
    restoreTree(document.body);
    if (lang !== "en") translateTree(document.body, dict);
    document.documentElement.lang = lang === "auto" ? "en" : lang;
    // 通知其他模块（如语言选择控件）刷新
    document.dispatchEvent(new CustomEvent("UILanguageChanged", {
        detail: { language: currentLanguage, resolved: resolvedLanguage },
    }));
}

function setupObserver() {
    // NOTE: Disabled on the native Windows build. Watching the entire <body>
    // subtree and re-translating on every DOM mutation makes the experimental
    // Windows WebContent renderer unstable on ordinary clicks in the settings
    // page. Static text is translated once at startup; dynamic content simply
    // stays in English, which is safe. Re-enable only if the renderer is fixed.
    return;
    if (observer) return;
    observer = new MutationObserver(mutations => {
        // 忽略自身引发的变更
        if (window.__i18nApplying) return;
        const dict = DICTIONARIES[resolvedLanguage] || {};
        if (Object.keys(dict).length === 0) return;
        window.__i18nApplying = true;
        for (const mutation of mutations) {
            mutation.addedNodes.forEach(node => {
                if (node.nodeType === Node.ELEMENT_NODE) translateTree(node, dict);
                else if (node.nodeType === Node.TEXT_NODE) translateTextNode(node, dict);
            });
        }
        window.__i18nApplying = false;
    });
    observer.observe(document.body, { childList: true, subtree: true, characterData: false });
}

async function setLanguage(lang, { persist = true } = {}) {
    if (!SUPPORTED.includes(lang)) return;
    currentLanguage = lang;
    resolvedLanguage = resolveLanguage(lang);
    await loadDictionary(resolvedLanguage);
    window.__i18nApplying = true;
    applyLanguage(lang);
    window.__i18nApplying = false;
    if (persist) {
        try { localStorage.setItem(STORAGE_KEY, lang); } catch {}
        // 通知 C++ 后端持久化
        if (window.ladybird?.sendMessage) {
            window.ladybird.sendMessage("setUILanguage", { language: lang });
        }
    }
}

function getLanguage() { return currentLanguage; }

async function start() {
    if (started) return;
    started = true;
    // 后端设置是权威来源；只有后端尚未下发时才回退到 localStorage。
    let saved = backendLanguage !== null ? backendLanguage : "auto";
    if (saved === "auto") {
        try { saved = localStorage.getItem(STORAGE_KEY) || "auto"; } catch {}
    }
    if (!SUPPORTED.includes(saved)) saved = "auto";
    await setLanguage(saved, { persist: false });
    setupObserver();
}

// C++ 后端在 loadSettings 时会下发 uiLanguage（权威值，无论先后到都生效）
document.addEventListener("WebUIMessage", event => {
    if (event.detail?.name === "loadSettings") {
        const value = event.detail.data?.uiLanguage;
        if (value && SUPPORTED.includes(value)) {
            backendLanguage = value;
            if (started && value !== currentLanguage) {
                setLanguage(value, { persist: false });
            }
        }
    }
});

document.addEventListener("WebUILoaded", () => start());
if (document.readyState === "complete") start();

window.LadybirdI18n = { start, setLanguage, getLanguage, translateTree };
export { start, setLanguage, getLanguage, translateTree };
