import AppKit
import Darwin
import Foundation

enum GoogleOAuthError: LocalizedError {
    case emptyInput
    case invalidCallbackURL(String)
    case providerError(String)
    case stateMismatch
    case loopbackBindFailed
    case cancelled
    case missingRefreshToken
    case tokenRevoked(String)
    case httpError(Int, String)
    case networkFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Authorization code cannot be empty."
        case .invalidCallbackURL(let msg):
            return "Invalid OAuth callback input: \(msg)"
        case .providerError(let err):
            return "Google OAuth returned error: \(err)"
        case .stateMismatch:
            return "OAuth state mismatch (CSRF protection)."
        case .loopbackBindFailed:
            return "Unable to bind local loopback OAuth callback server."
        case .cancelled:
            return "OAuth sign-in was cancelled."
        case .missingRefreshToken:
            return "Google did not return a refresh_token. Please retry with consent."
        case .tokenRevoked(let msg):
            return "Account credentials expired or revoked: \(msg)"
        case .httpError(let status, let body):
            let clipped = String(body.prefix(240))
            return "Google API error (\(status)): \(clipped)"
        case .networkFailed(let msg):
            return "Network request failed: \(msg)"
        }
    }
}

struct GoogleUserProfile: Codable, Equatable, Sendable {
    let email: String
    let name: String?
}

enum AccountQuotaFetchOutcome: Sendable {
    case success(AccountQuotaSnapshot, projectId: String?)
    case unauthorized(String)
    case needDisable(reason: String)
    case transientError(String)
}

/// Active RFC 8252 loopback OAuth callback listener bound on `127.0.0.1:0`.
final class OAuthLoopbackFlow: @unchecked Sendable {
    let port: UInt16
    let redirectURI: String
    let state: String
    let clientKind: OAuthClientKind
    let authURL: URL

    private let lock = NSLock()
    private var listenFd: Int32
    private var finished = false
    private var continuation: CheckedContinuation<String, Error>?

    init(clientKind: OAuthClientKind) throws {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw GoogleOAuthError.loopbackBindFailed }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindOk = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOk == 0, Darwin.listen(fd, 4) == 0 else {
            Darwin.close(fd)
            throw GoogleOAuthError.loopbackBindFailed
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &len)
            }
        }

        let boundPort = UInt16(bigEndian: boundAddr.sin_port)
        let flowState = UUID().uuidString.lowercased()
        let callbackURI = "http://127.0.0.1:\(boundPort)/oauth-callback"

        guard let builtURL = GoogleOAuthService.buildAuthURL(
            redirectURI: callbackURI,
            state: flowState,
            clientKind: clientKind
        ) else {
            Darwin.close(fd)
            throw GoogleOAuthError.loopbackBindFailed
        }

        self.listenFd = fd
        self.port = boundPort
        self.redirectURI = callbackURI
        self.state = flowState
        self.clientKind = clientKind
        self.authURL = builtURL
    }

    func waitForAuthorizationCode() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            lock.lock()
            if finished {
                lock.unlock()
                cont.resume(throwing: GoogleOAuthError.cancelled)
                return
            }
            self.continuation = cont
            let fd = self.listenFd
            lock.unlock()

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.acceptLoop(listenFd: fd)
            }
        }
    }

    func completeManually(with code: String) {
        finish(with: .success(code))
    }

    func cancel() {
        finish(with: .failure(GoogleOAuthError.cancelled))
    }

    private func finish(with result: Result<String, Error>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let fd = listenFd
        listenFd = -1
        let cont = continuation
        continuation = nil
        lock.unlock()

        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        cont?.resume(with: result)
    }

    private func acceptLoop(listenFd: Int32) {
        while true {
            let clientFd = Darwin.accept(listenFd, nil, nil)
            if clientFd < 0 {
                finish(with: .failure(GoogleOAuthError.cancelled))
                return
            }
            var buffer = [UInt8](repeating: 0, count: 8192)
            let readCount = Darwin.recv(clientFd, &buffer, buffer.count, 0)
            guard readCount > 0,
                  let requestText = String(bytes: buffer[0..<readCount], encoding: .utf8),
                  let firstLine = requestText.split(separator: "\r\n", maxSplits: 1).first else {
                Darwin.close(clientFd)
                continue
            }

            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                Darwin.close(clientFd)
                continue
            }
            let targetPath = String(parts[1])
            if targetPath.hasPrefix("/favicon.ico") {
                sendHTTP(clientFd: clientFd, status: "404 Not Found", body: "Not found")
                Darwin.close(clientFd)
                continue
            }

            let fullURL = "http://127.0.0.1:\(port)\(targetPath)"
            do {
                let parsed = try GoogleOAuthService.parseManualOAuthInput(fullURL)
                if let returnedState = parsed.state, returnedState != self.state {
                    sendHTML(clientFd: clientFd, status: "400 Bad Request", title: "OAuth State Mismatch", detail: "State verification failed. Please return to Antigravity Pilot and retry.")
                    Darwin.close(clientFd)
                    finish(with: .failure(GoogleOAuthError.stateMismatch))
                    return
                }
                sendHTML(clientFd: clientFd, status: "200 OK", title: "Antigravity Pilot Sign-In Complete", detail: "Authorization received. You can close this tab and return to Antigravity Pilot.")
                Darwin.close(clientFd)
                finish(with: .success(parsed.code))
                return
            } catch {
                sendHTML(clientFd: clientFd, status: "400 Bad Request", title: "Sign-In Failed", detail: error.localizedDescription)
                Darwin.close(clientFd)
                finish(with: .failure(error))
                return
            }
        }
    }

    private func sendHTTP(clientFd: Int32, status: String, body: String) {
        let data = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        _ = Data(header.utf8).withUnsafeBytes { Darwin.send(clientFd, $0.baseAddress, header.utf8.count, 0) }
        _ = data.withUnsafeBytes { Darwin.send(clientFd, $0.baseAddress, data.count, 0) }
    }

    private func sendHTML(clientFd: Int32, status: String, title: String, detail: String) {
        let html = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(title)</title>
        <style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;background:#0f1115;color:#eef1f6}
        .box{max-width:420px;padding:28px;border-radius:16px;background:#181b22;border:1px solid #2b303b;text-align:center}
        h2{margin:0 0 10px;font-size:18px}p{margin:0;font-size:13px;color:#9aa4b2;line-height:1.5}</style>
        </head><body><div class="box"><h2>\(title)</h2><p>\(detail)</p></div></body></html>
        """
        let data = Data(html.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        _ = Data(header.utf8).withUnsafeBytes { Darwin.send(clientFd, $0.baseAddress, header.utf8.count, 0) }
        _ = data.withUnsafeBytes { Darwin.send(clientFd, $0.baseAddress, data.count, 0) }
    }

    deinit {
        if listenFd >= 0 {
            Darwin.close(listenFd)
        }
    }
}

/// Google OAuth & Cloud Code `v1internal` Quota client routed through Pilot's local proxy configuration.
enum GoogleOAuthService {
    static let officialClientID = "1071006060591-tmhssin2h21lcre235vtolojh4g403ep.apps.googleusercontent.com"
    static let officialClientSecret = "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"

    static let gcpClientID = "884354919052-36trc1jjb3tguiac32ov6cod268c5blh.apps.googleusercontent.com"
    static let gcpClientSecret = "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"

    static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    static let userInfoEndpoint = "https://www.googleapis.com/oauth2/v2/userinfo"

    static let oauthScopes: [String] = [
        "openid",
        "https://www.googleapis.com/auth/cloud-platform",
        "https://www.googleapis.com/auth/userinfo.email",
        "https://www.googleapis.com/auth/userinfo.profile",
        "https://www.googleapis.com/auth/cclog",
        "https://www.googleapis.com/auth/experimentsandconfigs",
        "https://www.googleapis.com/auth/aicode",
    ]

    private static let loadCodeAssistEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:loadCodeAssist",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:loadCodeAssist",
        "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist",
    ]
    private static let quotaSummaryEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:retrieveUserQuotaSummary",
    ]
    private static let fetchModelsEndpoints = [
        "https://daily-cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels",
        "https://daily-cloudcode-pa.sandbox.googleapis.com/v1internal:fetchAvailableModels",
    ]

    static func credentials(for kind: OAuthClientKind) -> (clientID: String, clientSecret: String, isGcpTos: Bool) {
        switch kind {
        case .standard:
            return (officialClientID, officialClientSecret, false)
        case .enterpriseGCP:
            return (gcpClientID, gcpClientSecret, true)
        }
    }

    static func buildAuthURL(redirectURI: String, state: String, clientKind: OAuthClientKind) -> URL? {
        let creds = credentials(for: clientKind)
        var comps = URLComponents(string: authEndpoint)
        comps?.queryItems = [
            URLQueryItem(name: "client_id", value: creds.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: oauthScopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "include_granted_scopes", value: "true"),
        ]
        return comps?.url
    }

    /// Parses a full callback URL, localhost URL without scheme, query fragment, or raw authorization code.
    static func parseManualOAuthInput(_ rawInput: String) throws -> (code: String, state: String?) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GoogleOAuthError.emptyInput
        }

        func extractFromURL(_ url: URL) throws -> (String, String?)? {
            guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let items = comps.queryItems else { return nil }
            var code: String?
            var state: String?
            var oauthErr: String?
            for item in items {
                let val = item.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !val.isEmpty else { continue }
                switch item.name {
                case "code": code = val
                case "state": state = val
                case "error": oauthErr = val
                default: break
                }
            }
            if let oauthErr {
                throw GoogleOAuthError.providerError(oauthErr)
            }
            return code.map { ($0, state) }
        }

        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            guard let url = URL(string: trimmed) else {
                throw GoogleOAuthError.invalidCallbackURL("malformed URL")
            }
            if let extracted = try extractFromURL(url) {
                return extracted
            }
            throw GoogleOAuthError.invalidCallbackURL("missing 'code' query parameter")
        }

        if trimmed.hasPrefix("localhost:")
            || trimmed.hasPrefix("127.0.0.1:")
            || trimmed.contains("code=")
            || trimmed.contains("error=") {
            let candidate: String
            if trimmed.hasPrefix("?") || trimmed.hasPrefix("/") {
                candidate = "http://localhost\(trimmed)"
            } else if trimmed.hasPrefix("localhost") || trimmed.hasPrefix("127.0.0.1") {
                candidate = "http://\(trimmed)"
            } else {
                candidate = "http://localhost/?\(trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "&?")))"
            }
            if let url = URL(string: candidate), let extracted = try extractFromURL(url) {
                return extracted
            }
        }

        let decoded = trimmed.removingPercentEncoding ?? trimmed
        let clean = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw GoogleOAuthError.emptyInput
        }
        return (clean, nil)
    }

    // MARK: - Proxy-Aware Request Execution

    private static func makeCandidateSessions(config: ProxyConfig, timeout: TimeInterval = 18) -> [URLSession] {
        var sessions: [URLSession] = []
        let effective = resolveEffectiveProxy(config: config)
        let host = effective.host

        func baseCfg() -> URLSessionConfiguration {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = timeout
            cfg.timeoutIntervalForResource = timeout + 8
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            return cfg
        }

        if ProxyConfig.isValidNumericIP(host) || host.lowercased() == "localhost" {
            let numericHost = host.lowercased() == "localhost" ? "127.0.0.1" : host
            if effective.envScheme == "http",
               (1...65535).contains(effective.envPort),
               ProxyHealthService.testTCPConnect(host: numericHost, port: effective.envPort, timeoutMs: 250) {
                let cfg = baseCfg()
                cfg.connectionProxyDictionary = [
                    "HTTPEnable": 1,
                    "HTTPProxy": numericHost,
                    "HTTPPort": effective.envPort,
                    "HTTPSEnable": 1,
                    "HTTPSProxy": numericHost,
                    "HTTPSPort": effective.envPort
                ]
                sessions.append(URLSession(configuration: cfg))
            }
            if (1...65535).contains(effective.hookPort),
               !(effective.envScheme == "http" && effective.hookPort == effective.envPort && !sessions.isEmpty),
               ProxyHealthService.testTCPConnect(host: numericHost, port: effective.hookPort, timeoutMs: 250) {
                let cfg = baseCfg()
                cfg.connectionProxyDictionary = [
                    "SOCKSEnable": 1,
                    "SOCKSProxy": numericHost,
                    "SOCKSPort": effective.hookPort
                ]
                sessions.append(URLSession(configuration: cfg))
            }
        }

        sessions.append(URLSession(configuration: baseCfg()))
        return sessions
    }

    private static func resolveEffectiveProxy(config: ProxyConfig) -> (host: String, hookPort: Int, envScheme: String, envPort: Int) {
        if config.proxyMode == .followSystem {
            let sys = SystemProxyReader.readCurrent()
            if let resolved = sys.resolved {
                return resolved
            }
            if sys.isHttpEnabled, let httpHost = sys.httpHost, let httpPort = sys.httpPort, !httpHost.isEmpty {
                return (httpHost, sys.socksPort ?? httpPort, "http", httpPort)
            }
        }
        return (config.normalizedHost, config.hookPort, config.envScheme.lowercased(), config.envPort)
    }

    private static func performRequest(
        _ request: URLRequest,
        config: ProxyConfig,
        timeout: TimeInterval = 18
    ) async throws -> (Data, HTTPURLResponse) {
        let sessions = await Task.detached(priority: .utility) {
            makeCandidateSessions(config: config, timeout: timeout)
        }.value
        defer {
            for s in sessions { s.invalidateAndCancel() }
        }
        var lastError: Error?
        for session in sessions {
            do {
                let (data, resp) = try await session.data(for: request)
                if let http = resp as? HTTPURLResponse {
                    return (data, http)
                }
            } catch {
                lastError = error
            }
        }
        throw GoogleOAuthError.networkFailed(lastError?.localizedDescription ?? "No reachable route")
    }

    private static func formEncodedBody(_ params: [String: String]) -> Data {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let joined = params
            .sorted { $0.key < $1.key }
            .map { key, val in
                let ek = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let ev = val.addingPercentEncoding(withAllowedCharacters: allowed) ?? val
                return "\(ek)=\(ev)"
            }
            .joined(separator: "&")
        return Data(joined.utf8)
    }

    // MARK: - Token Exchange, Refresh & UserInfo

    private struct GoogleTokenResponseDTO: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int64?
        let token_type: String?
        let id_token: String?
    }

    static func exchangeCode(
        code: String,
        redirectURI: String,
        clientKind: OAuthClientKind,
        config: ProxyConfig
    ) async throws -> AccountTokenInfo {
        let creds = credentials(for: clientKind)
        var req = URLRequest(url: URL(string: tokenEndpoint)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncodedBody([
            "client_id": creds.clientID,
            "client_secret": creds.clientSecret,
            "code": code,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ])

        let (data, http) = try await performRequest(req, config: config)
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw GoogleOAuthError.httpError(http.statusCode, body)
        }

        let dto = try JSONDecoder().decode(GoogleTokenResponseDTO.self, from: data)
        guard let refreshToken = dto.refresh_token?.trimmingCharacters(in: .whitespacesAndNewlines),
              !refreshToken.isEmpty else {
            throw GoogleOAuthError.missingRefreshToken
        }
        let now = Int64(Date().timeIntervalSince1970)
        let expiresIn = dto.expires_in ?? 3600
        return AccountTokenInfo(
            accessToken: dto.access_token,
            refreshToken: refreshToken,
            expiresIn: expiresIn,
            tokenType: dto.token_type ?? "Bearer",
            expiryTimestamp: now + expiresIn,
            projectId: nil,
            idToken: dto.id_token,
            oauthClientKey: clientKind.rawValue,
            isGcpTos: creds.isGcpTos
        )
    }

    private struct RefreshFailure: Error {
        let status: Int
        let body: String
    }

    private static func refreshSingleClient(
        refreshToken: String,
        clientKind: OAuthClientKind,
        config: ProxyConfig
    ) async -> Result<AccountTokenInfo, RefreshFailure> {
        let creds = credentials(for: clientKind)
        var req = URLRequest(url: URL(string: tokenEndpoint)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncodedBody([
            "client_id": creds.clientID,
            "client_secret": creds.clientSecret,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ])

        do {
            let (data, http) = try await performRequest(req, config: config)
            let body = String(data: data, encoding: .utf8) ?? ""
            guard (200..<300).contains(http.statusCode) else {
                return .failure(RefreshFailure(status: http.statusCode, body: body))
            }
            let dto = try JSONDecoder().decode(GoogleTokenResponseDTO.self, from: data)
            let now = Int64(Date().timeIntervalSince1970)
            let expiresIn = dto.expires_in ?? 3600
            let nextRT = (dto.refresh_token?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? refreshToken
            return .success(AccountTokenInfo(
                accessToken: dto.access_token,
                refreshToken: nextRT,
                expiresIn: expiresIn,
                tokenType: dto.token_type ?? "Bearer",
                expiryTimestamp: now + expiresIn,
                projectId: nil,
                idToken: dto.id_token,
                oauthClientKey: clientKind.rawValue,
                isGcpTos: creds.isGcpTos
            ))
        } catch {
            return .failure(RefreshFailure(status: 502, body: error.localizedDescription))
        }
    }

    static func refreshAccessToken(
        refreshToken: String,
        preferredClientKey: String?,
        config: ProxyConfig
    ) async throws -> AccountTokenInfo {
        let primary = OAuthClientKind.resolve(preferredClientKey)
        let fallback: OAuthClientKind = (primary == .enterpriseGCP) ? .standard : .enterpriseGCP

        switch await refreshSingleClient(refreshToken: refreshToken, clientKind: primary, config: config) {
        case .success(let info):
            return info
        case .failure(let err):
            let lower = err.body.lowercased()
            let mayBeClientMismatch = err.status == 400 || err.status == 401 || err.status == 403
                || lower.contains("unauthorized_client") || lower.contains("invalid_client")
            if mayBeClientMismatch {
                if case .success(let fallbackInfo) = await refreshSingleClient(refreshToken: refreshToken, clientKind: fallback, config: config) {
                    return fallbackInfo
                }
            }
            if lower.contains("invalid_grant") {
                throw GoogleOAuthError.tokenRevoked(err.body)
            }
            throw GoogleOAuthError.httpError(err.status, err.body)
        }
    }

    static func fetchUserInfo(accessToken: String, config: ProxyConfig) async throws -> GoogleUserProfile {
        var req = URLRequest(url: URL(string: userInfoEndpoint)!)
        req.httpMethod = "GET"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, http) = try await performRequest(req, config: config)
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw GoogleOAuthError.httpError(http.statusCode, body)
        }
        return try JSONDecoder().decode(GoogleUserProfile.self, from: data)
    }

    // MARK: - Cloud Code v1internal Quota Polling (5h & 7d)

    static func hubUserAgent(installedAppVersion: String?) -> String {
        let ver = (installedAppVersion?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "2.40.0"
        #if arch(arm64)
        let archName = "arm64"
        #else
        let archName = "amd64"
        #endif
        return "antigravity/hub/\(ver) (aidev_client; os_type=darwin; arch=\(archName); cl=1023160026)"
    }

    static func fetchQuota(
        accessToken: String,
        existingProjectId: String?,
        installedAppVersion: String?,
        config: ProxyConfig
    ) async -> AccountQuotaFetchOutcome {
        let ua = hubUserAgent(installedAppVersion: installedAppVersion)
        let projectMeta = await fetchProjectAndTier(accessToken: accessToken, userAgent: ua, config: config)
        let effectiveProjectId = projectMeta.projectId ?? existingProjectId

        var bodyObj: [String: Any] = [:]
        if let pid = effectiveProjectId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
            bodyObj["project"] = pid
        }
        let bodyData = (try? JSONSerialization.data(withJSONObject: bodyObj)) ?? Data("{}".utf8)

        async let summaryTask = postFirstSuccess(endpoints: quotaSummaryEndpoints, accessToken: accessToken, userAgent: ua, body: bodyData, config: config)
        async let modelsTask = postFirstSuccess(endpoints: fetchModelsEndpoints, accessToken: accessToken, userAgent: ua, body: bodyData, config: config)

        let summaryRes = await summaryTask
        let modelsRes = await modelsTask

        if summaryRes.json != nil || modelsRes.json != nil {
            let snapshot = mergeQuotaResponses(
                summaryJSON: summaryRes.json,
                modelsJSON: modelsRes.json,
                tierKind: projectMeta.tierKind,
                rawTier: projectMeta.rawTier
            )
            return .success(snapshot, projectId: effectiveProjectId)
        }

        let status = summaryRes.status != 200 ? summaryRes.status : modelsRes.status
        let errBody = summaryRes.status != 200 ? summaryRes.errorBody : modelsRes.errorBody
        let netErr = summaryRes.networkError ?? modelsRes.networkError

        if status == 401 {
            return .unauthorized("Access token expired or rejected (401)")
        }
        if status == 403 {
            if errBody.contains("UNSUPPORTED_LOCATION") {
                return .needDisable(reason: "Region not supported (403)")
            }
            if errBody.contains("SUBSCRIPTION_REQUIRED") {
                return .needDisable(reason: "Subscription required (403)")
            }
            return .needDisable(reason: "Account forbidden (403)")
        }
        if let netErr {
            return .transientError(netErr)
        }
        return .transientError("HTTP \(status): \(String(errBody.prefix(160)))")
    }

    private static func fetchProjectAndTier(
        accessToken: String,
        userAgent: String,
        config: ProxyConfig
    ) async -> (projectId: String?, tierKind: SubscriptionTierKind, rawTier: String?) {
        let payload = Data(#"{"metadata":{"ideType":"ANTIGRAVITY"}}"#.utf8)
        let res = await postFirstSuccess(
            endpoints: loadCodeAssistEndpoints,
            accessToken: accessToken,
            userAgent: userAgent,
            body: payload,
            config: config
        )
        guard let obj = res.json else {
            return (nil, .unknown, nil)
        }
        let pid = (obj["cloudaicompanionProject"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let paidTier = (obj["paidTier"] as? [String: Any])?["id"] as? String
        let currentTier = (obj["currentTier"] as? [String: Any])?["id"] as? String
        let rawTier = (paidTier ?? currentTier)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = normalizeTierKind(rawTier)
        return ((pid?.isEmpty == false) ? pid : nil, kind, rawTier)
    }

    static func normalizeTierKind(_ raw: String?) -> SubscriptionTierKind {
        let upper = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.contains("ULTRA") || upper.contains("HELIUM") { return .ultra }
        if upper.contains("PRO") || upper.contains("PREMIUM") || upper.contains("STANDARD") || upper.contains("ENTERPRISE") || upper.contains("PLUS") {
            return .pro
        }
        if upper.contains("FREE") { return .free }
        return .unknown
    }

    private static func postFirstSuccess(
        endpoints: [String],
        accessToken: String,
        userAgent: String,
        body: Data,
        config: ProxyConfig
    ) async -> (json: [String: Any]?, status: Int, errorBody: String, networkError: String?) {
        var lastStatus = 200
        var lastErrBody = ""
        var lastNetErr: String?
        for endpoint in endpoints {
            guard let url = URL(string: endpoint) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            do {
                let (data, http) = try await performRequest(req, config: config, timeout: 15)
                lastStatus = http.statusCode
                if (200..<300).contains(http.statusCode) {
                    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        return (obj, http.statusCode, "", nil)
                    }
                } else {
                    lastErrBody = String(data: data, encoding: .utf8) ?? ""
                }
            } catch {
                lastNetErr = error.localizedDescription
            }
        }
        return (nil, lastStatus, lastErrBody, lastNetErr)
    }

    static func parseISO8601Epoch(_ raw: String?) -> TimeInterval? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = frac.date(from: trimmed) { return d.timeIntervalSince1970 }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: trimmed)?.timeIntervalSince1970
    }

    static func mergeQuotaResponses(
        summaryJSON: [String: Any]?,
        modelsJSON: [String: Any]?,
        tierKind: SubscriptionTierKind,
        rawTier: String?,
        now: Date = Date()
    ) -> AccountQuotaSnapshot {
        var geminiPool = AccountPoolQuota()
        var claudePool = AccountPoolQuota()
        let nowEpoch = now.timeIntervalSince1970

        // Extract per-model fallback quotas (max per family, matching Antigravity-Manager) & valid <=24h reset times
        var modelGemini5h: AccountWindowQuota?
        var modelClaude5h: AccountWindowQuota?
        var modelGemini5hReset: TimeInterval?
        var modelClaude5hReset: TimeInterval?

        if let modelsDict = modelsJSON?["models"] as? [String: Any] {
            for (modelKey, val) in modelsDict {
                guard let modelObj = val as? [String: Any],
                      let quotaInfo = modelObj["quotaInfo"] as? [String: Any] else {
                    continue
                }
                let frac = (quotaInfo["remainingFraction"] as? NSNumber)?.doubleValue ?? 1.0
                let lowerKey = modelKey.lowercased()
                let lowerName = ((modelObj["displayName"] as? String) ?? "").lowercased()
                let resetEpoch = parseISO8601Epoch(quotaInfo["resetTime"] as? String)
                let isValid5hReset: Bool = {
                    guard let resetEpoch else { return false }
                    let diff = resetEpoch - nowEpoch
                    return diff > 0 && diff <= 24 * 3600
                }()
                let candidate = AccountWindowQuota(
                    remainingFraction: frac,
                    resetTimeEpoch: isValid5hReset ? resetEpoch : nil
                )

                if lowerKey.contains("claude") || lowerName.contains("claude") || lowerKey.contains("gpt") {
                    if isValid5hReset && modelClaude5hReset == nil {
                        modelClaude5hReset = resetEpoch
                    }
                    if modelClaude5h == nil || candidate.clampedFraction > (modelClaude5h?.clampedFraction ?? -1.0) {
                        modelClaude5h = candidate
                    }
                } else if (lowerKey.contains("gemini") || lowerName.contains("gemini")) && !lowerKey.contains("argon") {
                    if isValid5hReset && modelGemini5hReset == nil {
                        modelGemini5hReset = resetEpoch
                    }
                    if modelGemini5h == nil || candidate.clampedFraction > (modelGemini5h?.clampedFraction ?? -1.0) {
                        modelGemini5h = candidate
                    }
                }
            }
        }
        if modelGemini5h?.resetTimeEpoch == nil { modelGemini5h?.resetTimeEpoch = modelGemini5hReset }
        if modelClaude5h?.resetTimeEpoch == nil { modelClaude5h?.resetTimeEpoch = modelClaude5hReset }

        // Parse primary dual-window buckets from retrieveUserQuotaSummary (`groups` / `quotaGroups` / `quota_groups`)
        let rawGroups = (summaryJSON?["groups"] as? [[String: Any]])
            ?? (summaryJSON?["quotaGroups"] as? [[String: Any]])
            ?? (summaryJSON?["quota_groups"] as? [[String: Any]])

        if let groups = rawGroups {
            for group in groups {
                let name = ((group["displayName"] as? String) ?? "").lowercased()
                let desc = ((group["description"] as? String) ?? "").lowercased()
                let isClaude = name.contains("claude") || desc.contains("claude") || name.contains("3p") || desc.contains("3p") || name.contains("gpt")
                let isGemini = (name.contains("gemini") || desc.contains("gemini")) && !name.contains("argon") && !isClaude
                guard isClaude || isGemini else { continue }

                let buckets = (group["buckets"] as? [[String: Any]]) ?? []
                for bucket in buckets {
                    guard let frac = (bucket["remainingFraction"] as? NSNumber)?.doubleValue else { continue }
                    let win = ((bucket["window"] as? String) ?? "").lowercased()
                    let bid = ((bucket["bucketId"] as? String) ?? "").lowercased()
                    let bName = ((bucket["displayName"] as? String) ?? "").lowercased()
                    var resetEpoch = parseISO8601Epoch(bucket["resetTime"] as? String)

                    let is5h = win == "5h" || bid.hasSuffix("-5h") || bid.contains("5h") || bName.contains("five hour") || bName.contains("5 hour")
                    let is7d = win == "weekly" || win == "7d" || bid.contains("weekly") || bid.contains("7d") || bName.contains("weekly")

                    if is5h && resetEpoch == nil {
                        resetEpoch = isClaude ? modelClaude5hReset : modelGemini5hReset
                    }
                    let wq = AccountWindowQuota(remainingFraction: frac, resetTimeEpoch: resetEpoch)

                    if isClaude {
                        if is5h { claudePool.window5h = wq }
                        else if is7d { claudePool.window7d = wq }
                    } else if isGemini {
                        if is5h { geminiPool.window5h = wq }
                        else if is7d { geminiPool.window7d = wq }
                    }
                }
            }
        }

        if geminiPool.window5h == nil, let fallback = modelGemini5h {
            geminiPool.window5h = fallback
        }
        if claudePool.window5h == nil, let fallback = modelClaude5h {
            claudePool.window5h = fallback
        }

        let fallbackRawTier = rawTier
            ?? (summaryJSON?["subscriptionTier"] as? String)
            ?? (summaryJSON?["subscription_tier"] as? String)
            ?? (modelsJSON?["subscriptionTier"] as? String)
            ?? (modelsJSON?["subscription_tier"] as? String)
        let resolvedTier = tierKind == .unknown ? normalizeTierKind(fallbackRawTier) : tierKind

        return AccountQuotaSnapshot(
            gemini: geminiPool,
            claude: claudePool,
            subscriptionTier: resolvedTier,
            rawTier: fallbackRawTier,
            isForbidden: false,
            forbiddenReason: nil,
            lastUpdatedEpoch: nowEpoch
        )
    }
}
