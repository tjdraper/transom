import QtQuick
import Transom

Window {
    id: window

    width: 640
    height: 400
    minimumWidth: 320
    minimumHeight: 240
    visible: true
    title: qsTr("Transom")
    color: palette.window

    Placeholder {
        id: placeholder
    }

    Column {
        anchors.centerIn: parent
        spacing: 8

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Transom")
            color: window.palette.windowText
            font.pixelSize: 28
        }

        Text {
            objectName: "message"
            anchors.horizontalCenter: parent.horizontalCenter
            horizontalAlignment: Text.AlignHCenter
            text: placeholder.message
            textFormat: Text.PlainText
            color: window.palette.windowText
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Protocol %1").arg(placeholder.protocolVersion)
            color: window.palette.windowText
            font.pixelSize: 11
        }
    }
}
