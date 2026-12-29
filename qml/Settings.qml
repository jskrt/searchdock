// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
// searchdock's settings window, in the card style of current KDE apps. Every control writes its
// setting at once (to ~/.config/searchdockrc through Shell) and the dock follows live.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import org.kde.kquickcontrols as KQuickControls

Kirigami.ApplicationWindow {
    id: settingsWin
    title: "searchdock Settings"
    width: Kirigami.Units.gridUnit * 30
    height: Kirigami.Units.gridUnit * 40
    minimumWidth: Kirigami.Units.gridUnit * 24
    minimumHeight: Kirigami.Units.gridUnit * 24
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None

    pageStack.initialPage: FormCard.FormCardPage {
        id: page
        title: "searchdock"

        // ---- header: icon, name, version ----
        Item { Layout.preferredHeight: Kirigami.Units.gridUnit }
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Kirigami.Units.smallSpacing
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                source: "io.github.jskrt.searchdock"
                implicitWidth: Kirigami.Units.iconSizes.huge
                implicitHeight: implicitWidth
            }
            Kirigami.Heading {
                Layout.alignment: Qt.AlignHCenter
                text: "searchdock"
                level: 1
            }
            QQC2.Label {
                Layout.alignment: Qt.AlignHCenter
                text: "Apps and search in one pane of glass · version " + Shell.version
                opacity: 0.7
            }
        }

        // ---- Appearance ----
        FormCard.FormHeader { title: "Appearance" }
        FormCard.FormCard {
            FormCard.FormSliderDelegate {
                label: "Icon size"
                from: 32; to: 96; stepSize: 2
                value: Shell.iconSize
                valueText: Math.round(value) + " px"
                onMoved: Shell.iconSize = value
            }
            FormCard.FormDelegateSeparator {}
            FormCard.FormSliderDelegate {
                label: "Glass opacity"
                description: "How much of what's behind the dock shows through."
                from: 0.3; to: 1.0; stepSize: 0.05
                value: Shell.glassOpacity
                valueText: Math.round(value * 100) + "%"
                onMoved: Shell.glassOpacity = value
            }
            FormCard.FormDelegateSeparator {}
            FormCard.FormSwitchDelegate {
                text: "Magnify icons on hover"
                checked: Shell.magnify
                onToggled: Shell.magnify = checked
            }
            FormCard.FormSliderDelegate {
                label: "Magnification"
                visible: Shell.magnify
                from: 1.2; to: 2.0; stepSize: 0.05
                value: Shell.magnifyAmount
                valueText: Math.round(value * 100) + "%"
                onMoved: Shell.magnifyAmount = value
            }
        }

        // ---- Behavior ----
        FormCard.FormHeader { title: "Behavior" }
        FormCard.FormCard {
            FormCard.FormComboBoxDelegate {
                text: "Hide the dock"
                textRole: "text"; valueRole: "value"
                model: [
                    { text: "When the pointer leaves", value: "always" },
                    { text: "When a window overlaps it", value: "dodge" },
                    { text: "Never", value: "never" }
                ]
                Component.onCompleted: currentIndex = indexOfValue(Shell.autoHide)
                onActivated: Shell.autoHide = currentValue
            }
            FormCard.FormSliderDelegate {
                label: "Hide after"
                visible: Shell.autoHide !== "never"
                from: 0; to: 2000; stepSize: 100
                value: Shell.hideDelay
                valueText: (value / 1000).toFixed(1) + " s"
                onMoved: Shell.hideDelay = value
            }
            FormCard.FormDelegateSeparator {}
            FormCard.FormComboBoxDelegate {
                text: "Screen"
                description: "A dock on every screen (touch the bottom edge of a screen to bring up its dock), or on one."
                model: ["Every screen"].concat(Shell.screenNames)
                Component.onCompleted: currentIndex = Shell.screenName === "" ? 0 : Math.max(0, Shell.screenNames.indexOf(Shell.screenName) + 1)
                onActivated: Shell.screenName = currentIndex === 0 ? "" : Shell.screenNames[currentIndex - 1]
            }
            FormCard.FormDelegateSeparator {}
            FormCard.FormSwitchDelegate {
                text: "Window previews"
                description: "Show thumbnails of an app's windows when you hover it."
                checked: Shell.previews
                onToggled: Shell.previews = checked
            }
            FormCard.FormDelegateSeparator {}
            FormCard.FormSwitchDelegate {
                text: "Show Trash"
                checked: Shell.showTrash
                onToggled: Shell.showTrash = checked
            }
        }

        // ---- Apps ----
        FormCard.FormHeader { title: "Pinned apps" }
        FormCard.FormCard {
            Repeater {
                model: Shell.launchers
                delegate: FormCard.AbstractFormDelegate {
                    id: appRow
                    required property string modelData
                    required property int index
                    readonly property var info: Shell.launcherInfo(modelData)
                    Layout.fillWidth: true
                    background: null
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            source: appRow.info.icon
                            implicitWidth: Kirigami.Units.iconSizes.medium
                            implicitHeight: implicitWidth
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: appRow.info.name
                            elide: Text.ElideRight
                        }
                        QQC2.ToolButton {
                            icon.name: "go-up"
                            enabled: appRow.index > 0
                            onClicked: settingsWin.moveApp(appRow.index, appRow.index - 1)
                            QQC2.ToolTip.text: "Move up"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        }
                        QQC2.ToolButton {
                            icon.name: "go-down"
                            enabled: appRow.index < Shell.launchers.length - 1
                            onClicked: settingsWin.moveApp(appRow.index, appRow.index + 1)
                            QQC2.ToolTip.text: "Move down"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        }
                        QQC2.ToolButton {
                            icon.name: "list-remove"
                            onClicked: { const l = Shell.launchers.slice(); l.splice(appRow.index, 1); Shell.launchers = l }
                            QQC2.ToolTip.text: "Unpin"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        }
                    }
                }
            }
            FormCard.FormTextDelegate {
                visible: Shell.launchers.length === 0
                text: "No pinned apps"
            }
        }
        FormCard.FormSectionText {
            text: "Pin an app from its right-click menu in the dock, or drop it onto the dock. Drag icons in the dock to reorder them."
        }

        // ---- Search ----
        FormCard.FormHeader { title: "Search" }
        FormCard.FormCard {
            FormCard.AbstractFormDelegate {
                Layout.fillWidth: true
                background: null
                contentItem: RowLayout {
                    QQC2.Label { Layout.fillWidth: true; text: "Shortcut" }
                    KQuickControls.KeySequenceItem {
                        keySequence: Shell.searchShortcut
                        onKeySequenceModified: Shell.searchShortcut = keySequence
                    }
                }
            }
            FormCard.FormDelegateSeparator {}
            FormCard.FormButtonDelegate {
                text: "Search plugins…"
                description: "Choose what the search finds: apps, files, settings, calculator and more."
                icon.name: "preferences-system-search"
                onClicked: Shell.configureSearchPlugins()
            }
        }

        // ---- General ----
        FormCard.FormHeader { title: "General" }
        FormCard.FormCard {
            FormCard.FormSwitchDelegate {
                text: "Start at login"
                checked: Shell.startAtLogin
                onToggled: Shell.startAtLogin = checked
            }
        }
        Item { Layout.preferredHeight: Kirigami.Units.gridUnit }
    }

    function moveApp(from, to) {
        const l = Shell.launchers.slice()
        const item = l.splice(from, 1)[0]
        l.splice(to, 0, item)
        Shell.launchers = l
    }
}
