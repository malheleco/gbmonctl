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

    // Exit code 3: the monitor's HID device (0bda:1100) is not visible, i.e. the
    // KVM routes USB to another computer.
    readonly property int exitNotFound: 3
    // Only read the extra values while the popup is open.
    readonly property string readProps: expanded ? "kvm-switch,input,volume -usb" : "kvm-switch"
    readonly property string probeCmd: cmdBase + " -get " + readProps
    property bool present: false
    property var values: ({})
    // USB devices on the monitor's hub: [{kind, name, id}], read while expanded
    property var usbDevices: []

    readonly property var kindInfo: ({
        audio: [i18n("Audio device"), "audio-card"],
        keyboard: [i18n("Keyboard"), "input-keyboard"],
        mouse: [i18n("Mouse"), "input-mouse"],
        camera: [i18n("Webcam"), "camera-web"],
        storage: [i18n("Storage"), "drive-removable-media-usb"],
        wireless: [i18n("Wireless adapter"), "network-wireless"],
        network: [i18n("Network adapter"), "network-wired"],
        printer: [i18n("Printer"), "printer"],
        input: [i18n("Input device"), "input-tablet"],
        device: [i18n("USB device"), "drive-removable-media"]
    })
    property string lastError: ""
    readonly property var labels: [Plasmoid.configuration.label0, Plasmoid.configuration.label1]
    readonly property int activeKvm: present && values["kvm-switch"] !== undefined ? values["kvm-switch"] : -1

    // VCP 0x60 values on the M32Q. Only USB-C (16) is confirmed; the others
    // follow the MCCS numbering.
    readonly property var inputNames: ({ 15: "DisplayPort", 16: "USB-C", 17: "HDMI 1", 18: "HDMI 2" })

    Plasmoid.icon: "video-display"
    Plasmoid.status: present ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus
    toolTipMainText: i18n("Monitor KVM")
    toolTipSubText: lastError !== "" ? lastError
        : activeKvm >= 0 ? i18n("Connected to %1", labels[activeKvm])
        : i18n("Monitor USB hub is not connected to this computer")

    // The trailing comment makes each command string unique, so the
    // executable engine runs it even if an identical one is still connected.
    function run(cmd) {
        debugLog("run: " + cmd)
        runner.connectSource(cmd + " # " + Date.now())
    }

    // Shows up in the journal: journalctl --user -f | grep gbmonkvm
    function debugLog(msg) {
        if (debug) {
            console.warn("gbmonkvm: " + msg)
        }
    }

    function lastLine(text) {
        return (text || "").trim().split("\n").pop()
    }

    function setProp(prop, val) {
        lastError = ""
        run(cmdBase + " -prop " + prop + " -val " + val)
    }

    function switchTo(n) {
        debugLog("switchTo(" + n + "): present=" + present + " activeKvm=" + activeKvm
                 + " values=" + JSON.stringify(values))
        setProp("kvm-switch", n)
        root.expanded = false
    }

    function inputText(v) {
        return inputNames[v] ?? "0x" + v.toString(16).padStart(2, "0")
    }

    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    // Global shortcut actions for kglobalaccel, named after the device labels.
    // Bindings are keyed by file and action id, so renaming keeps them.
    function writeShortcuts() {
        const cmd = cmdBase
        const lines = ["[Desktop Entry]", "Type=Application", "Name=Monitor KVM", "Icon=video-display",
                       "Actions=KvmDevice0;KvmDevice1", "StartupNotify=false",
                       "X-KDE-GlobalShortcutType=Service"].map(shellQuote)
        for (const n of [0, 1]) {
            lines.push(shellQuote(""), shellQuote("[Desktop Action KvmDevice" + n + "]"),
                       shellQuote("Name=" + i18n("Switch monitor to %1", labels[n]).replace(/\n/g, " ")),
                       // double quotes: $HOME etc. in the command expand when the file is written
                       '"Exec=' + cmd + ' -prop kvm-switch -val ' + n + '"')
        }
        run('d="${XDG_DATA_HOME:-$HOME/.local/share}/kglobalaccel" && mkdir -p "$d" && printf "%s\\n" '
            + lines.join(" ") + ' > "$d/.gbmonkvm.tmp" && mv "$d/.gbmonkvm.tmp" "$d/de.malheleco.gbmonkvm.desktop"')
    }

    readonly property string command: Plasmoid.configuration.command
    readonly property bool debug: Plasmoid.configuration.debug
    readonly property string cmdBase: command + (debug ? " -v" : "")
    Component.onCompleted: {
        debugLog("started, command=" + cmdBase)
        writeShortcuts()
    }
    onLabelsChanged: writeShortcuts()
    onCmdBaseChanged: writeShortcuts()
    onPresentChanged: debugLog("present=" + present)
    onActiveKvmChanged: debugLog("activeKvm=" + activeKvm)

    P5Support.DataSource {
        engine: "executable"
        connectedSources: [root.probeCmd]
        interval: 5000
        onNewData: (source, data) => {
            const code = data["exit code"]
            if (code !== 0) {
                root.debugLog("poll exit " + code + ": " + (data.stderr || "").trim().split("\n").slice(-3).join(" | "))
            }
            root.present = code === 0
            if (code === 0) {
                const v = {}
                const usb = []
                for (const line of data.stdout.trim().split("\n")) {
                    const i = line.indexOf("=")
                    const k = line.slice(0, i)
                    const val = line.slice(i + 1)
                    if (k === "usb") {
                        const [kind, name, id] = val.split("\t")
                        usb.push({ kind, name, id })
                    } else if (k !== "") {
                        v[k] = parseInt(val)
                    }
                }
                root.values = Object.assign({}, root.values, v)
                if (source.includes(" -usb")) {
                    root.usbDevices = usb
                }
                root.lastError = ""
            } else if (code !== root.exitNotFound) {
                root.lastError = root.lastLine(data.stderr || data.stdout) || i18n("gbmonctl failed")
            }
        }
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => {
            root.debugLog("done (exit " + data["exit code"] + "): " + source
                          + "\n" + (data.stderr || "").trim())
            if (data["exit code"] !== 0) {
                console.warn("gbmonkvm: command failed (exit " + data["exit code"] + "): " + source
                             + "\n" + (data.stderr || data.stdout || "").trim())
                root.lastError = root.lastLine(data.stderr || data.stdout) || i18n("gbmonctl failed")
            }
            disconnectSource(source)
        }
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: root.labels[0]
            icon.name: "computer"
            enabled: root.present && root.activeKvm !== 0
            onTriggered: root.switchTo(0)
        },
        PlasmaCore.Action {
            text: root.labels[1]
            icon.name: "computer-laptop"
            enabled: root.present && root.activeKvm !== 1
            onTriggered: root.switchTo(1)
        }
    ]

    // A 0-100 slider bound to a monitor property. Writes are throttled, and
    // poll results are ignored briefly after a write so the knob doesn't jump.
    component PropSlider: RowLayout {
        id: row
        required property var host
        required property string prop
        required property string iconName
        property string toolTip
        property real lastSent: 0
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        Kirigami.Icon {
            source: row.iconName
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            PlasmaComponents3.ToolTip.text: row.toolTip
            PlasmaComponents3.ToolTip.visible: hover.hovered
            HoverHandler { id: hover }
        }
        PlasmaComponents3.Slider {
            id: slider
            Layout.fillWidth: true
            from: 0
            to: 100
            stepSize: 1
            value: row.host.values[row.prop] ?? 0
            onMoved: if (!throttle.running) throttle.start()
        }
        PlasmaComponents3.Label {
            text: i18n("%1%", Math.round(slider.value))
            horizontalAlignment: Text.AlignRight
            Layout.minimumWidth: Kirigami.Units.gridUnit * 2
        }
        Timer {
            id: throttle
            interval: 150
            onTriggered: {
                row.lastSent = Date.now()
                row.host.setProp(row.prop, Math.round(slider.value))
            }
        }
        Connections {
            target: row.host
            function onValuesChanged() {
                if (!slider.pressed && !throttle.running && Date.now() - row.lastSent > 2000) {
                    slider.value = row.host.values[row.prop] ?? 0
                }
            }
        }
    }

    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 16
        Layout.preferredHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        collapseMarginsHint: true

        contentItem: ColumnLayout {
            id: content
            spacing: Kirigami.Units.smallSpacing

            Repeater {
                model: 2
                PlasmaComponents3.ItemDelegate {
                    id: entry
                    required property int index
                    readonly property bool active: root.activeKvm === index
                    Layout.fillWidth: true
                    enabled: root.present && !active
                    onClicked: root.switchTo(index)

                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            source: entry.index === 0 ? "computer" : "computer-laptop"
                            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                        }
                        ColumnLayout {
                            spacing: 0
                            Layout.fillWidth: true
                            PlasmaComponents3.Label {
                                Layout.fillWidth: true
                                text: root.labels[entry.index]
                                elide: Text.ElideRight
                            }
                            PlasmaComponents3.Label {
                                Layout.fillWidth: true
                                text: entry.active ? i18n("Connected · this computer") : i18n("Click to switch")
                                font: Kirigami.Theme.smallFont
                                opacity: 0.7
                                visible: root.present
                            }
                        }
                        Kirigami.Icon {
                            source: "checkmark"
                            visible: entry.active
                            Layout.preferredWidth: Kirigami.Units.iconSizes.small
                            Layout.preferredHeight: Kirigami.Units.iconSizes.small
                        }
                    }
                }
            }

            Kirigami.Separator {
                Layout.fillWidth: true
                visible: root.present
            }

            ColumnLayout {
                Layout.margins: Kirigami.Units.smallSpacing
                Layout.fillWidth: true
                visible: root.present && root.values.input !== undefined
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        source: "video-display"
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    }
                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        text: root.values.input !== undefined ? i18n("Input: %1", root.inputText(root.values.input)) : ""
                    }
                }
                PropSlider { host: root; prop: "volume"; iconName: "audio-volume-high"; toolTip: i18n("Volume") }
            }

            Kirigami.Separator {
                Layout.fillWidth: true
                visible: root.present && root.usbDevices.length > 0
            }

            PlasmaExtras.Heading {
                Layout.leftMargin: Kirigami.Units.smallSpacing
                level: 5
                opacity: 0.7
                visible: root.present && root.usbDevices.length > 0
                text: i18n("Connected to the monitor")
            }

            Repeater {
                model: root.present ? root.usbDevices : []
                RowLayout {
                    id: usbRow
                    required property var modelData
                    readonly property var info: root.kindInfo[modelData.kind] ?? root.kindInfo.device
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    Layout.rightMargin: Kirigami.Units.smallSpacing
                    spacing: Kirigami.Units.largeSpacing

                    Kirigami.Icon {
                        source: usbRow.info[1]
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    }
                    PlasmaComponents3.Label {
                        Layout.fillWidth: true
                        text: usbRow.modelData.name
                        elide: Text.ElideRight
                    }
                    PlasmaComponents3.Label {
                        text: usbRow.info[0]
                        font: Kirigami.Theme.smallFont
                        opacity: 0.7
                    }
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

            // Keep everything packed at the top when the popup is taller.
            Item { Layout.fillHeight: true }
        }
    }
}
