import CryptoKit
import Foundation

struct Channel: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name = ""
    var freq = ""
    var genre = "Variety"
    var source = ""  // "https://…" 또는 방송사가 주소를 발급하는 채널은 "kbs:21" 형태
    var region: String?  // 직접 추가한 채널에는 없다
    var logo: String?  // logos 폴더의 파일 이름. 없으면 id와 같은 이름을 찾는다
    var on = true

    var title: String { "\(name) \(freq)".trimmed }
}

/// 1.2까지 저장된 목록에는 지역이 없다. 지역을 채우고 그 뒤에 생긴 채널(기본으로 꺼져 있다)을 더한다.
func addRegions(_ saved: [Channel], _ defaults: [Channel]) -> [Channel] {
    if saved.contains(where: { $0.region != nil }) { return saved }
    let old = saved.map { channel in
        var channel = channel
        channel.region = defaults.first { $0.id == channel.id }?.region
        return channel
    }
    return old + defaults.filter { new in !new.on && !saved.contains { $0.id == new.id } }
}

struct RadioError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

let port: UInt16 = 18951
let relayAddress = "http://127.0.0.1:\(port)/"

// MARK: 업데이트

struct Update: Equatable {
    let version: String
    let url: URL
    let sha256: String
}

/// GitHub 최신 릴리스가 지금 버전보다 새것이고 이 컴퓨터용 설치 파일이 있으면 알려 준다.
func newerRelease(_ json: Data, than current: String, file suffix: String) throws -> Update? {
    struct Release: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: URL; let digest: String? }
        let tag_name: String
        let assets: [Asset]
    }
    let release = try JSONDecoder().decode(Release.self, from: json)
    let version = String(release.tag_name.trimmingPrefix("v"))
    guard version.compare(current, options: .numeric) == .orderedDescending,
          let asset = release.assets.first(where: { $0.name.hasSuffix(suffix) }) else { return nil }
    return Update(version: version, url: asset.browser_download_url, sha256: String((asset.digest ?? "").trimmingPrefix("sha256:")))
}

/// 메인 스레드에서 부르지 말 것.
func findUpdate(current: String) throws -> Update? {
    try newerRelease(fetch("https://api.github.com/repos/YUCHANOH/EKRadio/releases/latest"), than: current, file: ".pkg")
}

func verified(_ data: Data, sha256: String) throws -> Data {
    guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256 else { throw RadioError("받은 파일이 원본과 다릅니다") }
    return data
}

/// 설치 파일을 받아 GitHub가 알려 준 SHA-256과 같을 때만 저장한다. 메인 스레드에서 부르지 말 것.
func download(_ update: Update) throws -> URL {
    let data = try verified(fetch(update.url.absoluteString), sha256: update.sha256)
    let file = FileManager.default.temporaryDirectory.appending(path: "EKRadio-\(update.version).pkg")
    try data.write(to: file, options: .atomic)
    return file
}

// MARK: 방송 주소

private func fetch(_ address: String) throws -> Data {
    guard let url = URL(string: address) else { throw RadioError("잘못된 주소") }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
    var result = Result<Data, Error>.failure(RadioError("응답 없음"))
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, response, error in
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let error { result = .failure(error) }
        else if status != 200 { result = .failure(RadioError("서버 응답 \(status)")) }
        else if let data { result = .success(data) }
        done.signal()
    }.resume()
    done.wait()
    return try result.get()
}

/// 부산MBC 방송 주소에 들어가는 오늘 날짜(한국 시간 yyMMdd). 숫자마다 정해진 글자로 바뀐다.
func busanDate(_ now: Date = .now) -> String {
    let day = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeZone: TimeZone(identifier: "Asia/Seoul")!).year().month().day().format(now)
    return String(day.dropFirst(2).map { Array("qhsagbjcpd")[$0.wholeNumberValue!] })
}

/// 채널의 source를 재생할 주소로 바꾼다. KBS, MBC, SBS는 만료되는 주소를 주므로 매번 새로 받는다. 메인 스레드에서 부르지 말 것.
func resolve(_ source: String) throws -> URL {
    struct KBS: Decodable {
        struct Item: Decodable { let media_type, service_url: String? }
        let channel_item: [Item]
    }
    let code = source.drop { $0 != ":" }.dropFirst()
    var address = source
    if source.hasPrefix("kbs:") {
        let data = try fetch("https://cfpwwwapi.kbs.co.kr/api/v1/landing/live/channel_code/\(code)")
        address = try JSONDecoder().decode(KBS.self, from: data).channel_item.first { ["radio", "local"].contains($0.media_type) }?.service_url ?? ""  // local은 지역국
    } else if source.hasPrefix("mbc:") {
        address = String(decoding: try fetch("https://sminiplay.imbc.com/aacplay.ashx?agent=webapp&channel=\(code)"), as: UTF8.self)
    } else if source.hasPrefix("bsmbc:") {
        address = "https://brook.bsmbc.com/live/BusanMBC_\(code)_onairstream.\(busanDate())/playlist.m3u8"
    } else if source.hasPrefix("sbs:") {
        address = String(decoding: try fetch("https://apis.sbs.co.kr/play-api/1.0/livestream/\(code)?protocol=hls&ssl=Y"), as: UTF8.self)
    }
    guard let url = URL(string: address.trimmed), ["http", "https"].contains(url.scheme), url.host() != nil else {
        throw RadioError("스트림 주소가 아님: \(address.prefix(100))")
    }
    return url
}

// MARK: 게임 라디오 목록 (live_streams.sii)

/// 목록 파일 내용에서 우리 채널을 channels로 바꿔 돌려준다. 빈 목록이면 모두 뺀다.
func setChannels(_ sii: String, _ channels: [Channel]) throws -> String {
    var lines = sii.components(separatedBy: "\n")
    let countLabel = " stream_data: "
    guard let head = lines.firstIndex(where: { $0.hasPrefix(countLabel) }) else {
        throw RadioError("live_streams.sii 형식이 예상과 달라 수정하지 않았습니다.")
    }
    let old = lines[(head + 1)...].prefix { $0.hasPrefix(" stream_data[") }
    let entries = old.compactMap { line in line.range(of: "]: ").map { String(line[$0.upperBound...]) } }
    guard Int(lines[head].dropFirst(countLabel.count)) == entries.count,
          entries.allSatisfy({ $0.count > 1 && $0.hasPrefix("\"") && $0.hasSuffix("\"") }) else {
        throw RadioError("live_streams.sii 형식이 예상과 달라 수정하지 않았습니다.")
    }
    // | 와 " 는 목록 파일의 구분 기호라 이름에 들어가면 파일이 깨진다. ASCII가 아닌 글자는 게임처럼 \xNN으로 적는다.
    func clean(_ text: String) -> String {
        text.utf8.map { byte in
            switch byte {
            case UInt8(ascii: "|"), UInt8(ascii: "\""), UInt8(ascii: "\\"), 0..<32: " "
            case 128...: String(format: "\\x%02x", byte)
            default: String(UnicodeScalar(byte))
            }
        }.joined()
    }
    let ours = channels.map { "\"\(relayAddress)\($0.id)|\(clean($0.title))|\(clean($0.genre))|KO|128|1\"" }
    let all = ours + entries.filter { !$0.hasPrefix("\"\(relayAddress)") }
    lines.replaceSubrange(head...(head + old.count), with: ["\(countLabel)\(all.count)"] + all.enumerated().map { " stream_data[\($0)]: \($1)" })
    return lines.joined(separator: "\n")
}

func updateGame(_ folder: URL, _ channels: [Channel]) throws {
    let file = folder.appending(path: "live_streams.sii"), backup = folder.appending(path: "live_streams.sii.bak")
    guard FileManager.default.fileExists(atPath: file.path) else {
        throw RadioError("이 폴더에 라디오 목록(live_streams.sii)이 없습니다. 게임을 한 번 실행해 라디오를 열거나 유로트럭 폴더를 확인하세요.")
    }
    let old = try String(contentsOf: file, encoding: .utf8)
    let new = try setChannels(old, channels)
    if new == old { return }
    if !FileManager.default.fileExists(atPath: backup.path) { try FileManager.default.copyItem(at: file, to: backup) }
    try Data(new.utf8).write(to: file, options: .atomic)
}

// MARK: 중계

/// 게임이 http://127.0.0.1:18951/<채널 id> 로 접속하면 그 방송을 MP3로 바꿔 보내는 작은 서버.
final class Relay {
    let ffmpeg: URL
    let channel: (String) -> Channel?
    let note: (String) -> Void   // 사용자에게 보일 상태
    let detail: (String) -> Void  // 로그에만 남길 ffmpeg 오류
    private var listener: DispatchSourceRead?
    private let lock = NSLock()
    private var clients = Set<Int32>()

    init(ffmpeg: URL, channel: @escaping (String) -> Channel?, note: @escaping (String) -> Void, detail: @escaping (String) -> Void) {
        (self.ffmpeg, self.channel, self.note, self.detail) = (ffmpeg, channel, note, detail)
    }

    func start() throws {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        setOption(server, SO_REUSEADDR, Int32(1))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")  // 이 맥 안에서만 접속할 수 있다
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(server, 8) == 0 else {
            close(server)
            throw RadioError("라디오가 이미 다른 곳에서 켜져 있습니다. 먼저 끄고 다시 시작하세요.")
        }
        let listener = DispatchSource.makeReadSource(fileDescriptor: server)
        listener.setEventHandler { [self] in
            let client = accept(server, nil, nil)
            guard client >= 0 else { return }
            lock.withLock { _ = clients.insert(client) }
            Thread.detachNewThread { self.serve(client) }
        }
        listener.setCancelHandler { close(server) }
        listener.resume()
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        lock.withLock { clients.forEach { shutdown($0, SHUT_RDWR) } }  // 보내기가 실패하면서 각 연결이 정리된다
    }

    private func setOption<T>(_ socket: Int32, _ option: Int32, _ value: T) {
        withUnsafePointer(to: value) { _ = setsockopt(socket, SOL_SOCKET, option, $0, socklen_t(MemoryLayout<T>.size)) }
    }

    private func send(_ client: Int32, _ bytes: some Collection<UInt8>) -> Bool {
        let data = Array(bytes)
        var sent = 0
        while sent < data.count {
            let n = data[sent...].withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
            if n <= 0 { return false }
            sent += n
        }
        return true
    }

    private func respond(_ client: Int32, _ status: String) {
        _ = send(client, "HTTP/1.0 \(status)\r\nContent-Length: 0\r\n\r\n".utf8)
    }

    /// "GET /<채널 id> HTTP/1.1" 에서 채널 id를 꺼낸다.
    private func requestedId(_ client: Int32) -> String? {
        var request = "", buffer = [UInt8](repeating: 0, count: 2048)
        while !request.contains("\r\n\r\n") {
            let n = read(client, &buffer, buffer.count)
            guard n > 0, request.utf8.count < 16384 else { return nil }
            request += String(decoding: buffer[..<n], as: UTF8.self)
        }
        let words = request.split(separator: " ", maxSplits: 2)
        return words.count == 3 && words[0] == "GET" ? String(words[1].dropFirst()) : nil
    }

    private func serve(_ client: Int32) {
        defer {
            lock.withLock { _ = clients.remove(client) }
            close(client)
        }
        setOption(client, SO_NOSIGPIPE, Int32(1))
        setOption(client, SO_RCVTIMEO, timeval(tv_sec: 5, tv_usec: 0))
        guard let id = requestedId(client), let channel = channel(id) else { return respond(client, "404 Not Found") }
        var started = false
        while true {  // 토큰 만료나 순간 끊김으로 ffmpeg가 끝나면 새 주소로 이어서 보낸다
            let ffmpeg = Process(), output = Pipe(), errors = Pipe()
            do {
                ffmpeg.executableURL = self.ffmpeg
                ffmpeg.arguments = ["-nostdin", "-loglevel", "error", "-rw_timeout", "15000000", "-i", try resolve(channel.source).absoluteString,
                                    "-vn", "-c:a", "libmp3lame", "-b:a", "128k", "-ar", "44100", "-ac", "2",
                                    "-write_xing", "0", "-id3v2_version", "0", "-f", "mp3", "-"]
                ffmpeg.standardInput = FileHandle.nullDevice
                ffmpeg.standardOutput = output
                ffmpeg.standardError = errors
                errors.fileHandleForReading.readabilityHandler = { [detail] handle in
                    let data = handle.availableData
                    if data.isEmpty { handle.readabilityHandler = nil } else { detail(String(decoding: data, as: UTF8.self)) }
                }
                try ffmpeg.run()
            } catch {
                note("\(channel.title): 방송 주소를 받지 못했습니다 (\(error.localizedDescription))")
                return started ? () : respond(client, "502 Bad Gateway")
            }
            defer {
                if ffmpeg.isRunning { kill(ffmpeg.processIdentifier, SIGKILL) }  // SIGTERM은 다음 조각을 받을 때까지 기다린다
                ffmpeg.waitUntilExit()
            }
            var received = false, buffer = [UInt8](repeating: 0, count: 4096)
            while case let n = read(output.fileHandleForReading.fileDescriptor, &buffer, buffer.count), n > 0 {
                received = true
                if !started {
                    started = true
                    note("\(channel.title) 재생 시작")
                    guard send(client, "HTTP/1.0 200 OK\r\nContent-Type: audio/mpeg\r\n\r\n".utf8) else { return }
                }
                guard send(client, buffer[..<n]) else {  // 게임에서 채널을 바꾸거나 라디오를 끔
                    return note("\(channel.title) 재생 끝")
                }
            }
            if !received {
                note("\(channel.title): 방송이 나오지 않습니다")
                return started ? () : respond(client, "502 Bad Gateway")
            }
        }
    }
}
