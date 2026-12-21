import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_label0: label0.text
    property alias cfg_label1: label1.text
    property alias cfg_command: command.text
    property alias cfg_debug: debug.checked

    Kirigami.FormLayout {
        QQC2.TextField { id: label0; Kirigami.FormData.label: i18n("Name of KVM device 1 (value 0):") }
        QQC2.TextField { id: label1; Kirigami.FormData.label: i18n("Name of KVM device 2 (value 1):") }
        QQC2.TextField { id: command; Kirigami.FormData.label: i18n("gbmonctl command:") }
        QQC2.CheckBox {
            id: debug
            Kirigami.FormData.label: i18n("Debugging:")
            text: i18n("Log to ~/.local/state/gbmonctl/debug.log and the journal")
        }
    }
}
