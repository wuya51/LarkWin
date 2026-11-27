// 界面语言选择控件联动
// SPDX-License-Identifier: BSD-2-Clause

import { setLanguage, start } from "./i18n.js";

const select = document.querySelector("#ui-language");

function syncSelect(language) {
    if (!select) return;
    const value = language || "auto";
    select.value = ["auto", "en", "zh-CN"].includes(value) ? value : "auto";
}

select?.addEventListener("change", () => {
    setLanguage(select.value);
});

document.addEventListener("UILanguageChanged", event => {
    syncSelect(event.detail?.language);
});

// C++ 后端下发设置时同步下拉框（loadSettings 消息含 uiLanguage）
document.addEventListener("WebUIMessage", event => {
    if (event.detail?.name === "loadSettings") {
        const value = event.detail.data?.uiLanguage;
        if (value) syncSelect(value);
    }
});

document.addEventListener("WebUILoaded", () => {
    start();
});
