import Foundation
import Network

/// Local-network discovery of YANG services (_yang._tcp, advertised
/// by the Windows client and the Android app). The native remote
/// page lists these for direct LAN connection; local settings shows
/// the count.
///
/// TXT record (Android NSD): kind=android, device_id=<relay id>,
/// name=<display name>. The Windows client advertises an empty TXT,
/// so a missing kind means Windows. device_id matches the relay
/// device list, which is how the remote page marks an online device
/// as LAN-reachable and how a failed direct attempt falls back to
/// the relay.
final class LANManager: ObservableObject {
    static let shared = LANManager()

    struct Device: Identifiable, Equatable {
        /// Bonjour service name; identity for discovery bookkeeping.
        var serviceName: String
        /// Display name: TXT name when present, else service name.
        var name: String
        var host: String
        var port: Int
        /// "android" or "windows" (missing TXT kind = Windows).
        var kind: String
        /// Relay device_id from TXT, when advertised.
        var deviceId: String?
        var id: String { serviceName + "@" + host }
        var isAndroid: Bool { kind == "android" }
    }

    @Published var discovered: [Device] = []

    /// The Android backup phone is on this LAN right now
    /// (Bonjour-visible). Drives the live channel label:
    /// Android = 无障碍 + 录屏,
    /// 无障碍 via the relay.
    /// @Published `discovered` makes every label flip the
    /// moment the phone joins/leaves the network.
    var androidOnLAN: Bool {
        discovered.contains { $0.isAndroid }
    }
    var androidLANDevice: Device? {
        discovered.first { $0.isAndroid }
    }
    /// Current Android control channel, for display.
    var androidChannelText: String {
        "无障碍 · 录屏"
    }
    /// Browser waiting/failed — usually local-network
    /// permission denied. Surfaced on the remote page instead
    /// of an unexplained empty LAN list.
    @Published var unavailable = false
    private var browser: NWBrowser?
    // Services with a resolve connection in flight, so repeated
    // browse updates don't spawn duplicate connections.
    private var resolving: [String: UUID] = [:]
    // Latest TXT per service name; a resolve reads it on completion
    // so TXT arriving mid-resolve is not lost.
    private var txtByName: [String: [String: String]] = [:]

    func startBrowsing() {
        guard browser == nil else { return }
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: "_yang._tcp", domain: nil),
            using: parameters)
        browser.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .ready:
                    self?.unavailable = false
                case .failed, .waiting:
                    self?.unavailable = true
                default:
                    break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            // Prune devices that disappeared instead of keeping
            // departed devices in the list forever.
            let names = Set(results.compactMap { result -> String? in
                if case let .service(name, _, _, _) = result.endpoint {
                    return name
                }
                return nil
            })
            let kept = self.discovered.filter {
                names.contains($0.serviceName)
            }
            if kept.count != self.discovered.count {
                self.discovered = kept
            }
            self.txtByName = self.txtByName.filter {
                names.contains($0.key)
            }
            for result in results {
                guard case let .service(name, _, _, _) = result.endpoint
                else { continue }
                if case let .bonjour(txt) = result.metadata {
                    let parsed = Self.parseTXT(txt)
                    if !parsed.isEmpty {
                        self.txtByName[name] = parsed
                        self.applyTXT(parsed, toService: name)
                    }
                }
                self.resolve(result.endpoint)
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// After the user grants local-network permission in
    /// system Settings, a waiting browser does not always
    /// recover on its own; the remote page's pull-to-refresh
    /// restarts it.
    func restartBrowsing() {
        browser?.cancel()
        browser = nil
        resolving = [:]
        unavailable = false
        startBrowsing()
    }

    private static func parseTXT(
        _ record: NWTXTRecord
    ) -> [String: String] {
        // Parse the raw TXT wire format: length-prefixed "key=value".
        var parsed: [String: String] = [:]
        let data = record.data
        var index = data.startIndex
        while index < data.endIndex {
            let length = Int(data[index])
            index = data.index(after: index)
            guard length > 0,
                  data.distance(from: index, to: data.endIndex) >= length
            else { break }
            let chunk = data[index..<data.index(index, offsetBy: length)]
            index = data.index(index, offsetBy: length)
            guard let text = String(data: Data(chunk), encoding: .utf8),
                  let eq = text.firstIndex(of: "=") else { continue }
            let key = String(text[..<eq]).lowercased()
            let value = String(text[text.index(after: eq)...])
            if !value.isEmpty { parsed[key] = value }
        }
        return parsed
    }

    /// TXT can arrive after the address resolved; refresh the
    /// already-listed device in place instead of re-resolving.
    private func applyTXT(_ txt: [String: String],
                          toService name: String) {
        guard let index = discovered.firstIndex(
            where: { $0.serviceName == name }) else { return }
        var device = discovered[index]
        if let kind = txt["kind"] {
            device.kind = kind.lowercased()
        }
        if let deviceId = txt["device_id"] {
            device.deviceId = deviceId
        }
        if let displayName = txt["name"] {
            device.name = displayName
        }
        if device != discovered[index] {
            discovered[index] = device
        }
    }

    private func resolve(_ endpoint: NWEndpoint) {
        guard case let .service(name, _, _, _) = endpoint,
              resolving[name] == nil else { return }
        // Already listed (5.2): browse callbacks fire on
        // any TXT/interface change and used to re-resolve
        // every device, churning `discovered` (and every
        // label observing it). Departures prune the entry,
        // so a returning device resolves afresh; TXT
        // updates apply in place via applyTXT.
        if discovered.contains(where: {
            $0.serviceName == name }) { return }
        let token = UUID()
        resolving[name] = token
        let connection = NWConnection(to: endpoint, using: .tcp)
        // A resolve stuck in .waiting never calls back, and
        // the resolving flag then blocks every later attempt
        // for that service forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            [weak self] in
            guard let self, self.resolving[name] == token else { return }
            self.resolving[name] = nil
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let path = connection.currentPath,
                   case let .hostPort(host, port) = path.remoteEndpoint {
                    let hostText = "\(host)"
                    let portValue = Int(port.rawValue)
                    DispatchQueue.main.async {
                        guard let self else { return }
                        // Read TXT here, not at .ready, so a TXT
                        // update landing in between is not lost.
                        let txt = self.txtByName[name] ?? [:]
                        let device = Device(
                            serviceName: name,
                            name: txt["name"] ?? name,
                            host: hostText,
                            port: portValue,
                            kind: txt["kind"]?.lowercased() ?? "windows",
                            deviceId: txt["device_id"])
                        self.discovered.removeAll {
                            $0.host == hostText && $0.port == portValue
                        }
                        self.discovered.append(device)
                    }
                }
                self?.resolving[name] = nil
                // Break the connection <-> handler retain cycle and
                // release the probe connection.
                connection.stateUpdateHandler = nil
                connection.cancel()
            case .failed, .cancelled:
                self?.resolving[name] = nil
                connection.stateUpdateHandler = nil
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: .main)
    }
}
