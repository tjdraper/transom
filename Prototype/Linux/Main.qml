import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Transom.Prototype

ApplicationWindow {
    id: window

    width: 1200
    height: 900
    visible: true
    title: "Transom Prototype"
    color: editor.backgroundColor

    header: ToolBar {
        RowLayout {
            anchors.fill: parent

            Item {
                Layout.fillWidth: true
            }

            ToolButton {
                text: "☰"
                focusPolicy: Qt.NoFocus
                Accessible.name: "Menu"
                onClicked: menu.popup(this, 0, height)
            }
        }
    }

    Menu {
        id: menu

        onClosed: editor.forceActiveFocus()

        MenuItem {
            text: "Open…"
            onTriggered: fileDialog.open()
        }

        MenuSeparator {}

        MenuItem {
            text: "Undo\tCtrl+Z"
            onTriggered: editor.undo()
        }

        MenuItem {
            text: "Redo\tCtrl+Shift+Z"
            onTriggered: editor.redo()
        }

        MenuItem {
            text: "Cut\tCtrl+X"
            onTriggered: editor.cut()
        }

        MenuItem {
            text: "Copy\tCtrl+C"
            onTriggered: editor.copy()
        }

        MenuItem {
            text: "Paste\tCtrl+V"
            onTriggered: editor.paste()
        }

        MenuItem {
            text: "Select All\tCtrl+A"
            onTriggered: editor.selectAll()
        }

        MenuSeparator {}

        MenuItem {
            text: "Wrap Lines\tCtrl+L"
            checkable: true
            checked: editor.isWrapping
            onTriggered: editor.isWrapping = checked
        }

        MenuItem {
            text: "Fold\tCtrl+-"
            onTriggered: editor.toggleFold()
        }

        MenuSeparator {}

        MenuItem {
            text: "Measure (about a minute)"
            onTriggered: editor.measure()
        }
    }

    FileDialog {
        id: fileDialog

        onAccepted: editor.openUrl(selectedFile)
    }

    EditorItem {
        id: editor

        objectName: "editor"
        anchors.fill: parent
        anchors.rightMargin: verticalBar.width
        // Not whether the bar is showing, since that depends on the editor's own size.
        anchors.bottomMargin: isWrapping ? 0 : horizontalBar.height
        focus: true
        isDark: Application.styleHints.colorScheme === Qt.Dark
        Accessible.role: Accessible.EditableText
        Accessible.name: "Editor"
        Accessible.multiLine: true
    }

    ScrollBar {
        id: verticalBar

        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        orientation: Qt.Vertical
        policy: ScrollBar.AlwaysOn
        size: editor.verticalSize
        position: editor.verticalPosition
        onPositionChanged: if (pressed) editor.verticalPosition = position
    }

    ScrollBar {
        id: horizontalBar

        anchors.left: parent.left
        anchors.right: verticalBar.left
        anchors.bottom: parent.bottom
        orientation: Qt.Horizontal
        policy: ScrollBar.AlwaysOn
        visible: !editor.isWrapping && editor.horizontalSize < 1
        size: editor.horizontalSize
        position: editor.horizontalPosition
        onPositionChanged: if (pressed) editor.horizontalPosition = position
    }
}
