import Foundation

enum Paths {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".notchy")
    static let socket = dir.appendingPathComponent("notchy.sock").path
}

enum UnixSocket {
    static func address(_ path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            let n = min(bytes.count, buf.count - 1)
            for i in 0..<n { buf[i] = bytes[i] }
            buf[n] = 0
        }
        return addr
    }

    static func writeAll(_ fd: Int32, _ data: Data) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var off = 0
            while off < raw.count {
                let n = write(fd, base + off, raw.count - off)
                if n <= 0 { break }
                off += n
            }
        }
    }
}

enum HookClient {
    static func run() -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        // Re-serialise to a single line so the server can read up to "\n".
        var payload = input
        if let obj = try? JSONSerialization.jsonObject(with: input),
           let line = try? JSONSerialization.data(withJSONObject: obj) {
            payload = line
            // Debug trail: only the time and tool name, never the tool input.
            let tool = (obj as? [String: Any])?["tool_name"] as? String ?? "?"
            let entry = "\(ISO8601DateFormatter().string(from: Date())) \(tool)\n"
            let log = Paths.dir.appendingPathComponent("hook.log")
            if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(Data(entry.utf8)); try? h.close() }
            else { try? Data(entry.utf8).write(to: log) }
        }
        payload.append(0x0A)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { exit(0) }
        var addr = UnixSocket.address(Paths.socket)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard ok == 0 else { close(fd); exit(0) }   // app not running → terminal asks

        UnixSocket.writeAll(fd, payload)
        var tv = timeval(tv_sec: 600, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var out = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            out.append(buf, count: n)
        }
        close(fd)
        if !out.isEmpty { FileHandle.standardOutput.write(out) }
        exit(0)
    }
}
