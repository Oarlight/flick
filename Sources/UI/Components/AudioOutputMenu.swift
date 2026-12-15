import AppKit
import CoreAudio

/// Native menu listing CoreAudio output devices; the current default is checked.
@MainActor
enum AudioOutputMenu {
    @MainActor
    private final class Target: NSObject {
        @objc func select(_ sender: NSMenuItem) {
            guard let id = sender.representedObject as? AudioDeviceID else { return }
            if AudioDeviceService.setDefaultOutputDevice(id) {
                HUDToastController.shared.show(icon: "hifispeaker.fill", message: "已切换到 \(sender.title)", style: .success)
            } else {
                HUDToastController.shared.show(icon: "exclamationmark.triangle.fill", message: "切换音频设备失败", style: .error)
            }
        }
    }

    static func present(at point: CGPoint) {
        let devices = AudioDeviceService.listOutputDevices()
        guard !devices.isEmpty else {
            HUDToastController.shared.show(icon: "speaker.slash.fill", message: "没有可用的音频输出设备")
            return
        }
        let target = Target()
        let menu = NSMenu(title: "音频输出")
        let header = NSMenuItem(title: "音频输出", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for device in devices {
            let item = NSMenuItem(title: device.name, action: #selector(Target.select(_:)), keyEquivalent: "")
            item.target = target
            item.representedObject = device.id
            item.state = device.isDefault ? .on : .off
            item.image = NSImage(systemSymbolName: device.name.localizedCaseInsensitiveContains("airpods") ? "airpodspro" : "hifispeaker", accessibilityDescription: nil)
            menu.addItem(item)
        }
        // popUp blocks until the menu closes, so `target` stays alive for the selection callback.
        withExtendedLifetime(target) {
            _ = menu.popUp(positioning: nil, at: point, in: nil)
        }
    }
}
