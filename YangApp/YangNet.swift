import Foundation

/// THE network layer (7.0). One client for app + widget:
/// same base, session, coalescing, TTL cache, GET retry and
/// human errors everywhere. Screens never touch URLSession
/// directly — YangAPI (app) and WidgetKey (widget) are thin
/// auth wrappers over this. Foundation-only so the widget
/// extension can share the file.
enum YangNet {
    static let base = URL(string: "https://113.44.75.227")!

    struct Error: LocalizedError {
        var message: String
        var status: Int = 0
        var errorDescription: String? { message }
    }

    /// JSON session: no cookies, no local cache (server state
    /// must never come from a stale copy), 20s request cap.
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    /// Big-file session (originals, IPA): same rules, long
    /// resource window so a slow LAN trickle is not killed.
    static let downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config)
    }()

    static func url(_ path: String) -> URL {
        if path.hasPrefix("http://") || path.hasPrefix("https://"),
           let absolute = URL(string: path) {
            // Own-server absolute URLs (image cache, server
            // replies) get the same namespace rewrite as
            // relative paths; external hosts pass through.
            guard absolute.host == base.host else {
                return absolute
            }
            var tail = absolute.path
            if let query = absolute.query, !query.isEmpty {
                tail += "?" + query
            }
            if case .own(let rewritten) = route(tail) {
                return url(rewritten)
            }
            return absolute
        }
        // Single apps: own-project legacy paths are rewritten
        // to /api/<project>/* here, so every caller (JSON,
        // download, AVPlayer, image cache) shares one map.
        // Cross-project paths keep their original form in
        // url()/request() (non-throwing); data() blocks them
        // before anything is sent. Full flavor: untouched.
        if case .own(let rewritten) = route(path) {
            return url(rewritten)
        }
        if let url = URL(string: path, relativeTo: base) {
            return url.absoluteURL
        }
        var allowed = CharacterSet.urlPathAllowed
        allowed.insert(charactersIn: "?&=+%")
        let encoded = path.addingPercentEncoding(
            withAllowedCharacters: allowed) ?? path
        return URL(string: encoded, relativeTo: base)?.absoluteURL
            ?? base
    }

    static func request(_ path: String, method: String = "GET",
                        body: [String: Any]? = nil,
                        token: String? = nil,
                        timeout: TimeInterval? = nil) -> URLRequest {
        var request = URLRequest(url: url(path))
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let timeout { request.timeoutInterval = timeout }
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"]
            as? String ?? ""
        request.setValue("YANG/" + version,
                         forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            request.setValue("Bearer " + token,
                             forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json",
                             forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(
                withJSONObject: body)
        }
        // Cross-project call in a single app: tag it so
        // data() blocks + diags instead of sending a request
        // the server would 403. Stripped before any send.
        if case .cross(let owner) = route(path) {
            request.setValue(owner, forHTTPHeaderField:
                "X-Yang-Cross-Project")
        }
        return request
    }

    // MARK: - Project namespace (S2, 2026-12-20)
    //
    // Server splits APIs per project:
    // /api/keyboard|cloud|remote|honor|accounting|notify|
    // admin/*; a single app's token is 403 outside its own
    // project, legacy paths stay for full/Android/Windows.
    // This layer is the one place that knows the map:
    // callers keep writing legacy paths, singles get their
    // own rewritten, full is never rewritten. A path owned
    // by another project is NOT silently rerouted there:
    // data() records a diag (via onCrossProject, wired by
    // YangAPI; nil in the widget) and throws a human error
    // without sending. Shared surfaces (pairing, update,
    // own health/diag) pass for every flavor.
    //
    // Flavor is read from the bundle directly (not
    // YangFlavor) because this file is shared with the
    // widget extension; a bundle without YANGAppFlavor
    // (widget) is treated as full and never rewritten.
    static let flavorRaw: String = {
        let raw = Bundle.main
            .infoDictionary?["YANGAppFlavor"] as? String
            ?? "full"
        let known = ["full", "keyboard", "cloud", "remote",
                     "honor", "accounting", "notify",
                     "admin"]
        return known.contains(raw) ? raw : "full"
    }()

    static var onCrossProject:
        ((_ flavor: String, _ path: String,
          _ owner: String) -> Void)?

    enum Route {
        /// Shared or already-correct: send unchanged.
        case passthrough
        /// Own project, legacy form: send this instead.
        /// Only returned when it differs from the input.
        case own(String)
        /// Another project's path: block in data().
        case cross(owner: String)
    }

    static func route(_ rawPath: String) -> Route {
        let flavor = flavorRaw
        if flavor == "full" {
            // 8.2: keyboard is fully separate; the full app
            // never calls keyboard APIs (models/process).
            let p = rawPath.split(separator: "?").first
                .map(String.init) ?? rawPath
            if p == "/api/models" || p == "/api/local/process"
                || p.hasPrefix("/api/keyboard/") {
                return .cross(owner: "keyboard")
            }
            return .passthrough
        }
        // Split query once; rewrites preserve it verbatim.
        let parts = rawPath.split(separator: "?",
                                  maxSplits: 1,
                                  omittingEmptySubsequences:
                                    false)
        let path = String(parts.first ?? "")
        let query = parts.count > 1 ? "?" + parts[1] : ""
        guard path.hasPrefix("/") else { return .passthrough }

        func own(_ owner: String, _ newPath: String) -> Route {
            if owner != flavor { return .cross(owner: owner) }
            return newPath == path
                ? .passthrough : .own(newPath + query)
        }
        // Legacy prefix -> (owner, new prefix); the rest of
        // the path rides along unchanged.
        func legacy(_ prefix: String, _ owner: String,
                    _ newPrefix: String) -> Route? {
            guard path == prefix
                    || path.hasPrefix(prefix + "/")
            else { return nil }
            return own(owner,
                       newPrefix + path.dropFirst(prefix.count))
        }

        // Shared: pairing/auth, update channels, and the
        // token-verify probe every flavor's gate runs
        // (server must exempt whoami from admin scope).
        // location* is shared-pending server confirmation.
        for prefix in ["/api/update", "/api/auth",
                       "/api/device/register",
                       "/api/device/pair-request",
                       "/api/pair", "/api/admin/whoami",
                       "/api/location"] {
            if path == prefix
                || path.hasPrefix(prefix + "/") {
                return .passthrough
            }
        }
        // Already namespaced: own passes, other's blocks.
        for project in ["keyboard", "cloud", "remote",
                        "honor", "accounting", "notify",
                        "admin"] {
            if path == "/api/" + project
                || path.hasPrefix("/api/" + project + "/") {
                return project == flavor
                    ? .passthrough
                    : .cross(owner: project)
            }
        }
        // Per-flavor shared surfaces.
        if path == "/api/health" {
            return .own("/api/" + flavor + "/health" + query)
        }
        if let r = legacy("/api/diag", flavor,
                          "/api/" + flavor + "/diag") {
            return r
        }
        if path == "/api/settings" {
            // Only notify/admin own a settings surface;
            // any other single calling it is cross-project.
            if flavor == "notify" || flavor == "admin" {
                return .own("/api/" + flavor
                            + "/settings" + query)
            }
            return .cross(owner: "notify/admin")
        }
        // Legacy map (server S1 convention). Entries marked
        // (ext) are same-pattern extensions for paths the
        // convention did not list but iOS already calls;
        // S1 must confirm/add those routes.
        let map: [(String, String, String)] = [
            ("/api/push", "notify", "/api/notify"),
            ("/api/notifications", "notify", "/api/notify"),
            ("/api/storage", "cloud", "/api/cloud/storage"),
            ("/api/backup", "cloud", "/api/cloud/backup"),
            ("/api/agent", "remote", "/api/remote/agent"),
            ("/api/android/config", "remote",
             "/api/remote/android-config"),
            ("/api/android", "remote", "/api/remote/android"),
            // android/apps -> remote/android/apps via the
            // row above would clash with android-config;
            // handled by exact rows below instead. (ext)
            ("/api/pc", "remote", "/api/remote/pc"),
            ("/api/models", "keyboard", "/api/keyboard/models"),
            ("/api/local", "keyboard", "/api/keyboard"),
            ("/api/server", "admin", "/api/admin"),
            ("/api/store", "honor", "/api/honor/store"),
            ("/api/icons", "remote", "/api/remote/icons"),
            ("/api/lan", "remote", "/api/remote/lan"),
            // 控制端扫码/相册中转: relay stays at its legacy
            // path, owned by remote (server scope agrees).
            ("/api/relay", "remote", "/api/relay"),
        ]
        // Exact legacy paths whose shape changes.
        let exact: [String: (String, String)] = [
            "/api/devices/status": ("remote",
                                    "/api/remote/devices"),
            "/api/android/apps": ("remote",
                                  "/api/remote/android-apps"),
            "/api/android/status": ("remote",
                                    "/api/remote/android-status"),
            "/api/pc/nodes": ("remote", "/api/remote/pc-nodes"),
            "/api/lan/ticket": ("remote",
                                "/api/remote/lan-ticket"),
        ]
        if let (owner, newPath) = exact[path] {
            return own(owner, newPath)
        }
        for (prefix, owner, newPrefix) in map {
            // /api/android/* generic row would produce
            // remote/android/apps; exact rows above cover
            // the called shapes, anything else keeps the
            // slash form under remote/android/*.
            if let r = legacy(prefix, owner, newPrefix) {
                return r
            }
        }
        if let r = legacy("/api/devices", "remote",
                          "/api/remote/devices") { return r }
        // Drive's legacy non-/api surface moves into the
        // cloud namespace: /tools/drive/api/* ->
        // /api/cloud/drive/* (rest + query unchanged).
        // url()/request() rewrite at construction and
        // data() rewrites hand-built requests, so JSON,
        // downloads, AVPlayer stream URLs and the photo
        // backup upload all follow; full never reaches
        // here and keeps the legacy path. The new form
        // itself passes via the namespaced loop above.
        if let r = legacy("/tools/drive/api", "cloud",
                          "/api/cloud/drive") { return r }
        // Bark is notify's channel, not renamed.
        if path.hasPrefix("/tools/remote") {
            return flavor == "remote"
                ? .passthrough : .cross(owner: "remote")
        }
        if path.hasPrefix("/bark/") {
            return flavor == "notify"
                ? .passthrough : .cross(owner: "notify")
        }
        // Full-app aggregates have no single-app form.
        if path == "/api/capsule" || path == "/api/bootstrap" {
            return .cross(owner: "full")
        }
        // Unknown /api/* in a single: fail closed + diag,
        // never guess a namespace. Non-/api paths (share
        // links, /d/<token>, server-returned URLs) pass;
        // the server still enforces scope there.
        if path.hasPrefix("/api/") {
            return .cross(owner: "unknown")
        }
        return .passthrough
    }

    /// Human message for any transport/status failure; every
    /// screen shows this instead of raw codes.
    static func friendly(_ error: Swift.Error) -> String {
        if let api = error as? Error { return api.message }
        if error is DecodingError {
            return "服务器数据格式异常，请稍后重试"
        }
        if let url = error as? URLError {
            switch url.code {
            case .timedOut: return "网络超时，请稍后重试"
            case .notConnectedToInternet, .networkConnectionLost:
                return "网络已断开，恢复后重试"
            case .cannotConnectToHost, .cannotFindHost:
                return "连不上服务器，请稍后重试"
            case .cancelled: return "已取消"
            case .secureConnectionFailed,
                 .serverCertificateUntrusted,
                 .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot:
                return "安全连接失败，请检查网络后重试"
            case .dataNotAllowed, .internationalRoamingOff:
                return "当前网络不允许联网，请检查设置"
            default: return "网络异常，请稍后重试"
            }
        }
        return "操作失败，请稍后重试"
    }

    // In-flight GETs by URL: pollers, page appearances and
    // widgets routinely ask for the same endpoint in the
    // same second; they share one request instead of racing.
    private static let lock = NSLock()
    private static var inflight: [String: Task<Data, Swift.Error>] = [:]
    // Opt-in TTL cache for slow-changing GETs (update channel,
    // capsule for widgets). A write to the same path drops it.
    private static var cache: [String: (at: Date, data: Data)] = [:]

    static func invalidateCache(pathPrefix: String? = nil) {
        // Cache/inflight keys are final (rewritten) URLs;
        // a caller passing a legacy prefix must still hit
        // them, so invalidate both spellings.
        var prefixes: [String] = []
        if let pathPrefix {
            prefixes.append(pathPrefix)
            if case .own(let rewritten) = route(pathPrefix) {
                prefixes.append(
                    String(rewritten.split(separator: "?")
                        .first ?? ""))
            }
        }
        lock.lock()
        if pathPrefix != nil {
            cache = cache.filter { entry in
                !prefixes.contains { entry.key.contains($0) }
            }
        } else {
            cache = [:]
        }
        lock.unlock()
    }

    @discardableResult
    static func data(_ rawRequest: URLRequest,
                     cacheTTL: TimeInterval = 0,
                     retry: Bool = true) async throws -> Data {
        // Namespace gate (S2): also covers hand-built
        // requests that bypassed request() (backup upload,
        // server-returned URLs). Only our own host is
        // routed; LAN nodes and external APIs pass through.
        var request = rawRequest
        request.setValue(nil, forHTTPHeaderField:
            "X-Yang-Cross-Project")
        if let url = request.url, url.host == base.host {
            var tail = url.path
            if let query = url.query, !query.isEmpty {
                tail += "?" + query
            }
            switch route(tail) {
            case .cross(let owner):
                onCrossProject?(flavorRaw, url.path, owner)
                throw Error(
                    message: "这个功能不在本软件内，"
                        + "请打开对应的 YANG 软件",
                    status: 403)
            case .own(let rewritten):
                request.url = self.url(rewritten)
            case .passthrough:
                break
            }
        }
        let isGET = (request.httpMethod ?? "GET") == "GET"
        guard isGET, let url = request.url?.absoluteString else {
            let result = try await perform(request, retry: false)
            if let path = request.url?.path {
                invalidateCache(pathPrefix: path)
            }
            return result
        }
        if cacheTTL > 0 {
            lock.lock()
            if let hit = cache[url],
               Date().timeIntervalSince(hit.at) < cacheTTL {
                lock.unlock()
                return hit.data
            }
            lock.unlock()
        }
        lock.lock()
        if let existing = inflight[url] {
            lock.unlock()
            return try await existing.value
        }
        let task = Task.detached(priority: .userInitiated) {
            try await perform(request, retry: retry)
        }
        inflight[url] = task
        lock.unlock()
        defer {
            lock.lock()
            if inflight[url] == task { inflight[url] = nil }
            lock.unlock()
        }
        let result = try await task.value
        if cacheTTL > 0 {
            lock.lock()
            if cache.count > 64 { cache = [:] }
            cache[url] = (Date(), result)
            lock.unlock()
        }
        return result
    }

    private static func perform(
        _ request: URLRequest, retry: Bool) async throws -> Data {
        // Idempotent GETs retry once on transport/5xx so a
        // transient blip never surfaces as a scary error;
        // writes never auto-retry (callers own that).
        let isGET = (request.httpMethod ?? "GET") == "GET"
        var last: Swift.Error = Error(message: "请求失败")
        for attempt in 0..<((isGET && retry) ? 2 : 1) {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            do {
                let (data, response) =
                    try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?
                    .statusCode ?? 0
                if (200..<300).contains(status) { return data }
                let object = (try? JSONSerialization
                    .jsonObject(with: data)) as? [String: Any]
                let server = object?["error"] as? String
                let message: String
                switch status {
                case 401: message = "配对已失效，请重新配对"
                case 403: message = server ?? "没有权限执行这个操作"
                case 404: message = server ?? "内容不存在或已删除"
                case 429: message = "操作太频繁，稍等一下再试"
                case 500...599: message = "服务器忙，请稍后重试"
                default: message = server ?? "请求失败，请稍后重试"
                }
                last = Error(message: message, status: status)
                if status < 500 { throw last }
            } catch let error as Error {
                if error.status > 0 && error.status < 500 {
                    throw error
                }
                last = error
            } catch {
                if error is CancellationError { throw error }
                if (error as? URLError)?.code == .cancelled {
                    throw error
                }
                last = Error(message: friendly(error))
            }
        }
        throw last
    }

    static func json(_ request: URLRequest,
                     cacheTTL: TimeInterval = 0)
        async throws -> [String: Any] {
        let data = try await data(request, cacheTTL: cacheTTL)
        return await Task.detached(priority: .userInitiated) {
            ((try? JSONSerialization.jsonObject(with: data))
                as? [String: Any]) ?? [:]
        }.value
    }

    static func decode<T: Decodable>(
        _ type: T.Type, _ request: URLRequest,
        cacheTTL: TimeInterval = 0) async throws -> T {
        let data = try await data(request, cacheTTL: cacheTTL)
        return try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(T.self, from: data)
        }.value
    }
}
