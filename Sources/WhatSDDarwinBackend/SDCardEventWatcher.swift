import Foundation
import DiskArbitration

/// Fires a handler when disk hardware changes: an SD card inserted or ejected
/// (whole-disk media appears/disappears) or a volume mounted/unmounted. This
/// lets the UI refresh on real events instead of polling on a fast timer.
///
/// DiskArbitration delivers callbacks on the dispatch queue we set (main here).
/// Register/teardown are paired; the watcher must outlive its session, which the
/// owner (CardStore, a long-lived @StateObject) guarantees.
public final class SDCardEventWatcher {
    private var session: DASession?
    private let handler: () -> Void

    public init(onChange handler: @escaping () -> Void) {
        self.handler = handler
    }

    public func start() {
        guard session == nil, let session = DASessionCreate(kCFAllocatorDefault) else { return }
        self.session = session

        let context = Unmanaged.passUnretained(self).toOpaque()

        // Card insert / eject (whole-disk media appears / disappears). On
        // registration these also replay current disks, which just triggers a
        // harmless initial refresh.
        DARegisterDiskAppearedCallback(session, nil, { _, ctx in
            SDCardEventWatcher.invoke(ctx)
        }, context)
        DARegisterDiskDisappearedCallback(session, nil, { _, ctx in
            SDCardEventWatcher.invoke(ctx)
        }, context)

        // Volume mount / unmount (so the volume list and free space update).
        let watchKeys = [kDADiskDescriptionVolumePathKey] as CFArray
        DARegisterDiskDescriptionChangedCallback(session, nil, watchKeys, { _, _, ctx in
            SDCardEventWatcher.invoke(ctx)
        }, context)

        DASessionSetDispatchQueue(session, DispatchQueue.main)
    }

    public func stop() {
        guard let session else { return }
        DASessionSetDispatchQueue(session, nil)
        self.session = nil
    }

    private static func invoke(_ context: UnsafeMutableRawPointer?) {
        guard let context else { return }
        Unmanaged<SDCardEventWatcher>.fromOpaque(context).takeUnretainedValue().handler()
    }

    deinit {
        stop()
    }
}
