import Foundation
import IOKit.ps

/// Tracks whether the Mac runs on battery and whether Low Power Mode is on.
final class PowerMonitor: ObservableObject {
    @Published private(set) var onBattery = false
    @Published private(set) var lowPowerMode = false

    private var runLoopSource: CFRunLoopSource?

    init() {
        refresh()

        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { monitor.refresh() }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }

        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        var battery = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() {
            battery = (type as String) == "Battery Power"
        }
        if battery != onBattery { onBattery = battery }
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled
        if lpm != lowPowerMode { lowPowerMode = lpm }
    }
}
