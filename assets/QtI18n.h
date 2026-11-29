/*
 * Runtime UI localization for the Ladybird Qt chrome.
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * GENERATED FILE - do not edit by hand.
 * Regenerate with temp/gen_qti18n.py from the zh overlay dictionary.
 *
 * All Simplified-Chinese text lives in the dictionary below (data only).
 * The C++ sources keep their upstream English strings; translate() is
 * bidirectional and idempotent, so a language switch at runtime is just
 * set_from_ui_language() + retranslate_all_widgets().
 */
#pragma once

#include <AK/StringView.h>

#include <QAbstractButton>
#include <QAction>
#include <QApplication>
#include <QByteArray>
#include <QCoreApplication>
#include <QEvent>
#include <QFile>
#include <QIODevice>
#include <QLabel>
#include <QLocale>
#include <QMenu>
#include <QMessageBox>
#include <QObject>
#include <QSettings>
#include <QString>
#include <QWidget>

namespace Ladybird {

struct QI18nEntry {
    StringView english;
    StringView chinese;
};

// clang-format off
static constexpr QI18nEntry qi18n_dictionary[] = {
    { "New &Tab"sv, "新建标签页(&T)"sv },
    { "New &Window"sv, "新建窗口(&W)"sv },
    { "New Pri&vate Window"sv, "新建隐私窗口(&V)"sv },
    { "&Reopen Closed Tab"sv, "重新打开关闭的标签页(&R)"sv },
    { "&Close Current Tab"sv, "关闭当前标签页(&C)"sv },
    { "Open &Next Tab"sv, "打开下一个标签页(&N)"sv },
    { "Open &Previous Tab"sv, "打开上一个标签页(&P)"sv },
    { "&Search Tabs…"sv, "搜索标签页(&S)…"sv },
    { "Move &Focus Between Toolbar and Page"sv, "在工具栏和页面之间移动焦点(&F)"sv },
    { "&Open File…"sv, "打开文件(&O)…"sv },
    { "Open &Location…"sv, "打开位置(&L)…"sv },
    { "&Stop"sv, "停止(&S)"sv },
    { "&Find in Page…"sv, "在页面中查找(&F)…"sv },
    { "Find &Next"sv, "查找下一个(&N)"sv },
    { "Find Pre&vious"sv, "查找上一个(&V)"sv },
    { "&Quit"sv, "退出(&Q)"sv },
    { "Check for Updates…"sv, "检查更新…"sv },
    { "Simulate Available Update"sv, "模拟可用更新"sv },
    { "Simulate Replaced Installation"sv, "模拟替换安装"sv },
    { "New Window"sv, "新建窗口"sv },
    { "New Private Window"sv, "新建隐私窗口"sv },
    { "Open Task Manager"sv, "打开任务管理器"sv },
    { "Downloads are still in progress."sv, "下载仍在进行中。"sv },
    { "Open folder"sv, "打开文件夹"sv },
    { "&File"sv, "文件(&F)"sv },
    { "&Edit"sv, "编辑(&E)"sv },
    { "&View"sv, "视图(&V)"sv },
    { "&Zoom"sv, "缩放(&Z)"sv },
    { "&Translation"sv, "翻译(&T)"sv },
    { "&Inspect"sv, "检查(&I)"sv },
    { "Reload"sv, "重新加载"sv },
    { "Reload Without Cache"sv, "重新加载（忽略缓存）"sv },
    { "Undo"sv, "撤销"sv },
    { "Redo"sv, "重做"sv },
    { "Copy"sv, "复制"sv },
    { "Cut"sv, "剪切"sv },
    { "Paste"sv, "粘贴"sv },
    { "Paste and Match Style"sv, "粘贴并匹配格式"sv },
    { "Select All"sv, "全选"sv },
    { "About Ladybird"sv, "关于 Ladybird"sv },
    { "Downloads"sv, "下载"sv },
    { "Settings"sv, "设置"sv },
    { "Zoom In"sv, "放大"sv },
    { "Zoom Out"sv, "缩小"sv },
    { "Reset Zoom"sv, "重置缩放"sv },
    { "Show Sidebar"sv, "显示侧边栏"sv },
    { "Back"sv, "后退"sv },
    { "Forward"sv, "前进"sv },
    { "View History"sv, "查看历史记录"sv },
    { "Clear Browsing Data"sv, "清除浏览数据"sv },
    { "View Page Source"sv, "查看页面源代码"sv },
    { "Enable DevTools"sv, "启用开发者工具"sv },
    { "Report Website Issue…"sv, "报告网站问题…"sv },
    { "Start a Fresh Private Session…"sv, "开启新的隐私会话…"sv },
    { "Always on T&op"sv, "始终置顶(&O)"sv },
    { "Tab &Layout"sv, "标签页布局(&L)"sv },
    { "Close Tab"sv, "关闭标签页"sv },
    { "Restore"sv, "还原"sv },
    { "Zoom"sv, "缩放"sv },
    { "Maximize"sv, "最大化"sv },
};
// clang-format on

class QtI18n {
public:
    static QtI18n& the()
    {
        static QtI18n instance;
        return instance;
    }

    enum class Language { English, Chinese };

    void set_language(Language language) { m_language = language; }
    Language language() const { return m_language; }
    bool is_chinese() const { return m_language == Language::Chinese; }

    // The installer records the language chosen in its wizard. Both installers
    // write HKLM\Software\Ladybird\UILanguage; the NSIS installer also drops
    // ui-language.conf next to the executable. Either source is honoured.
    static QString installer_language()
    {
        QFile file { QCoreApplication::applicationDirPath() + QStringLiteral("/ui-language.conf") };
        if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            auto value = QString::fromUtf8(file.readAll()).trimmed();
            if (is_supported_language(value))
                return value;
        }

        QSettings settings { QStringLiteral("HKEY_LOCAL_MACHINE\\Software\\Ladybird"), QSettings::NativeFormat };
        auto value = settings.value(QStringLiteral("UILanguage")).toString();
        if (is_supported_language(value))
            return value;
        return {};
    }

    // Resolve a persisted ui_language value ("auto"/"en"/"zh-CN").
    // "auto" honours the installer's choice, else the system UI locale.
    void set_from_ui_language(StringView ui_language)
    {
        if (ui_language == "zh-CN"sv) {
            m_language = Language::Chinese;
            return;
        }
        if (ui_language == "en"sv) {
            m_language = Language::English;
            return;
        }
        auto installed = installer_language();
        if (!installed.isEmpty()) {
            m_language = installed == QStringLiteral("zh-CN") ? Language::Chinese : Language::English;
            return;
        }
        m_language = system_prefers_chinese() ? Language::Chinese : Language::English;
    }

    // Bidirectional, idempotent translation over AK::StringView.
    //   Chinese mode: english -> chinese;   English mode: chinese -> english.
    // Unknown or empty input is returned unchanged, so URLs, tab titles and
    // zoom levels are never mangled.
    StringView translate(StringView text) const
    {
        if (text.is_empty())
            return text;
        for (auto const& entry : qi18n_dictionary) {
            if (is_chinese()) {
                if (text == entry.english)
                    return entry.chinese;
            } else {
                if (text == entry.chinese)
                    return entry.english;
            }
        }
        return text;
    }

    // QString convenience for QAction / QMenu / QDialog strings.
    QString qtranslate(QString const& text) const
    {
        if (text.isEmpty())
            return text;
        QByteArray utf8 = text.toUtf8();
        StringView view { utf8.constData(), static_cast<size_t>(utf8.size()) };
        StringView translated = translate(view);
        return QString::fromUtf8(translated.characters_without_null_termination(), static_cast<int>(translated.length()));
    }

    // Apply the current language to a widget tree. Safe to call repeatedly:
    // strings already in the target language are left untouched.
    void localize_widget_tree(QWidget* root) const
    {
        if (!root)
            return;
        auto widgets = root->findChildren<QWidget*>();
        widgets.prepend(root);
        for (auto* widget : widgets) {
            for (auto* action : widget->findChildren<QAction*>()) {
                if (!action->text().isEmpty())
                    action->setText(qtranslate(action->text()));
                if (!action->toolTip().isEmpty())
                    action->setToolTip(qtranslate(action->toolTip()));
            }
            if (!widget->windowTitle().isEmpty())
                widget->setWindowTitle(qtranslate(widget->windowTitle()));
            if (!widget->toolTip().isEmpty())
                widget->setToolTip(qtranslate(widget->toolTip()));
            if (auto* label = qobject_cast<QLabel*>(widget)) {
                if (!label->text().isEmpty())
                    label->setText(qtranslate(label->text()));
            }
            if (auto* button = qobject_cast<QAbstractButton*>(widget)) {
                if (!button->text().isEmpty())
                    button->setText(qtranslate(button->text()));
            }
            if (auto* menu = qobject_cast<QMenu*>(widget)) {
                if (!menu->title().isEmpty())
                    menu->setTitle(qtranslate(menu->title()));
            }
            if (auto* message_box = qobject_cast<QMessageBox*>(widget)) {
                if (!message_box->text().isEmpty())
                    message_box->setText(qtranslate(message_box->text()));
            }
        }
    }

    void retranslate_all_widgets() const
    {
        for (auto* widget : QApplication::topLevelWidgets())
            localize_widget_tree(widget);
    }

    void install_event_filter();

private:
    QtI18n() = default;

    static bool is_supported_language(QString const& value)
    {
        return value == QStringLiteral("zh-CN") || value == QStringLiteral("en");
    }

    static bool system_prefers_chinese()
    {
        for (auto const& tag : QLocale::system().uiLanguages()) {
            if (tag.startsWith(QLatin1String("zh"), Qt::CaseInsensitive))
                return true;
            if (!tag.isEmpty())
                return false;
        }
        return false;
    }

    bool m_filter_installed { false };
    Language m_language { Language::Chinese };
};

class QTI18nEventFilter final : public QObject {
public:
    bool eventFilter(QObject* watched, QEvent* event) override
    {
        if (event->type() == QEvent::Show) {
            if (auto* widget = qobject_cast<QWidget*>(watched))
                QtI18n::the().localize_widget_tree(widget);
        }
        return QObject::eventFilter(watched, event);
    }
};

inline void QtI18n::install_event_filter()
{
    if (m_filter_installed || !qApp)
        return;
    m_filter_installed = true;
    static QTI18nEventFilter filter;
    qApp->installEventFilter(&filter);
}

}
