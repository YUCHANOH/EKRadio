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

check(n == 16 && Set(channels.map(\.id)).count == n, "기본 채널 16개, id 중복 없음")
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
print("OK")
