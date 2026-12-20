import Foundation
import AppKit
import IOKit
import IOKit.ps
import CoreGraphics
import PowerPuzzleCore

// MARK: - C 回调（必须不捕获上下文）

private func powerSourceChangedCallback(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        monitor.handlePowerSourceChange()
    }
}

private func clamshellChangedCallback(
    _ context: UnsafeMutableRawPointer?,
    _ service: io_service_t,
    _ messageType: UInt32,
    _ messageArgument: UnsafeMutableRawPointer?
) {
    guard let context else { return }
    let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        monitor.handleClamshellChange()
    }
}

private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    let monitor = Unmanaged<PowerMonitor>.fromOpaque(userInfo).takeUnretainedValue()
    DispatchQueue.main.async {
        monitor.handleDisplayChange(displayID: display, flags: flags)
    }
}

// MARK: - 状态监听

final class PowerMonitor {
    enum ChangeReason: String {
        case powerSource
        case clamshell
        case display
        case wake
        case screensWake
        case sleep
        case sessionBecameActive
        case periodicCheck
    }

    struct Snapshot {
        let state: PowerState
        let batteryPercent: Int?
        let isCharging: Bool
        let appleClamshellState: Bool?
        let appleClamshellCausesSleep: Bool?
        let externalDisplayCount: Int
    }

    var onChange: ((ChangeReason) -> Void)?

    private var started = false
    private var powerRunLoopSource: CFRunLoopSource?
    private var notifyPort: IONotificationPortRef?
    private var rootDomain: io_service_t = 0
    private var interestNotification: io_object_t = 0
    private var workspaceObservers: [NSObjectProtocol] = []
    private var displayCallbackRegistered = false

    // MARK: 生命周期

    func start() {
        guard !started else { return }
        started = true
        installPowerSourceNotification()
        installClamshellNotification()
        installDisplayNotification()
        installWorkspaceNotifications()
    }

    deinit {
        if displayCallbackRegistered {
            CGDisplayRemoveReconfigurationCallback(
                displayReconfigurationCallback,
                Unmanaged.passUnretained(self).toOpaque()
            )
        }
        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        if interestNotification != 0 {
            IOObjectRelease(interestNotification)
        }
        if rootDomain != 0 {
            IOObjectRelease(rootDomain)
        }
        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
        }
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: 订阅

    private func installPowerSourceNotification() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource(powerSourceChangedCallback, context)?.takeRetainedValue() else {
            return
        }
        powerRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func installClamshellNotification() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let matching = IOServiceMatching("IOPMrootDomain")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return }
        rootDomain = service

        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        if let source = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }

        var notification: io_object_t = 0
        let result = IOServiceAddInterestNotification(
            port,
            service,
            kIOGeneralInterest,
            clamshellChangedCallback,
            context,
            &notification
        )
        if result == KERN_SUCCESS {
            interestNotification = notification
        }
    }

    private func installDisplayNotification() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let result = CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, context)
        if result == .success {
            displayCallbackRegistered = true
        }
    }

    private func installWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [(NSNotification.Name, ChangeReason)] = [
            (NSWorkspace.didWakeNotification, .wake),
            (NSWorkspace.willSleepNotification, .sleep),
            (NSWorkspace.screensDidWakeNotification, .screensWake),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionBecameActive)
        ]
        for (name, reason) in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.onChange?(reason)
            }
            workspaceObservers.append(token)
        }
    }

    // MARK: 事件转发

    func handlePowerSourceChange() {
        onChange?(.powerSource)
    }

    func handleClamshellChange() {
        onChange?(.clamshell)
    }

    func handleDisplayChange(displayID: CGDirectDisplayID, flags: CGDisplayChangeSummaryFlags) {
        if flags.contains(.beginConfigurationFlag) { return }
        onChange?(.display)
    }

    // MARK: 读取状态

    func readSnapshot() -> Snapshot {
        let power = readPowerInfo()
        let clamshell = readClamshellInfo()
        let external = readExternalDisplayInfo()

        let state = PowerState(
            power: power.onAC ? .ac : .battery,
            lid: clamshell.state ?? .open,
            hasExternalDisplay: external.count > 0
        )
        return Snapshot(
            state: state,
            batteryPercent: power.percent,
            isCharging: power.isCharging,
            appleClamshellState: clamshell.state == nil ? nil : clamshell.state == .closed,
            appleClamshellCausesSleep: clamshell.causesSleep,
            externalDisplayCount: external.count
        )
    }

    // MARK: IOKit 读取

    private func readPowerInfo() -> (onAC: Bool, percent: Int?, isCharging: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return (true, nil, false)
        }
        guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return (true, nil, false)
        }

        var onAC = true
        var percent: Int?
        var isCharging = false
        var foundInternalBattery = false

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = description[kIOPSTypeKey as String] as? String
            guard type == (kIOPSInternalBatteryType as String) else { continue }
            foundInternalBattery = true

            if let state = description[kIOPSPowerSourceStateKey as String] as? String {
                onAC = state == (kIOPSACPowerValue as String)
            }
            if let current = description[kIOPSCurrentCapacityKey as String] as? NSNumber {
                percent = min(100, max(0, current.intValue))
            }
            if let charging = description[kIOPSIsChargingKey as String] as? NSNumber {
                isCharging = charging.boolValue
            }
        }

        if !foundInternalBattery {
            // 不是笔记本或暂时读不到电池时，不阻塞判断：默认按插电处理。
            return (onAC, nil, false)
        }
        return (onAC, percent, isCharging)
    }

    private func readClamshellInfo() -> (state: LidState?, causesSleep: Bool?) {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard entry != 0 else { return (nil, nil) }
        defer { IOObjectRelease(entry) }

        let state = readBoolProperty(of: entry, key: "AppleClamshellState")
        let causesSleep = readBoolProperty(of: entry, key: "AppleClamshellCausesSleep")
        return (state.map { $0 ? .closed : .open }, causesSleep)
    }

    private func readBoolProperty(of entry: io_service_t, key: String) -> Bool? {
        guard let value = IORegistryEntryCreateCFProperty(
            entry,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }
        if let boolValue = value as? Bool {
            return boolValue
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    private func readExternalDisplayInfo() -> (count: Int, ids: [CGDirectDisplayID]) {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return (0, [])
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        var actual: UInt32 = 0
        guard CGGetOnlineDisplayList(count, &displays, &actual) == .success else {
            return (0, [])
        }
        let ids = Array(displays.prefix(Int(actual)))
        let external = ids.filter { CGDisplayIsBuiltin($0) == 0 }
        return (external.count, external)
    }
}
