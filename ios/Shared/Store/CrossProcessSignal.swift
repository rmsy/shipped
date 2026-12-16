// CrossProcessSignal.swift
import Foundation

/// Tells every other process with the store open that it changed, with a
/// Darwin notification named for the store's folder. The notification
/// carries nothing: the receiver reads the change counts to see which
/// domains moved, and whether the change was its own. The callback runs on
/// the main thread.
final class CrossProcessSignal: @unchecked Sendable {
    let name: String
    private let received: @Sendable () -> Void

    init(directory: URL, received: @escaping @Sendable () -> Void) {
        name = "me.isaacmoore.shipped.store.\(Self.stableHash(directory.path))"
        self.received = received
        #if canImport(Darwin)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<CrossProcessSignal>.fromOpaque(observer).takeUnretainedValue().received()
            },
            name as CFString,
            nil,
            .deliverImmediately
        )
        #endif
    }

    deinit {
        #if canImport(Darwin)
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                                Unmanaged.passUnretained(self).toOpaque())
        #endif
    }

    func post() {
        #if canImport(Darwin)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name as CFString), nil, nil, true)
        #endif
    }

    /// FNV-1a: the same in every process, unlike `hashValue`.
    static func stableHash(_ string: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
