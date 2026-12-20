import Foundation
import IOKit.hid
import os.log

/// Questions and answers with one Logitech device, or with those behind one receiver.
/// It sees every report of the interface it opens, and drops all that are not HID++.
@MainActor
final class LogitechHIDPPLink {
    let device: IOHIDDevice
    private let software: UInt8
    private let event: ([UInt8]) -> Void
    private nonisolated(unsafe) let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private let queue = DispatchQueue(label: "com.crisp.logitech", qos: .userInitiated)
    private var waiting: (request: [UInt8], done: CheckedContinuation<[UInt8]?, Never>)?
    private nonisolated static let log = Logger(subsystem: "com.crisp.app", category: "logitech")

    /// `software` tells this link's answers from another's on the same device.
    init?(_ device: IOHIDDevice, software: UInt8, event: @escaping ([UInt8]) -> Void) {
        self.device = device
        self.software = software
        self.event = event
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { context, _, _, _, _, bytes, count in
            guard let context, count >= 5, LogitechHIDPP.reportIDs.contains(bytes[0]) else { return }
            let report = Array(UnsafeBufferPointer(start: bytes, count: count))
            let link = Unmanaged<LogitechHIDPPLink>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { link.received(report) }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    deinit { buffer.deallocate() }

    /// Must be called before letting go of the link.
    func close() {
        finish(nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// One question at a time, nil if the device refuses or sleeps through it.
    func ask(_ index: UInt8, _ feature: UInt8, _ function: UInt8, _ arguments: [UInt8] = []) async -> [UInt8]? {
        while waiting != nil {
            guard !Task.isCancelled else { return nil }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        guard !Task.isCancelled else { return nil }
        let request = LogitechHIDPP.request(device: index, index: feature, function: function, arguments, software: software)
        let timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled { self?.finish(nil) }
        }
        defer { timeout.cancel() }
        nonisolated(unsafe) let target = device
        return await withCheckedContinuation { done in
            waiting = (request, done)
            queue.async {
                let result = Self.write(request, to: target)
                if result != kIOReturnSuccess {
                    Self.log.error("HID++ request failed: \(String(result, radix: 16), privacy: .public)")
                    Task { @MainActor in self.finish(nil) }
                }
            }
        }
    }

    /// Where the device keeps a feature in its own list, nil without it.
    func feature(_ feature: LogitechHIDPP.Feature, _ index: UInt8) async -> UInt8? {
        await ask(index, 0, 0, LogitechHIDPP.bytes(feature.rawValue))?.first.flatMap { $0 == 0 ? nil : $0 }
    }

    func name(_ index: UInt8) async -> String? {
        guard let feature = await feature(.name, index), let length = await ask(index, feature, 0)?.first, length > 0 else { return nil }
        var name: [UInt8] = []
        while name.count < Int(length), let part = await ask(index, feature, 1, [UInt8(name.count)])?.prefix(while: { $0 != 0 }),
              !part.isEmpty { name += part }
        return String(decoding: name.prefix(Int(length)), as: UTF8.self)
    }

    func isKeyboard(_ index: UInt8) async -> Bool {
        guard let feature = await feature(.name, index) else { return false }
        return await ask(index, feature, 2)?.first == 0
    }

    /// Quitting: no time to wait for the answer.
    func sendNow(_ report: [UInt8]) {
        nonisolated(unsafe) let target = device
        queue.sync { _ = Self.write(report, to: target) }
    }

    nonisolated static func write(_ report: [UInt8], to device: IOHIDDevice) -> IOReturn {
        IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(LogitechHIDPP.reportID), report, report.count)
    }

    private func finish(_ answer: [UInt8]?) {
        guard let waiting else { return }
        self.waiting = nil
        waiting.done.resume(returning: answer)
    }

    private func received(_ report: [UInt8]) {
        if let waiting {
            switch LogitechHIDPP.reply(report, to: waiting.request) {
            case .answer(let answer): return finish(answer)
            case .failed: return finish(nil)
            case .unrelated: break
            }
        }
        event(report)
    }
}
