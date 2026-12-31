// 실행: ./test.sh
import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok { print("실패 (\(line)줄): \(what)"); exit(1) }
}
func fails(_ f: () throws -> some Any) -> Bool { (try? f()) == nil }

let head = "SiiNunit\n{\nlive_stream_def : _nameless.1 {\n", tail = "}\n\n}\n"
let old = head + " stream_data: 2\n stream_data[0]: \"http://a/;x|A|Pop|AT|128|0\"\n stream_data[1]: \"http://b/|R\\xc3\\xa1dio|Pop|CZ|128|1\"\n" + tail
let channels = try JSONDecoder().decode([Channel].self, from: Data(contentsOf: URL(filePath: "channels.json")))
let n = channels.count
func korean(_ s: String) -> Int { s.components(separatedBy: "|KO|").count - 1 }

let regions = ["서울특별시", "전남광주통합특별시", "부산광역시", "대구광역시", "인천광역시", "대전광역시", "울산광역시", "세종특별자치시", "경기도", "강원특별자치도", "충청북도", "충청남도", "전북특별자치도", "경상북도", "경상남도", "제주특별자치도"]
check(Set(channels.map(\.id)).count == n && channels.filter(\.on).count == 16, "id 중복 없음, 처음에는 16개만 켜짐")
check(channels.reduce(into: [String?]()) { if $0.last != $1.region { $0.append($1.region) } } == regions, "16개 지역이 순서대로 묶여 있음")
check(channels.allSatisfy { $0.logo == nil || FileManager.default.fileExists(atPath: "logos/\($0.logo!).png") }, "로고 파일이 있음")

var saved = channels.filter(\.on).dropFirst().map { var c = $0; c.region = nil; return c }  // 1.2에서 첫 채널을 지우고
saved[0].on = false
saved.append(Channel(id: "mine", name: "내 채널", source: "https://x"))
let moved = addRegions(saved, channels)
check(moved.count == n && moved[0].region == regions[0] && !moved[0].on && !moved.contains { $0.id == channels[0].id }, "1.2 목록에 지역과 새 채널을 더하고 끈 채널·지운 채널은 그대로")
check(moved.first { $0.id == "mine" }?.region == nil && moved.filter(\.on).count == 15, "직접 추가한 채널은 그대로, 새 채널은 꺼짐")
check(addRegions(moved, channels) == moved, "한 번만 더함")
check(busanDate(Date(timeIntervalSince1970: 1_798_642_799)) == "sjhsaq" && busanDate(Date(timeIntervalSince1970: 1_798_642_800)) == "sjhsah", "부산MBC 날짜는 한국 자정에 바뀜")
let new = try setChannels(old, channels)
check(new.hasPrefix(head + " stream_data: \(n + 2)\n") && new.hasSuffix(tail), "개수와 앞뒤 내용")
check(new.contains(" stream_data[\(n)]: \"http://a/;x|A|Pop|AT|128|0\"\n"), "기존 방송 유지")
check(new.contains("/kbs-happyfm|KBS \\xed\\x95\\xb4\\xed\\x94\\xbcFM 106.1|Variety|KO|128|1\"\n"), "한글 이름 표기")
check(new.utf8.allSatisfy { $0 < 128 }, "ASCII만 사용")
check(try setChannels(new, channels) == new, "다시 설치해도 중복되지 않음")
check(korean(try setChannels(new, Array(channels.prefix(3)))) == 3, "끈 채널은 빠짐")
check(try setChannels(new, []) == old, "삭제하면 원래대로")
check(korean(try setChannels(head + " stream_data: 0\n" + tail, channels)) == n, "빈 목록")

let bad = try setChannels(old, [Channel(id: "x", name: "A|B\"\\\n", source: "https://x")])
let badLine = bad.components(separatedBy: "\n")[4]
check(badLine.filter { $0 == "|" }.count == 5 && badLine.filter { $0 == "\"" }.count == 2, "이름에 구분 기호가 있어도 안 깨짐")
check(try setChannels(bad, []) == old, "그래도 삭제하면 원래대로")

check(fails { try setChannels(old.replacing("stream_data: 2", with: "stream_data: 3"), []) }, "개수가 안 맞으면 수정 안 함")
check(fails { try setChannels(old.replacing("\n", with: "\r\n"), []) }, "모르는 줄바꿈이면 수정 안 함")
check(fails { try resolve("file:///etc/passwd") }, "웹 주소만 재생")
check(try resolve("https://x/a.m3u8").absoluteString == "https://x/a.m3u8", "직접 입력한 주소는 그대로")
func release(_ tag: String, _ digest: String = "\"sha256:ab\"") -> Data {
    Data("""
        {"tag_name": "\(tag)", "assets": [{"name": "EKRadio-Setup.exe", "browser_download_url": "https://x/e", "digest": null},
        {"name": "EKRadio.pkg", "browser_download_url": "https://x/p", "digest": \(digest)}]}
        """.utf8)
}
check(try newerRelease(release("v1.10"), than: "1.9", file: ".pkg") == Update(version: "1.10", url: URL(string: "https://x/p")!, sha256: "ab"), "1.10은 1.9보다 새 버전")
for old in ["v1.9", "v1.8"] { check(try newerRelease(release(old), than: "1.9", file: ".pkg") == nil, "\(old)은 새 버전 아님") }
check(try newerRelease(release("v2.0"), than: "1.9", file: ".dmg") == nil, "이 컴퓨터용 파일이 없으면 알리지 않음")
let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
check(try verified(Data("abc".utf8), sha256: abc) == Data("abc".utf8), "해시가 같으면 받음")
check(fails { try verified(Data("abd".utf8), sha256: abc) } && fails { try verified(Data("abc".utf8), sha256: "") }, "해시가 없거나 다르면 버림")
print("OK")
