import Foundation

// A tiny gRPC client: just enough HTTP/2 to talk to the emulator on this Mac.
// gRPC is HTTP/2 POST requests whose bodies are protobuf messages, each with a 5-byte length header.
final class GRPC {
    private var socketFD: Int32 = -1
    private let token: String
    private let sendQueue = DispatchQueue(label: "octothumb.grpc.send", qos: .userInteractive)
    private let window = NSCondition()          // how many bytes the emulator is ready to receive
    private var connectionWindow = 65535
    private var streamWindow: [UInt32: Int] = [:]
    private var initialWindow = 65535
    private let lock = NSLock()
    private var handlers: [UInt32: (Data) -> Void] = [:]
    private var buffers: [UInt32: Data] = [:]
    private var nextStream: UInt32 = 1
    private var closed = false
    var onClose: (() -> Void)?

    init?(port: UInt16, token: String) {
        self.token = token
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, 4) // send small messages at once
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0 else { Darwin.close(fd); return nil }
        socketFD = fd
        write(Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8))
        write(frame(type: 4, flags: 0, stream: 0, Data([0, 1, 0, 0, 0, 0]))) // no header compression table
        write(frame(type: 8, flags: 0, stream: 0, big(1 << 30)))
        let reader = Thread { [weak self] in self?.readLoop() }
        reader.qualityOfService = .userInteractive
        reader.start()
    }

    // Opens a call. Send messages with send(); replies arrive in onMessage on the reader thread.
    func open(_ method: String, onMessage: @escaping (Data) -> Void = { _ in }) -> UInt32 {
        lock.lock()
        let id = nextStream; nextStream += 2
        handlers[id] = onMessage; buffers[id] = Data()
        lock.unlock()
        window.lock(); streamWindow[id] = initialWindow; window.unlock()
        var head = Data([0x83, 0x86]) // POST, http
        for (name, value) in [(":path", "/android.emulation.control.EmulatorController/" + method), (":authority", "127.0.0.1"),
                              ("content-type", "application/grpc"), ("te", "trailers"), ("authorization", "Bearer " + token)] {
            head.append(0); head.append(headerText(name)); head.append(headerText(value))
        }
        sendQueue.async { self.write(self.frame(type: 1, flags: 4, stream: id, head)) }
        return id
    }

    func send(_ stream: UInt32, _ message: Message, last: Bool = false) {
        var body = Data([0]); body.append(big(UInt32(message.bytes.count))); body.append(message.bytes)
        sendQueue.async {
            self.window.lock()
            while !self.closed && (self.connectionWindow < body.count || self.streamWindow[stream, default: 0] < body.count) { self.window.wait() }
            self.connectionWindow -= body.count; self.streamWindow[stream, default: 0] -= body.count
            self.window.unlock()
            self.write(self.frame(type: 0, flags: last ? 1 : 0, stream: stream, body))
        }
    }

    // Ends a call that would go on for ever.
    func cancel(_ stream: UInt32) {
        lock.lock(); handlers[stream] = nil; buffers[stream] = nil; lock.unlock()
        sendQueue.async { self.write(self.frame(type: 3, flags: 0, stream: stream, self.big(8))) }
    }

    func flush() { sendQueue.sync {} }
    func close() { if socketFD >= 0 { shutdown(socketFD, SHUT_RDWR) } }

    private func big(_ v: UInt32) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }

    private func headerText(_ s: String) -> Data {
        let text = Data(s.utf8)
        var out = Data()
        if text.count < 127 { out.append(UInt8(text.count)) } else {
            out.append(127)
            var rest = text.count - 127
            while rest > 127 { out.append(UInt8(rest & 127) | 128); rest >>= 7 }
            out.append(UInt8(rest))
        }
        return out + text
    }

    private func frame(type: UInt8, flags: UInt8, stream: UInt32, _ payload: Data) -> Data {
        var out = big(UInt32(payload.count)).dropFirst() + Data([type, flags])
        out.append(big(stream)); out.append(payload)
        return Data(out)
    }

    private let writeLock = NSLock()
    private func write(_ data: Data) {
        writeLock.lock(); defer { writeLock.unlock() }
        data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = Darwin.send(socketFD, raw.baseAddress! + sent, raw.count - sent, 0)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { return } // the reader notices the closed connection
                sent += n
            }
        }
    }

    private func read(_ count: Int) -> Data? {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            var got = 0
            while got < count {
                let n = recv(socketFD, raw.baseAddress! + got, count - got, 0)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { return false }
                got += n
            }
            return true
        }
        return ok ? data : nil
    }

    private func number(_ d: Data, _ at: Int, _ count: Int) -> Int {
        d.dropFirst(at).prefix(count).reduce(0) { $0 << 8 | Int($1) }
    }

    private func readLoop() {
        while let head = read(9) {
            let length = number(head, 0, 3), type = head[3], flags = head[4]
            let stream = UInt32(number(head, 5, 4) & 0x7fffffff)
            guard let payload = read(length) else { break }
            switch type {
            case 0: // message bytes
                receive(stream, payload)
                if length > 0 { // tell the emulator we have room for more
                    write(frame(type: 8, flags: 0, stream: 0, big(UInt32(length))))
                    if flags & 1 == 0 { write(frame(type: 8, flags: 0, stream: stream, big(UInt32(length)))) }
                }
            case 4 where flags & 1 == 0: // settings
                window.lock()
                for i in stride(from: 0, to: length - 5, by: 6) where number(payload, i, 2) == 4 {
                    let size = number(payload, i + 2, 4), change = size - initialWindow
                    initialWindow = size
                    for id in streamWindow.keys { streamWindow[id]! += change }
                }
                window.broadcast(); window.unlock()
                write(frame(type: 4, flags: 1, stream: 0, Data()))
            case 6 where flags & 1 == 0: write(frame(type: 6, flags: 1, stream: 0, payload)) // ping
            case 8: // the emulator has room for more
                window.lock()
                let more = number(payload, 0, 4) & 0x7fffffff
                if stream == 0 { connectionWindow += more } else { streamWindow[stream, default: 0] += more }
                window.broadcast(); window.unlock()
            default: break
            }
        }
        window.lock(); closed = true; window.broadcast(); window.unlock()
        writeLock.lock(); Darwin.close(socketFD); socketFD = -1; writeLock.unlock()
        onClose?()
    }

    private func receive(_ stream: UInt32, _ payload: Data) {
        lock.lock()
        guard let handler = handlers[stream] else { lock.unlock(); return }
        var buffer = buffers[stream] ?? Data()
        lock.unlock()
        buffer.append(payload)
        while buffer.count >= 5 {
            let size = number(buffer, 1, 4)
            guard buffer.count >= 5 + size else { break }
            handler(Data(buffer.dropFirst(5).prefix(size)))
            buffer = Data(buffer.dropFirst(5 + size))
        }
        lock.lock(); if handlers[stream] != nil { buffers[stream] = buffer }; lock.unlock()
    }
}
