import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {

    override func awakeFromNib() {
        let flutterViewController = FlutterViewController()
        let windowFrame = self.frame

        self.contentViewController = flutterViewController
        self.setFrame(windowFrame, display: true)

        RegisterGeneratedPlugins(registry: flutterViewController)

        // 用于复现 Bug
        // .inActiveApp：偶尔出现 hover 不响应
        // .always：目前测试可以绕过问题
        flutterViewController.mouseTrackingMode = .inActiveApp

        super.awakeFromNib()
    }

    // MARK: - 原生鼠标事件

    override func sendEvent(_ event: NSEvent) {

        // Option + Shift + 鼠标左键松开：
        // 手动尝试激活 App 和窗口
        let shouldActivate =
            event.type == .leftMouseUp &&
            event.modifierFlags.contains(.option) &&
            event.modifierFlags.contains(.shift)

        // 正常交给 AppKit / Flutter 处理
        super.sendEvent(event)

        guard shouldActivate else { return }

        // 仅用于诊断：旧式激活方式
        // 在较新 macOS 中已弃用
        _ = NSRunningApplication.current.activate(
            options: [.activateIgnoringOtherApps]
        )

        // 尝试让窗口成为 Key Window
        self.makeKeyAndOrderFront(nil)
    }
}