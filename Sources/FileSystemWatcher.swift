import Foundation
import CoreServices

final class FileSystemWatcher {
    typealias Handler = (_ paths: [String], _ latestEventID: FSEventStreamEventId, _ needsBroaderScan: Bool) -> Void

    private var stream: FSEventStreamRef?
    private let handler: Handler

    init(
        paths: [String],
        sinceEventID: FSEventStreamEventId? = nil,
        handler: @escaping Handler
    ) {
        self.handler = handler

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, numEvents, eventPaths, eventFlags, eventIDs in
            guard let info else { return }
            let watcher = Unmanaged<FileSystemWatcher>.fromOpaque(info).takeUnretainedValue()

            let pointers = eventPaths.assumingMemoryBound(to: UnsafePointer<CChar>?.self)
            var changedPaths: [String] = []
            changedPaths.reserveCapacity(numEvents)
            var latestEventID: FSEventStreamEventId = 0
            var needsBroaderScan = false

            let broadFlags = UInt32(kFSEventStreamEventFlagMustScanSubDirs)
                | UInt32(kFSEventStreamEventFlagUserDropped)
                | UInt32(kFSEventStreamEventFlagKernelDropped)
                | UInt32(kFSEventStreamEventFlagEventIdsWrapped)

            for index in 0..<numEvents {
                if let pointer = pointers[index] {
                    changedPaths.append(String(cString: pointer))
                }
                if eventFlags[index] & broadFlags != 0 {
                    needsBroaderScan = true
                }
                latestEventID = max(latestEventID, eventIDs[index])
            }

            DispatchQueue.main.async {
                watcher.handler(changedPaths, latestEventID, needsBroaderScan)
            }
        }

        let flags = UInt32(kFSEventStreamCreateFlagFileEvents)
            | UInt32(kFSEventStreamCreateFlagIgnoreSelf)
            | UInt32(kFSEventStreamCreateFlagNoDefer)

        let since: FSEventStreamEventId
        if let sinceEventID, sinceEventID != 0 {
            since = sinceEventID
        } else {
            since = FSEventStreamEventId(kFSEventStreamEventIdSinceNow)
        }

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            since,
            0.8,
            flags
        ) else { return }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
