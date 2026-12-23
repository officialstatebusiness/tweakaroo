import Foundation
import Network
import CryptoKit

// Network helpers for the connectors: JSON over URLSession (network trouble
// becomes `.offline`, which the scheduler retries without counting as a
// failure) and the desktop sign-in loop.
enum KHTTP {
    struct Reply { let status: Int; let json: [String: Any]; let headers: HTTPURLResponse }

    static var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpAdditionalHeaders = ["User-Agent": "Tweakaroo-Kristal/1"]
        return URLSession(configuration: c)
    }()

    // Tests swap this for a fake platform.
    static var transport: (URLRequest) async throws -> (Data, URLResponse) = { try await session.data(for: $0) }

    static func send(_ req: URLRequest) async throws -> Reply {
        do {
            let (data, resp) = try await transport(req)
            let http = resp as! HTTPURLResponse
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            return Reply(status: http.statusCode, json: obj, headers: http)
        } catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut, .dnsLookupFailed].contains(e.code) {
            throw KSyncError.offline
        }
    }

    static func request(_ url: String, method: String = "GET", query: [String: String] = [:], headers: [String: String] = [:],
                        form: [String: String]? = nil, json: Any? = nil) -> URLRequest {
        var c = URLComponents(string: url)!
        if !query.isEmpty { c.queryItems = (c.queryItems ?? []) + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: c.url!)
        r.httpMethod = method
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        if let form {
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var f = URLComponents(); f.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
            r.httpBody = f.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        }
        if let json {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: json)
        }
        return r
    }
}

// Desktop sign-in: open the platform's consent page in the default browser,
// receive the one-time code on a throwaway port on 127.0.0.1, and prove
// possession with PKCE. Platforms differ only in the authorize URL and how
// the challenge is encoded (base64url per RFC 7636; the short-video app's desktop docs
// ask for the hex form of the same SHA-256).
enum KLoopback {
    struct Result { let code: String; let redirectUri: String; let verifier: String }

    static func authorize(hexChallenge: Bool, open: @escaping (URL) -> Void,
                          build: @escaping (_ redirect: String, _ state: String, _ challenge: String) -> URL) async throws -> Result {
        var raw = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, raw.count, &raw)
        let verifier = Data(raw).base64URL
        let digest = Data(SHA256.hash(data: Data(verifier.utf8)))
        let challenge = hexChallenge ? digest.map { String(format: "%02x", $0) }.joined() : digest.base64URL
        var s = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, s.count, &s)
        let state = Data(s).base64URL

        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        let queue = DispatchQueue(label: "kristal.loopback")

        return try await withCheckedThrowingContinuation { cont in
            var done = false
            func finish(_ r: Swift.Result<Result, Error>) {
                queue.async {
                    guard !done else { return }
                    done = true
                    listener.cancel()
                    cont.resume(with: r)
                }
            }
            listener.stateUpdateHandler = { st in
                if case .ready = st, let port = listener.port {
                    let redirect = "http://127.0.0.1:\(port.rawValue)/callback"
                    DispatchQueue.main.async { open(build(redirect, state, challenge)) }
                    queue.asyncAfter(deadline: .now() + 300) { finish(.failure(KSyncError.auth("Sign-in timed out after 5 minutes"))) }
                } else if case .failed(let e) = st { finish(.failure(e)) }
            }
            listener.newConnectionHandler = { conn in
                conn.start(queue: queue)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
                    let head = data.flatMap { String(data: $0, encoding: .utf8) }?.split(separator: "\r\n").first ?? ""
                    let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                    let comps = URLComponents(string: "http://127.0.0.1\(path)")
                    let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
                    guard comps?.path == "/callback" else {
                        conn.send(content: "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                        return
                    }
                    let ok = q["state"] == state && !(q["code"] ?? "").isEmpty
                    let msg = ok ? "Connected. You can close this tab and return to Tweakaroo." : "Sign-in was cancelled or did not match. Return to Tweakaroo and try again."
                    let body = "<!doctype html><meta charset=utf-8><title>Tweakaroo</title><body style=\"font:16px system-ui;background:#0d1117;color:#e6edf3;display:grid;place-items:center;height:100vh\"><div>\(msg)</div>"
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                    if ok { finish(.success(Result(code: q["code"]!, redirectUri: "http://127.0.0.1:\(listener.port!.rawValue)/callback", verifier: verifier))) }
                    else { finish(.failure(KSyncError.auth(q["error_description"] ?? q["error"] ?? "Authorization did not complete"))) }
                }
            }
            listener.start(queue: queue)
        }
    }
}

extension Dictionary where Key == String, Value == Any {
    func obj(_ k: String) -> [String: Any] { self[k] as? [String: Any] ?? [:] }
    func arr(_ k: String) -> [[String: Any]] { self[k] as? [[String: Any]] ?? [] }
    func str(_ k: String) -> String? {
        if let s = self[k] as? String { return s }
        if let n = self[k] as? NSNumber { return n.stringValue }
        return nil
    }
    func num(_ k: String) -> Int? {
        if let n = self[k] as? NSNumber { return n.intValue }
        if let s = self[k] as? String { return Int(s) }
        return nil
    }
}
