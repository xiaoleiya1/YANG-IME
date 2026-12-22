import CryptoKit
import Darwin
import Foundation
import Security

/// P2P direct transport (iOS control end <-> Android
/// controlled end), contract shared with the Android and
/// server implementations:
///
/// - Signaling rides the existing relay WebSocket
///   (p2p_offer / p2p_answer / p2p_fail, handled in
///   RemoteSession); this file owns the UDP data plane.
/// - One BSD UDP socket does STUN, hole punching and data,
///   so the NAT mapping the STUN server observed is the
///   mapping the peer punches to. NWConnection cannot pin
///   the local port, hence raw Darwin sockets with a
///   dedicated poll thread (sendto/recvfrom, non-blocking).
/// - Keys: ephemeral P-256 ECDH, HKDF-SHA256
///   (salt = session id, 4 bytes big-endian;
///   info = "yang-p2p-v1"; 32 bytes) -> AES-GCM.
/// - Packet: 16-byte header
///   "YP" | ver 1 | type | sessionId u32BE | seq u32BE |
///   fragIdx u16BE | fragCount u16BE, then AES-GCM
///   ciphertext+tag with the header as AAD. Nonce is
///   [dir, 0,0,0, seq u32BE, fragIdx u16BE, type, 0];
///   iOS sends dir 1, Android dir 2, so a (seq, frag, type)
///   triple never repeats a nonce under one session key
///   as long as each side's seq only moves forward.
/// - Types: 1 hello, 2 hello_ack, 3 control (JSON),
///   4 frame fragment (JPEG slice), 5 ping (8-byte ms),
///   6 pong, 7 bye, 8 control_ack (4-byte acked seq).
///
/// IPv4 only: the STUN server, the WiFi host candidate and
/// the Android srflx candidate are all IPv4; IPv6
/// candidates from an answer are dropped by the caller.
struct P2PCandidate: Equatable {
    var ip: String
    var port: UInt16
}

enum P2PPacketType: UInt8 {
    case hello = 1
    case helloAck = 2
    case control = 3
    case frame = 4
    case ping = 5
    case pong = 6
    case bye = 7
    case controlAck = 8
}

struct P2PPacket {
    var type: P2PPacketType
    var seq: UInt32
    var fragIdx: UInt16
    var fragCount: UInt16
    var payload: Data
    var from: P2PCandidate
}

/// Threading: the receive thread polls the socket and calls
/// `onPacket` off the main actor (the owner hops). Sends may
/// come from any thread; a lock serializes fd access so the
/// receive thread can close the fd exactly once on exit
/// without a send racing a recycled fd number. Closing
/// writes to a self-pipe that wakes the poll; the receive
/// thread owns the final close of both fds.
final class P2PTransport: @unchecked Sendable {
    static let stunHost = "113.44.75.227"
    static let stunPort: UInt16 = 3478
    private static let stunMagic = Data("YANG-STUN-1".utf8)
    /// iOS -> Android nonce direction byte.
    private static let sendDir: UInt8 = 1
    /// Android -> iOS nonce direction byte.
    private static let recvDir: UInt8 = 2

    let sessionId: UInt32
    private let privateKey: P256.KeyAgreement.PrivateKey
    private let onPacket: (P2PPacket) -> Void

    private let lock = NSLock()
    private var fd: Int32 = -1
    private var wakeRead: Int32 = -1
    private var wakeWrite: Int32 = -1
    private var closed = false
    private var key: SymmetricKey?
    private var peer: P2PCandidate?
    private var seqCounter: UInt32 = 0
    private var stunNonce: Data?
    private var stunContinuation:
        CheckedContinuation<P2PCandidate?, Never>?

    private(set) var localPort: UInt16 = 0

    init(sessionId: UInt32,
         privateKey: P256.KeyAgreement.PrivateKey,
         onPacket: @escaping (P2PPacket) -> Void) {
        self.sessionId = sessionId
        self.privateKey = privateKey
        self.onPacket = onPacket
    }

    /// Our ephemeral public key, uncompressed point (65 B),
    /// for the p2p_offer `pubkey` field (base64 by caller).
    var publicKeyData: Data {
        privateKey.publicKey.x963Representation
    }

    // MARK: - Lifecycle

    /// Bind an ephemeral UDP port and start receiving.
    /// Returns the local port (host candidate port).
    func start() throws -> UInt16 {
        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { throw P2PError.socket }
        var rcvBuf: Int32 = 1 << 20
        setsockopt(sock, SOL_SOCKET, SO_RCVBUF, &rcvBuf,
                   socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = in_addr_t(0) // INADDR_ANY
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(sock, $0,
                     socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            Darwin.close(sock)
            throw P2PError.socket
        }
        var actual = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(sock, $0, &len)
            }
        }
        guard named == 0 else {
            Darwin.close(sock)
            throw P2PError.socket
        }
        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)
        var pipeFds: [Int32] = [-1, -1]
        guard pipe(&pipeFds) == 0 else {
            Darwin.close(sock)
            throw P2PError.socket
        }
        lock.lock()
        fd = sock
        wakeRead = pipeFds[0]
        wakeWrite = pipeFds[1]
        localPort = UInt16(bigEndian: actual.sin_port)
        lock.unlock()
        let thread = Thread { [self] in receiveLoop() }
        thread.name = "yang.p2p.udp"
        thread.stackSize = 512 * 1024
        thread.start()
        return localPort
    }

    /// Idempotent. Wakes the receive thread, which closes
    /// the socket; later sends are dropped.
    func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        let wake = wakeWrite
        let continuation = stunContinuation
        stunContinuation = nil
        stunNonce = nil
        lock.unlock()
        continuation?.resume(returning: nil)
        if wake >= 0 {
            var byte: UInt8 = 1
            _ = Darwin.write(wake, &byte, 1)
        }
    }

    var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    // MARK: - STUN

    /// Ask the server what our public mapping looks like:
    /// "YANG-STUN-1" + 4-byte nonce; the reply echoes the
    /// header + nonce followed by JSON {"ip","port"}.
    /// Retransmits inside the budget; nil on timeout.
    func stun(timeout: TimeInterval = 1.5) async
        -> P2PCandidate? {
        var nonce = Data(count: 4)
        let filled = nonce.withUnsafeMutableBytes { buf in
            SecRandomCopyBytes(kSecRandomDefault, 4,
                               buf.baseAddress!)
        }
        guard filled == errSecSuccess else { return nil }
        let payload = Self.stunMagic + nonce
        let server = P2PCandidate(ip: Self.stunHost,
                                  port: Self.stunPort)
        return await withCheckedContinuation { continuation in
            lock.lock()
            if closed || stunContinuation != nil {
                lock.unlock()
                continuation.resume(returning: nil)
                return
            }
            stunNonce = nonce
            stunContinuation = continuation
            lock.unlock()
            sendRaw(payload, to: server)
            // Two retransmits inside the 1.5s budget; the
            // deadline resumes nil if no reply landed.
            let queue = DispatchQueue.global(qos: .userInitiated)
            for delay in [0.4, 0.9] where delay < timeout {
                queue.asyncAfter(deadline: .now() + delay) {
                    [weak self] in
                    guard let self, self.stunPending(nonce)
                    else { return }
                    self.sendRaw(payload, to: server)
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) {
                [weak self] in
                self?.finishStun(nonce: nonce, result: nil)
            }
        }
    }

    private func stunPending(_ nonce: Data) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stunContinuation != nil && stunNonce == nonce
    }

    private func finishStun(nonce: Data,
                            result: P2PCandidate?) {
        lock.lock()
        guard stunNonce == nonce,
              let continuation = stunContinuation else {
            lock.unlock()
            return
        }
        stunContinuation = nil
        stunNonce = nil
        lock.unlock()
        continuation.resume(returning: result)
    }

    /// Host candidate address: this phone's WiFi IPv4 (en0).
    static func wifiIPv4() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list
        else { return nil }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let info = entry.pointee
            guard String(cString: info.ifa_name) == "en0",
                  info.ifa_flags & UInt32(IFF_UP) != 0,
                  let raw = info.ifa_addr,
                  raw.pointee.sa_family == sa_family_t(AF_INET)
            else { continue }
            var addr = raw.withMemoryRebound(
                to: sockaddr_in.self, capacity: 1) { $0.pointee }
            var text = [CChar](repeating: 0,
                               count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &addr.sin_addr, &text,
                            socklen_t(INET_ADDRSTRLEN)) != nil
            else { continue }
            let ip = String(cString: text)
            if ip != "0.0.0.0" { return ip }
        }
        return nil
    }

    // MARK: - Keys and peer

    /// Derive the session key from the answer's public key
    /// (x963 uncompressed point, base64-decoded by caller).
    func setPeerPublicKey(_ data: Data) throws {
        let peerKey = try P256.KeyAgreement.PublicKey(
            x963Representation: data)
        let secret = try privateKey
            .sharedSecretFromKeyAgreement(with: peerKey)
        var salt = Data()
        salt.appendBE(sessionId)
        let derived = secret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: Data("yang-p2p-v1".utf8),
            outputByteCount: 32)
        lock.lock()
        key = derived
        lock.unlock()
    }

    /// Lock the peer address (first valid hello/hello_ack
    /// source); data packets go there from then on.
    func lockPeer(_ candidate: P2PCandidate) {
        lock.lock()
        peer = candidate
        lock.unlock()
    }

    var lockedPeer: P2PCandidate? {
        lock.lock()
        defer { lock.unlock() }
        return peer
    }

    // MARK: - Sending

    func nextSeq() -> UInt32 {
        lock.lock()
        defer { lock.unlock() }
        seqCounter &+= 1
        return seqCounter
    }

    /// Encrypt one packet. Returns the wire bytes so a
    /// reliable control can resend the identical packet
    /// (same seq -> same nonce -> same ciphertext).
    func encrypt(type: P2PPacketType, payload: Data,
                 seq: UInt32, fragIdx: UInt16 = 0,
                 fragCount: UInt16 = 1) -> Data? {
        lock.lock()
        let sessionKey = key
        lock.unlock()
        guard let sessionKey else { return nil }
        var header = Data()
        header.append(contentsOf: [0x59, 0x50, 1, type.rawValue])
        header.appendBE(sessionId)
        header.appendBE(seq)
        header.appendBE(fragIdx)
        header.appendBE(fragCount)
        let nonceData = Self.nonce(dir: Self.sendDir, seq: seq,
                                   fragIdx: fragIdx, type: type)
        guard let nonce = try? AES.GCM.Nonce(data: nonceData),
              let sealed = try? AES.GCM.seal(
                payload, using: sessionKey, nonce: nonce,
                authenticating: header)
        else { return nil }
        return header + sealed.ciphertext + sealed.tag
    }

    /// Encrypt and send to the locked peer. Returns the
    /// seq used, or nil when there is no key/peer yet.
    @discardableResult
    func send(type: P2PPacketType, payload: Data,
              seq: UInt32? = nil) -> UInt32? {
        guard let peer = lockedPeer else { return nil }
        let usedSeq = seq ?? nextSeq()
        guard let wire = encrypt(type: type, payload: payload,
                                 seq: usedSeq) else { return nil }
        sendRaw(wire, to: peer)
        return usedSeq
    }

    /// Encrypt and send to explicit candidates (hello
    /// punching before the peer address is locked).
    func send(type: P2PPacketType, payload: Data,
              to candidates: [P2PCandidate]) {
        let seq = nextSeq()
        guard let wire = encrypt(type: type, payload: payload,
                                 seq: seq) else { return }
        for candidate in candidates {
            sendRaw(wire, to: candidate)
        }
    }

    func sendRaw(_ data: Data, to candidate: P2PCandidate) {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = candidate.port.bigEndian
        guard inet_pton(AF_INET, candidate.ip,
                        &addr.sin_addr) == 1 else { return }
        lock.lock()
        defer { lock.unlock() }
        guard !closed, fd >= 0 else { return }
        data.withUnsafeBytes { buf in
            guard let base = buf.baseAddress else { return }
            withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(
                    to: sockaddr.self, capacity: 1) {
                    _ = sendto(fd, base, data.count, 0, $0,
                               socklen_t(
                                MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    // MARK: - Receiving

    private func receiveLoop() {
        lock.lock()
        let sock = fd
        let wake = wakeRead
        lock.unlock()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            var fds = [
                pollfd(fd: sock, events: Int16(POLLIN),
                       revents: 0),
                pollfd(fd: wake, events: Int16(POLLIN),
                       revents: 0),
            ]
            let ready = poll(&fds, nfds_t(fds.count), 500)
            if fds[1].revents & Int16(POLLIN) != 0 { break }
            if isClosed { break }
            guard ready > 0,
                  fds[0].revents & Int16(POLLIN) != 0
            else {
                if fds[0].revents
                    & Int16(POLLERR | POLLHUP) != 0 { break }
                continue
            }
            // Drain the burst (frame fragments arrive in
            // clumps); the socket is non-blocking.
            while true {
                var from = sockaddr_in()
                var fromLen = socklen_t(
                    MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &from) {
                    ptr in
                    ptr.withMemoryRebound(
                        to: sockaddr.self, capacity: 1) {
                        recvfrom(sock, &buffer, buffer.count, 0,
                                 $0, &fromLen)
                    }
                }
                if count <= 0 { break }
                let data = Data(buffer[0..<count])
                var text = [CChar](
                    repeating: 0, count: Int(INET_ADDRSTRLEN))
                guard inet_ntop(AF_INET, &from.sin_addr, &text,
                                socklen_t(INET_ADDRSTRLEN))
                        != nil
                else { continue }
                let source = P2PCandidate(
                    ip: String(cString: text),
                    port: UInt16(bigEndian: from.sin_port))
                handleDatagram(data, from: source)
            }
        }
        lock.lock()
        let sockFd = fd
        let wakeR = wakeRead
        let wakeW = wakeWrite
        fd = -1
        wakeRead = -1
        wakeWrite = -1
        lock.unlock()
        if sockFd >= 0 { Darwin.close(sockFd) }
        if wakeR >= 0 { Darwin.close(wakeR) }
        if wakeW >= 0 { Darwin.close(wakeW) }
    }

    private func handleDatagram(_ data: Data,
                                from source: P2PCandidate) {
        // STUN reply: magic + our nonce + JSON {"ip","port"}.
        if data.starts(with: Self.stunMagic) {
            let head = Self.stunMagic.count + 4
            guard data.count > head else { return }
            let nonce = data.subdata(
                in: Self.stunMagic.count..<head)
            let body = data.subdata(in: head..<data.count)
            guard let object = (try? JSONSerialization
                    .jsonObject(with: body)) as? [String: Any],
                  let ip = object["ip"] as? String,
                  let port = (object["port"] as? NSNumber)?
                    .intValue,
                  (1...65535).contains(port)
            else { return }
            finishStun(nonce: nonce,
                       result: P2PCandidate(
                        ip: ip, port: UInt16(port)))
            return
        }
        // Data packet: 16-byte header + ciphertext + 16-byte
        // tag. Anything else (scans, stale sessions, packets
        // before the answer derived the key) is dropped;
        // the peer retransmits hello until locked.
        guard data.count >= 16 + 16,
              data[0] == 0x59, data[1] == 0x50, data[2] == 1,
              let type = P2PPacketType(rawValue: data[3])
        else { return }
        let packetSession = data.readBE32(at: 4)
        guard packetSession == sessionId else { return }
        let seq = data.readBE32(at: 8)
        let fragIdx = data.readBE16(at: 12)
        let fragCount = data.readBE16(at: 14)
        lock.lock()
        let sessionKey = key
        lock.unlock()
        guard let sessionKey else { return }
        let header = data.subdata(in: 0..<16)
        let ciphertext = data.subdata(
            in: 16..<(data.count - 16))
        let tag = data.subdata(
            in: (data.count - 16)..<data.count)
        let nonceData = Self.nonce(dir: Self.recvDir, seq: seq,
                                   fragIdx: fragIdx, type: type)
        guard let nonce = try? AES.GCM.Nonce(data: nonceData),
              let box = try? AES.GCM.SealedBox(
                nonce: nonce, ciphertext: ciphertext, tag: tag),
              let payload = try? AES.GCM.open(
                box, using: sessionKey, authenticating: header)
        else { return }
        onPacket(P2PPacket(type: type, seq: seq,
                           fragIdx: fragIdx,
                           fragCount: fragCount,
                           payload: payload, from: source))
    }

    private static func nonce(dir: UInt8, seq: UInt32,
                              fragIdx: UInt16,
                              type: P2PPacketType) -> Data {
        var data = Data([dir, 0, 0, 0])
        data.appendBE(seq)
        data.appendBE(fragIdx)
        data.append(contentsOf: [type.rawValue, 0])
        return data
    }
}

enum P2PError: Error {
    case socket
}

extension Data {
    mutating func appendBE(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendBE(_ value: UInt16) {
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendBE(_ value: UInt64) {
        appendBE(UInt32(value >> 32))
        appendBE(UInt32(value & 0xFFFF_FFFF))
    }

    func readBE32(at offset: Int) -> UInt32 {
        let base = startIndex + offset
        return (UInt32(self[base]) << 24)
            | (UInt32(self[base + 1]) << 16)
            | (UInt32(self[base + 2]) << 8)
            | UInt32(self[base + 3])
    }

    func readBE16(at offset: Int) -> UInt16 {
        let base = startIndex + offset
        return (UInt16(self[base]) << 8)
            | UInt16(self[base + 1])
    }
}
