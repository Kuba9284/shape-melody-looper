import Foundation

/// HLS fallback for YouTube: the iOS client's HLS manifest has been served without the PO token that its plain HTTPS links now need.
/// Downloads the audio playlist, pulls the AAC out of the MPEG-TS segments (ADTS) and writes an .aac file AVAudioFile can read.
/// Written blind (no access to YouTube from the build machine): failures name the step.
enum YouTubeHLS {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 25
        return URLSession(configuration: c)
    }()

    private static func get(_ url: URL, ua: String) async throws -> Data {
        var r = URLRequest(url: url)
        r.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (d, resp) = try await session.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw YTError(text: "HLS: HTTP \(code) for \(url.lastPathComponent.prefix(24))") }
        return d
    }

    private static func attr(_ line: String, _ key: String) -> String? {
        guard let r = line.range(of: key + "=") else { return nil }
        var rest = line[r.upperBound...]
        if rest.hasPrefix("\"") { rest = rest.dropFirst(); return String(rest.prefix { $0 != "\"" }) }
        return String(rest.prefix { $0 != "," })
    }

    /// Picks the audio-only variant with the highest bandwidth (no RESOLUTION attribute), or else the smallest variant overall.
    static func audioPlaylist(master: String, base: URL) throws -> URL {
        let lines = master.components(separatedBy: .newlines)
        var best: (bw: Int, url: URL, audioOnly: Bool)?
        for (i, l) in lines.enumerated() where l.hasPrefix("#EXT-X-STREAM-INF") && i + 1 < lines.count {
            let u = lines[i + 1].trimmingCharacters(in: .whitespaces)
            guard !u.isEmpty, !u.hasPrefix("#"), let url = URL(string: u, relativeTo: base)?.absoluteURL else { continue }
            let bw = Int(attr(l, "BANDWIDTH") ?? "") ?? 0, audioOnly = attr(l, "RESOLUTION") == nil
            if let b = best {
                let better = audioOnly != b.audioOnly ? audioOnly : (audioOnly ? bw > b.bw : bw < b.bw)
                if better { best = (bw, url, audioOnly) }
            } else { best = (bw, url, audioOnly) }
        }
        if let best { return best.url }
        // some masters list audio as renditions
        for l in lines where l.hasPrefix("#EXT-X-MEDIA") && l.contains("TYPE=AUDIO") {
            if let u = attr(l, "URI"), let url = URL(string: u, relativeTo: base)?.absoluteURL { return url }
        }
        throw YTError(text: "HLS: no playlist found in the manifest")
    }

    static func segments(media: String, base: URL) throws -> [URL] {
        if media.contains("#EXT-X-MAP") { throw YTError(text: "HLS: fMP4 segments are not supported") }
        let urls = media.components(separatedBy: .newlines).compactMap { l -> URL? in
            let t = l.trimmingCharacters(in: .whitespaces)
            return t.isEmpty || t.hasPrefix("#") ? nil : URL(string: t, relativeTo: base)?.absoluteURL
        }
        if urls.isEmpty { throw YTError(text: "HLS: empty playlist") }
        return urls
    }

    /// AAC (ADTS) bytes from one MPEG-TS segment.
    static func demux(_ ts: Data) -> Data {
        let b = [UInt8](ts)
        var pmtPID = -1, aacPID = -1
        var out = Data()
        var i = 0
        while i + 188 <= b.count {
            guard b[i] == 0x47 else { i += 1; continue }                      // resync
            let pusi = b[i + 1] & 0x40 != 0
            let pid = (Int(b[i + 1] & 0x1F) << 8) | Int(b[i + 2])
            let afc = (b[i + 3] >> 4) & 3
            var p = i + 4
            if afc & 2 != 0 { p += 1 + Int(b[i + 4]) }
            let end = i + 188
            i += 188
            guard afc & 1 != 0, p < end else { continue }
            if pid == 0 && pmtPID < 0 && pusi {
                let s = p + 1 + Int(b[p])                                       // skip the pointer field
                var q = s + 8
                while q + 4 <= end - 4 && q + 4 <= b.count {
                    let prog = (Int(b[q]) << 8) | Int(b[q + 1]), ppid = (Int(b[q + 2] & 0x1F) << 8) | Int(b[q + 3])
                    if prog != 0 { pmtPID = ppid; break }
                    q += 4
                }
            } else if pid == pmtPID && aacPID < 0 && pusi {
                let s = p + 1 + Int(b[p])
                guard s + 12 <= end else { continue }
                let secLen = (Int(b[s + 1] & 0x0F) << 8) | Int(b[s + 2])
                let pil = (Int(b[s + 10] & 0x0F) << 8) | Int(b[s + 11])
                var q = s + 12 + pil
                let secEnd = min(s + 3 + secLen - 4, end)
                while q + 5 <= secEnd {
                    let type = b[q], spid = (Int(b[q + 1] & 0x1F) << 8) | Int(b[q + 2]), esLen = (Int(b[q + 3] & 0x0F) << 8) | Int(b[q + 4])
                    if type == 0x0F || type == 0x11 { aacPID = spid; break }
                    q += 5 + esLen
                }
            } else if pid == aacPID {
                var s = p
                if pusi, s + 9 <= end, b[s] == 0, b[s + 1] == 0, b[s + 2] == 1 { s += 9 + Int(b[s + 8]) }   // strip the PES header
                if s < end { out.append(contentsOf: b[s..<end]) }
            }
        }
        return out
    }

    static func download(manifest: URL, ua: String, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let masterData = try await get(manifest, ua: ua)
        guard let master = String(data: masterData, encoding: .utf8) else { throw YTError(text: "HLS: unreadable manifest") }
        let plURL = master.contains("#EXT-X-STREAM-INF") || master.contains("TYPE=AUDIO") ? try audioPlaylist(master: master, base: manifest) : manifest
        let media = plURL == manifest ? master : (String(data: try await get(plURL, ua: ua), encoding: .utf8) ?? "")
        let segs = try segments(media: media, base: plURL)
        var parts = [Data?](repeating: nil, count: segs.count)
        var done = 0
        try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            var next = 0
            func add() { if next < segs.count { let k = next, u = segs[k]; next += 1; group.addTask { (k, demux(try await get(u, ua: ua))) } } }
            for _ in 0..<4 { add() }
            while let (k, d) = try await group.next() {
                parts[k] = d; done += 1; progress(Double(done) / Double(segs.count)); add()
            }
        }
        let all = parts.compactMap { $0 }.reduce(into: Data()) { $0.append($1) }
        guard all.count > 10_000 else { throw YTError(text: "HLS: no AAC audio found in the segments") }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("yt-\(UUID().uuidString).aac")
        try all.write(to: dest)
        return dest
    }
}
