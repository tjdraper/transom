// A sample of QML, for the tests.
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick 2.15
import QtQuick.Controls
import QtQuick.Layouts 1.3 as Layouts
import "shapes.js" as Shapes

/* A list of made-up orders. */
ApplicationWindow {
    id: root

    enum Status { Pending, Shipped = 4 }

    property int count: 0x1F
    property real total: 1.5e3
    property string title: qsTr("Orders \"today\"\n")
    property var items: [{ name: 'tea', price: 3 }]
    property list<Item> extras
    readonly property color accent: "#3366ff"
    default property alias content: column.data
    required property QtObject model

    signal picked(string name, int index)
    signal cleared

    width: 640; height: 480
    visible: true
    color: Qt.rgba(0, 0, 0, 1)

    onPicked: (name, index) => console.log(`picked ${name} at ${index + 1}`)

    function sum(list: var, scale: real): real {
        let result = 0;
        for (const item of list) {
            result += item.price * scale;
        }
        return result > 0 ? result : NaN;
    }

    component OrderRow: Rectangle {
        required property int index
        implicitHeight: 24
    }

    Layouts.ColumnLayout {
        id: column
        anchors {
            fill: parent
            margins: 8
        }

        Text {
            Layout.fillWidth: true
            anchors.centerIn: parent
            font.pixelSize: 14
            horizontalAlignment: Text.AlignHCenter
            text: root.title + Shapes.area(2) // inline
        }

        Repeater {
            model: root.items
            delegate: OrderRow {
                Behavior on opacity {
                    NumberAnimation { duration: 200 }
                }
                NumberAnimation on x { to: 50; running: false }
            }
        }
    }

    Connections {
        target: root
        function onCleared() {
            if (root.count === null || !/^\d+$/.test(root.title)) {
                root.count = undefined;
            }
        }
    }

    states: [
        State { name: "empty"; when: root.count == 0 }
    ]
}
