import Foundation
import Darwin

/// Unix socket 桥：hook CLI 把 JSON 发进来，返回 directive。失败时一律回 "{}"（fail-open）。
final class HookServer {
    static let shared = HookServer()

    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private weak var store: AISessionStore?

    static var socketPath: String {
        NSHomeDirectory() + "/Library/Application Support/Notch/hooks.sock"
    }

    func start(store: AISessionStore) {
        self.store = store
        let path = Self.socketPath
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        unlink(path)

        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathLen = min(path.utf8.count, 103)  // macOS sun_path 上限 104，留 1 个 \0
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            path.withCString { src in
                memcpy(buf.baseAddress, src, pathLen)
            }
        }
        let addrLen = socklen_t(MemoryLayout.offset(of: \sockaddr_un.sun_path)! + pathLen + 1)
        guard bind(fd, withUnsafePointer(to: &addr) { UnsafeRawPointer($0).assumingMemoryBound(to: sockaddr.self) }, addrLen) == 0 else {
            close(fd); fd = -1; return
        }
        guard listen(fd, 16) == 0 else { close(fd); fd = -1; return }

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue.global(qos: .utility))
        src.setEventHandler { [weak self] in self?.acceptConnections() }
        src.resume()
        source = src
    }

    private func acceptConnections() {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 { return }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                self?.handle(client: client)
            }
        }
    }

    private func handle(client: Int32) {
        defer { close(client) }
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        // 读到换行（hook CLI 一行 JSON）或超时/断开。
        for _ in 0..<64 {
            let n = read(client, &buf, buf.count)
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
            if data.contains(0x0A) { break }
        }
        guard !data.isEmpty, let event = HookEvent.parse(data) else {
            _ = "{}\n".withCString { write(client, $0, strlen($0)) }
            return
        }
        guard let store = store else {
            _ = "{}\n".withCString { write(client, $0, strlen($0)) }
            return
        }
        let semaphore = DispatchSemaphore(value: 0)
        var response = "{}"
        Task { @MainActor in
            response = await store.handle(event)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 30) == .timedOut {
            response = "{}"  // 审批超时，fail-open 放行
        }
        let payload = response + "\n"
        _ = payload.withCString { write(client, $0, strlen($0)) }
    }
}
