import AppKit
import PowerPuzzleCore

// 同一个 App 只运行一个实例。登录自启的 LaunchAgent 再次拉起时，
// 若已有实例在运行则直接退出，避免两个进程同时写 pmset。
MainActor.assumeIsolated {
    if let bundleID = Bundle.main.bundleIdentifier {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != getpid() }
        if !others.isEmpty {
            exit(0)
        }
    }

    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.setActivationPolicy(.accessory)
    application.run()
}
