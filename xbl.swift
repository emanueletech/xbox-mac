// xbl: turns an Xbox on and off through Xbox Live, the way the Xbox phone app does. Consoles no longer
// wake from a packet on the local network, so this needs a Microsoft sign-in, done once in the browser.
//   xbl login                 sign in (opens the browser and waits for it)
//   xbl signed                yes | no
//   xbl wake|off <live_id>    ok, or the reason it failed
//   xbl state <live_id>       On | Off | ConnectedStandby ...
//   xbl logout
// Settings come from the environment: XBL_CLIENT_ID (an app registered with Microsoft, see the README),
// XBL_CLIENT_SECRET (only if that app has one), XBL_REDIRECT (default http://localhost:8888/auth/callback).
// XBL_DEBUG=1 prints Xbox Live's raw answer to a wake or off on stderr.
// The refresh token is kept in the login keychain, written and read with /usr/bin/security.
import Foundation

let env = ProcessInfo.processInfo.environment
let clientID = env["XBL_CLIENT_ID"] ?? ""
let clientSecret = env["XBL_CLIENT_SECRET"] ?? ""
let redirect = env["XBL_REDIRECT"].flatMap { $0.isEmpty ? nil : $0 } ?? "http://localhost:8888/auth/callback"
let scope = "XboxLive.signin XboxLive.offline_access"

func say(_ s: String) -> Never { print(s); exit(s.hasPrefix("error") || s.hasPrefix("no") ? 1 : 0) }

final class Box: @unchecked Sendable { var code = 0; var data = Data() }
func http(_ url: String, method: String = "POST", headers: [String: String] = [:], body: Data? = nil) -> (Int, Data) {
    var r = URLRequest(url: URL(string: url)!); r.httpMethod = method; r.httpBody = body; r.timeoutInterval = 15
    for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
    let sem = DispatchSemaphore(value: 0), box = Box()
    URLSession.shared.dataTask(with: r) { d, resp, _ in
        box.code = (resp as? HTTPURLResponse)?.statusCode ?? 0; box.data = d ?? Data(); sem.signal()
    }.resume()
    sem.wait()
    return (box.code, box.data)
}
func json(_ d: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:] }
func form(_ p: [String: String]) -> Data {
    var c = URLComponents(); c.queryItems = p.map { URLQueryItem(name: $0.key, value: $0.value) }
    return (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)!
}

func security(_ args: [String]) -> (Int32, String) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/security"); p.arguments = args
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    do { try p.run() } catch { return (1, "") }
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return (p.terminationStatus, String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}
let item = ["-s", "xbox-mac", "-a", "xbox-live"]
func saved() -> String? { let (s, t) = security(["find-generic-password"] + item + ["-w"]); return s == 0 && !t.isEmpty ? t : nil }
func save(_ token: String) { _ = security(["add-generic-password", "-U"] + item + ["-w", token]) }

// Microsoft sign-in: trades a code or a refresh token for an access token, and keeps the new refresh token.
func oauth(_ params: [String: String]) -> String {
    var p = params; p["client_id"] = clientID; p["scope"] = scope
    if !clientSecret.isEmpty { p["client_secret"] = clientSecret }
    let (code, d) = http("https://login.live.com/oauth20_token.srf", headers: ["Content-Type": "application/x-www-form-urlencoded"], body: form(p))
    let j = json(d)
    guard code == 200, let access = j["access_token"] as? String else {
        say("error: Microsoft refused the sign-in (\(code)) \(j["error_description"] as? String ?? "")")
    }
    if let r = j["refresh_token"] as? String { save(r) }
    return access
}

// Xbox Live: access token -> user token -> XSTS token; the header is "XBL3.0 x=<user hash>;<XSTS token>".
func authorization() -> String {
    guard !clientID.isEmpty else { say("no-client-id") }
    guard let refresh = saved() else { say("not-signed-in") }
    let access = oauth(["grant_type": "refresh_token", "refresh_token": refresh])
    func token(_ url: String, _ body: [String: Any]) -> [String: Any] {
        let (code, d) = http(url, headers: ["Content-Type": "application/json", "x-xbl-contract-version": "1"], body: try? JSONSerialization.data(withJSONObject: body))
        guard code == 200 else { say("error: Xbox Live refused the sign-in (\(code))") }
        return json(d)
    }
    let user = token("https://user.auth.xboxlive.com/user/authenticate", [
        "RelyingParty": "http://auth.xboxlive.com", "TokenType": "JWT",
        "Properties": ["AuthMethod": "RPS", "SiteName": "user.auth.xboxlive.com", "RpsTicket": "d=\(access)"]])
    let xsts = token("https://xsts.auth.xboxlive.com/xsts/authorize", [
        "RelyingParty": "http://xboxlive.com", "TokenType": "JWT",
        "Properties": ["UserTokens": [user["Token"] as? String ?? ""], "SandboxId": "RETAIL"]])
    let hash = (((xsts["DisplayClaims"] as? [String: Any])?["xui"] as? [[String: Any]])?.first?["uhs"] as? String) ?? ""
    return "XBL3.0 x=\(hash);\(xsts["Token"] as? String ?? "")"
}
func xccs(_ auth: String) -> [String: String] {
    ["Authorization": auth, "Accept-Language": "en-US", "x-xbl-contract-version": "4", "x-xbl-client-name": "XboxApp",
     "x-xbl-client-type": "UWA", "x-xbl-client-version": "39.39.22001.0", "skillplatform": "RemoteManagement",
     "Content-Type": "application/json"]
}
func power(_ command: String, _ liveID: String) -> Never {
    let body: [String: Any] = ["destination": "Xbox", "type": "Power", "command": command, "sessionId": UUID().uuidString.lowercased(),
                               "sourceId": "com.microsoft.smartglass", "parameters": [[String: String]()], "linkedXboxId": liveID]
    let (code, d) = http("https://xccs.xboxlive.com/commands", headers: xccs(authorization()), body: try? JSONSerialization.data(withJSONObject: body))
    if env["XBL_DEBUG"] != nil { FileHandle.standardError.write(Data("\(code) ".utf8) + d + Data("\n".utf8)) }
    guard code == 200 else { say("error: Xbox Live answered \(code) \(String(decoding: d, as: UTF8.self).prefix(160))") }
    // A 200 only means Xbox Live took the request: whether the console got it is in status.errorCode.
    let status = json(d)["status"] as? [String: Any] ?? [:]
    let outcome = status["errorCode"] as? String ?? "OK"
    say(outcome == "OK" ? "ok" : "error: the console did not take the command (\(outcome)) \(status["errorMessage"] as? String ?? "")")
}

// Waits on the redirect address for the browser to come back with the sign-in code.
func waitForCode(port: UInt16) -> String? {
    let s = socket(AF_INET, SOCK_STREAM, 0); var one: Int32 = 1
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bound = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    guard bound == 0, listen(s, 4) == 0 else { return nil }
    defer { close(s) }
    let deadline = Date().addingTimeInterval(300)
    while Date() < deadline {
        var pfd = pollfd(fd: s, events: Int16(POLLIN), revents: 0)
        guard poll(&pfd, 1, 1000) > 0 else { continue }
        let c = accept(s, nil, nil); guard c >= 0 else { continue }
        var buf = [UInt8](repeating: 0, count: 8192); let n = read(c, &buf, buf.count)
        let target = String(decoding: buf[0..<max(n, 0)], as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let code = URLComponents(string: "http://localhost" + target)?.queryItems?.first { $0.name == "code" }?.value
        let page = "<body style='font:17px -apple-system,sans-serif;background:#14151b;color:#fff;text-align:center;padding-top:18vh'>"
            + (code != nil ? "<h2>Xbox + Mac</h2><p>Signed in. You can close this window.</p>" : "<p>No sign-in code here.</p>")
        let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\nContent-Length: \(page.utf8.count)\r\n\r\n\(page)"
        _ = resp.withCString { write(c, $0, strlen($0)) }; close(c)
        if let code { return code }
    }
    return nil
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "signed":
    say(!clientID.isEmpty && saved() != nil ? "yes" : "no")
case "logout":
    _ = security(["delete-generic-password"] + item); say("ok")
case "login":
    guard !clientID.isEmpty else { say("no-client-id") }
    var u = URLComponents(string: "https://login.live.com/oauth20_authorize.srf")!
    u.queryItems = ["client_id": clientID, "response_type": "code", "approval_prompt": "auto", "scope": scope, "redirect_uri": redirect]
        .map { URLQueryItem(name: $0.key, value: $0.value) }
    let open = Process(); open.executableURL = URL(fileURLWithPath: "/usr/bin/open"); open.arguments = [u.url!.absoluteString]
    try? open.run()
    guard let code = waitForCode(port: UInt16(URL(string: redirect)?.port ?? 8888)) else { say("error: no sign-in arrived within 5 minutes") }
    _ = oauth(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect])
    say("ok")
case "wake" where args.count > 2: power("WakeUp", args[2])
case "off" where args.count > 2: power("TurnOff", args[2])
case "state" where args.count > 2:
    let (code, d) = http("https://xccs.xboxlive.com/consoles/\(args[2])", method: "GET", headers: xccs(authorization()))
    say(code == 200 ? (json(d)["powerState"] as? String ?? "unknown") : "error: Xbox Live answered \(code)")
default:
    FileHandle.standardError.write("usage: xbl login | signed | logout | wake <live_id> | off <live_id> | state <live_id>\n".data(using: .utf8)!); exit(2)
}
