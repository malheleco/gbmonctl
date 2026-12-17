import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // The monitor's control endpoint (Realtek HID 0bda:1100) only exists on the
    // computer the KVM currently routes USB to.
    readonly property string probeCmd:
        "grep -qs 'HID_ID=0003:00000BDA:00001100' /sys/class/hidraw/*/device/uevent && echo yes || echo no"
    property bool present: false
    property string lastError: ""
    readonly property var labels: [Plasmoid.configuration.label0, Plasmoid.configuration.label1]

    Plasmoid.icon: "video-display"
    Plasmoid.status: present ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus
    toolTipMainText: i18n("Monitor KVM")
    toolTipSubText: lastError !== "" ? lastError
        : present ? i18n("Click to switch the monitor to another computer")
        : i18n("Monitor USB hub is not connected to this computer")

    function switchTo(n) {
        lastError = ""
        runner.connectSource(Plasmoid.configuration.command + " -prop kvm-switch -val " + n)
        root.expanded = false
    }

    P5Support.DataSource {
        engine: "executable"
        connectedSources: [root.probeCmd]
        interval: 3000
        onNewData: (source, data) => root.present = data.stdout.trim() === "yes"
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => {
            if (data["exit code"] !== 0) {
                root.lastError = (data.stderr || data.stdout || "").trim() || i18n("gbmonctl failed")
            }
            disconnectSource(source)
        }
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: root.labels[0]
            icon.name: "computer"
            enabled: root.present
            onTriggered: root.switchTo(0)
        },
        PlasmaCore.Action {
            text: root.labels[1]
            icon.name: "computer-laptop"
            enabled: root.present
            onTriggered: root.switchTo(1)
        }
    ]

    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 14
        Layout.minimumHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        collapseMarginsHint: true

        header: PlasmaExtras.PlasmoidHeading {
            PlasmaExtras.Heading { level: 1; text: i18n("Switch monitor to") }
        }

        contentItem: ColumnLayout {
            id: content
            spacing: Kirigami.Units.smallSpacing

            Repeater {
                model: 2
                PlasmaComponents3.ItemDelegate {
                    required property int index
                    Layout.fillWidth: true
                    text: root.labels[index]
                    icon.name: index === 0 ? "computer" : "computer-laptop"
                    enabled: root.present
                    onClicked: root.switchTo(index)
                }
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: !root.present
                wrapMode: Text.Wrap
                opacity: 0.7
                text: i18n("The monitor's USB hub is not connected to this computer.")
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: root.lastError !== ""
                wrapMode: Text.Wrap
                color: Kirigami.Theme.negativeTextColor
                text: root.lastError
            }
        }
    }
}
