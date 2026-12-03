import Foundation
import CryptoKit
import WebKit

/// EXPERIMENTAL. YouTube has no public way to get a song's audio; this talks to the same internal "innertube" API the official
/// apps use (search + player), the way yt-dlp does, straight from the phone: no Piped or any other middleman server.
/// It is against YouTube's terms of service, it breaks whenever YouTube changes the API or starts requiring new tokens, and it has
/// NEVER been run against the live service by the person who wrote it (the build environment has no access). Every failure is
/// reported with the exact step and HTTP status so it can be fixed from the message.
struct YTVideo: Identifiable, Hashable {
    let id: String          // video id
    let title: String
    let channel: String
    let length: String      // "3:45" or ""
    var thumbnail: URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }
}

struct YTError: Error { let text: String; var fatal = false }

enum YouTube {
    private struct Client {
        let name: String, id: String, body: [String: Any], ua: String
        var version: String { body["clientVersion"] as? String ?? "" }
    }

    // Client identities as yt-dlp used them in early 2025. They go stale: if YouTube rejects them, bump these first.
    private static let web = Client(name: "WEB", id: "1", body: ["clientName": "WEB", "clientVersion": "2.20250101.01.00", "hl": "en", "gl": "US"],
                                    ua: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1")
    private static let ios = Client(name: "IOS", id: "5",
        body: ["clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": "en", "gl": "US"],
        ua: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)")
    // The TV client accepts a signed-in session and, unlike the iOS/Android clients, has not needed a PO token for the stream itself.
    private static let tv = Client(name: "TVHTML5", id: "7",
        body: ["clientName": "TVHTML5", "clientVersion": "7.20250312.16.00", "hl": "en", "gl": "US"],
        ua: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version")
    private static let androidVR = Client(name: "ANDROID_VR", id: "28",
        body: ["clientName": "ANDROID_VR", "clientVersion": "1.60.19", "deviceMake": "Oculus", "deviceModel": "Quest 3", "osName": "Android", "osVersion": "12L", "androidSdkVersion": 32, "hl": "en", "gl": "US"],
        ua: "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip")

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 25; c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    // MARK: input parsing

    /// Video id from a pasted link (watch?v=, youtu.be/, shorts/, embed/, music.youtube.com) or a bare 11-character id.
    static func videoID(from text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let idChars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        func valid(_ s: String) -> Bool { s.count == 11 && s.unicodeScalars.allSatisfy { idChars.contains($0) } }
        if valid(t) { return t }
        guard let u = URLComponents(string: t), let host = u.host?.lowercased(), host.contains("youtube.com") || host == "youtu.be" || host.hasSuffix(".youtu.be") else { return nil }
        if let v = u.queryItems?.first(where: { $0.name == "v" })?.value, valid(v) { return v }
        let parts = u.path.split(separator: "/").map(String.init)
        if host.contains("youtu.be"), let f = parts.first, valid(f) { return f }
        if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0]), valid(parts[1]) { return parts[1] }
        return nil
    }

    // MARK: JSON helpers

    // MARK: Google sign-in (cookies from the in-app web view)

    struct Auth { let cookie: String; let sapisid: String }

    /// The YouTube cookies of the web view the user signed in with, or nil when not signed in.
    static func auth() async -> Auth? {
        let all = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let yt = all.filter { $0.domain.contains("youtube.com") }
        guard let sid = yt.first(where: { $0.name == "SAPISID" })?.value ?? yt.first(where: { $0.name == "__Secure-3PAPISID" })?.value else { return nil }
        return Auth(cookie: yt.map { "\($0.name)=\($0.value)" }.joined(separator: "; "), sapisid: sid)
    }

    static func signOut() async {
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records.filter { $0.displayName.contains("youtube") || $0.displayName.contains("google") })
    }

    private static func post(_ path: String, client: Client, body: [String: Any], auth: Auth? = nil) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/\(path)?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(client.ua, forHTTPHeaderField: "User-Agent")
        req.setValue(client.id, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        if let auth {
            let ts = Int(Date().timeIntervalSince1970), origin = "https://www.youtube.com"
            let digest = Insecure.SHA1.hash(data: Data("\(ts) \(auth.sapisid) \(origin)".utf8)).map { String(format: "%02x", $0) }.joined()
            req.setValue("SAPISIDHASH \(ts)_\(digest)", forHTTPHeaderField: "Authorization")
            req.setValue(auth.cookie, forHTTPHeaderField: "Cookie")
            req.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
            req.setValue(origin, forHTTPHeaderField: "X-Origin")
        }
        var b = body; b["context"] = ["client": client.body]
        req.httpBody = try JSONSerialization.data(withJSONObject: b)
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw YTError(text: "YouTube \(path) answered HTTP \(code) (\(client.name)).") }
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw YTError(text: "YouTube \(path): unreadable answer.") }
        return j
    }

    /// Every value stored under `key`, anywhere in the tree (the search page layout changes often; this does not care where things are).
    private static func collect(_ any: Any, key: String, into out: inout [[String: Any]]) {
        if let d = any as? [String: Any] {
            for (k, v) in d {
                if k == key, let m = v as? [String: Any] { out.append(m) } else { collect(v, key: key, into: &out) }
            }
        } else if let a = any as? [Any] { for v in a { collect(v, key: key, into: &out) } }
    }

    private static func text(_ any: Any?) -> String {
        guard let d = any as? [String: Any] else { return "" }
        if let s = d["simpleText"] as? String { return s }
        if let runs = d["runs"] as? [[String: Any]] { return runs.compactMap { $0["text"] as? String }.joined() }
        return ""
    }

    // MARK: search

    static func search(_ query: String) async throws -> [YTVideo] {
        let j = try await post("search", client: web, body: ["query": query, "params": "EgIQAQ%3D%3D"])   // filter: videos only
        var found: [[String: Any]] = []
        collect(j, key: "videoRenderer", into: &found)
        var seen = Set<String>(), out: [YTVideo] = []
        for r in found {
            guard let id = r["videoId"] as? String, seen.insert(id).inserted else { continue }
            let ch = text(r["ownerText"]).isEmpty ? text(r["longBylineText"]) : text(r["ownerText"])
            out.append(YTVideo(id: id, title: text(r["title"]), channel: ch, length: text(r["lengthText"])))
        }
        if out.isEmpty { throw YTError(text: "No videos found (or YouTube changed its search answer).") }
        return out
    }

    // MARK: stream lookup

    struct Stream { let url: URL?; let hls: URL?; let size: Int?; let ua: String; let title: String; let seconds: Int }

    /// Asks the player endpoint, as one client, for an audio-only MP4 (AAC) stream with a plain URL.
    private static func resolve(_ id: String, client: Client, auth: Auth?) async throws -> Stream {
        let j = try await post("player", client: client, body: ["videoId": id, "contentCheckOk": true, "racyCheckOk": true], auth: auth)
        let ps = j["playabilityStatus"] as? [String: Any]
        if let st = ps?["status"] as? String, st != "OK" { throw YTError(text: "\(client.name): \(st) \((ps?["reason"] as? String) ?? "")") }
        let vd = j["videoDetails"] as? [String: Any]
        let secs = Int((vd?["lengthSeconds"] as? String) ?? "") ?? 0
        let title = (vd?["title"] as? String) ?? "YouTube"
        let sd = j["streamingData"] as? [String: Any]
        let formats = ((sd?["adaptiveFormats"] as? [[String: Any]]) ?? []) + ((sd?["formats"] as? [[String: Any]]) ?? [])
        // audio/mp4 decodes with AVFoundation; webm/opus does not. Prefer audio-only, ~128 kbps.
        let audio = formats.filter { (($0["mimeType"] as? String) ?? "").hasPrefix("audio/mp4") && $0["url"] is String }
            .sorted { abs(($0["bitrate"] as? Int ?? 0) - 130_000) < abs(($1["bitrate"] as? Int ?? 0) - 130_000) }
        let hls = (sd?["hlsManifestUrl"] as? String).flatMap { URL(string: $0) }
        if let f = audio.first, let s = f["url"] as? String, let u = URL(string: s) {
            return Stream(url: u, hls: hls, size: Int((f["contentLength"] as? String) ?? ""), ua: client.ua, title: title, seconds: secs)
        }
        if hls != nil { return Stream(url: nil, hls: hls, size: nil, ua: client.ua, title: title, seconds: secs) }
        throw YTError(text: "\(client.name): no audio stream with a plain URL and no HLS manifest")
    }

    /// Tries each client in turn, resolving AND downloading, because a stream URL can look fine and still be refused when fetched.
    /// Likely cause of "403 after the first ~1 MB / only tiny videos work": YouTube wants a "PO token" on stream URLs from some clients
    /// (iOS) for anything past the first megabyte. The Android VR client is asked first because it is the one that has not needed one.
    static func audioFile(_ id: String, progress: @escaping @Sendable (Double) -> Void) async throws -> (file: URL, title: String, seconds: Int) {
        var problems: [String] = []
        let auth = await auth()
        if auth == nil { problems.append("not signed in") }
        for client in (auth != nil ? [tv, androidVR, ios] : [androidVR, ios]) {
            do {
                let s = try await resolve(id, client: client, auth: client.name == "TVHTML5" || client.name == "WEB" ? auth : nil)
                if s.seconds > 720 { var e = YTError(text: "That video is longer than 12 minutes."); e.fatal = true; throw e }
                var problem = ""
                if s.url != nil {
                    do { return (try await download(s, progress: progress), s.title, s.seconds) }
                    catch let e as YTError { problem = e.text }
                }
                if let hls = s.hls {                                            // the HTTPS link is refused: try the HLS manifest
                    do { return (try await YouTubeHLS.download(manifest: hls, ua: s.ua, progress: progress), s.title, s.seconds) }
                    catch let e as YTError { problem += (problem.isEmpty ? "" : " / ") + e.text }
                }
                throw YTError(text: problem.isEmpty ? "no usable stream" : problem)
            } catch let e as YTError {
                if e.fatal { throw e }
                problems.append(e.text.hasPrefix(client.name) ? e.text : "\(client.name): \(e.text)")
            } catch { problems.append("\(client.name): \(error.localizedDescription)") }
        }
        throw YTError(text: "Couldn’t get the audio. " + problems.joined(separator: " | "))
    }

    // MARK: download

    /// One byte range. googlevideo wants the range as a `range=a-b` URL parameter (what the official players and yt-dlp send); a `Range`
    /// header is accepted for the first request but the next one was answered 403 (reported on a real phone). Try the parameter first,
    /// then the header.
    private static func fetch(_ s: Stream, from a: Int, to b: Int) async throws -> (Data, Int) {
        var lastCode = 0
        guard let streamURL = s.url else { throw YTError(text: "no HTTPS stream") }
        for useParam in [true, false] {
            var req: URLRequest
            if useParam, var c = URLComponents(url: streamURL, resolvingAgainstBaseURL: false) {
                var q = (c.queryItems ?? []).filter { $0.name != "range" }
                q.append(URLQueryItem(name: "range", value: "\(a)-\(b)"))
                c.queryItems = q
                req = URLRequest(url: c.url ?? streamURL)
            } else {
                req = URLRequest(url: streamURL)
                req.setValue("bytes=\(a)-\(b)", forHTTPHeaderField: "Range")
            }
            req.setValue(s.ua, forHTTPHeaderField: "User-Agent")
            req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
            req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 || code == 206 { return (data, code) }
            lastCode = code
        }
        throw YTError(text: "Download failed: HTTP \(lastCode) at \(a / 1024) KB (tried the range as a URL parameter and as a header).")
    }

    /// Downloads in 10 MiB ranges (a normal song is one request) into a temp .m4a file.
    static func download(_ s: Stream, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("yt-\(UUID().uuidString).m4a")
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let h = try FileHandle(forWritingTo: dest)
        defer { try? h.close() }
        let chunk = 10 << 20
        var offset = 0
        do {
            while true {
                let (data, code) = try await fetch(s, from: offset, to: offset + chunk - 1)
                try h.write(contentsOf: data)
                offset += data.count
                if let size = s.size { progress(min(1, Double(offset) / Double(size))) }
                if data.count < chunk || code == 200 { break }                    // 200 means the server ignored the range and sent everything
                if let size = s.size, offset >= size { break }
                if offset > 80 << 20 { throw YTError(text: "Stream is too large.") }
            }
        } catch { try? FileManager.default.removeItem(at: dest); throw error }
        guard offset > 10_000 else { try? FileManager.default.removeItem(at: dest); throw YTError(text: "Download was empty.") }
        return dest
    }
}
