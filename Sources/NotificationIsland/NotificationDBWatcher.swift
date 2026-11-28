import Foundation
import Dispatch

/// 监听通知库 WAL 变化，触发实时刷新（比 5 秒轮询更及时）。
/// 用 DispatchSource 而非 FSEvents：单文件监听更简单，且 usernoted 写 WAL 时会触发 .write。
final class NotificationDBWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var debounceWork: DispatchWorkItem?
    private let queue = DispatchQueue(label: "notch.dbwatch", qos: .utility)
    var onChange: (() -> Void)?

    func start() {
        let path = NotificationReader.dbWALPath
        fd = open(path, O_RDONLY)
        guard fd >= 0 else {
            Log.warn("WAL 监听失败，文件不可读: \(path)")
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: queue
        )
        src.setEventHandler { [weak self] in
            // 通知可能连续写多次，防抖 0.4 秒再刷新。
            self?.debounceWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.onChange?()
            }
            self?.debounceWork = work
            self?.queue.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
        src.setCancelHandler { [weak self] in
            if let fd = self?.fd, fd >= 0 { close(fd) }
            self?.fd = -1
        }
        src.resume()
        source = src
    }

    func stop() {
        source?.cancel()
        source = nil
    }
}
