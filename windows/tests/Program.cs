// 실행: dotnet run --project windows/tests -- <ffmpeg 경로> <시험할 방송 주소>
using EKRadio;

static void Check(bool ok, string what)
{
    if (ok) return;
    Console.WriteLine("실패: " + what);
    Environment.Exit(1);
}
static bool Fails(Action action)
{
    try { action(); return false; } catch (RadioError) { return true; }
}

const string head = "SiiNunit\n{\nlive_stream_def : _nameless.1 {\n", tail = "}\n\n}\n";
const string old = head + " stream_data: 2\n stream_data[0]: \"http://a/;x|A|Pop|AT|128|0\"\n stream_data[1]: \"http://b/|R\\xc3\\xa1dio|Pop|CZ|128|1\"\n" + tail;
static int Korean(string s) => s.Split("|KO|").Length - 1;

var channels = Channel.Load(Path.Combine(AppContext.BaseDirectory, "channels.json"));
Check(channels.Count == 16 && channels.All(c => c.On && c.Name != "" && c.Source != ""), "기본 채널 16개");
foreach (var (name, original) in new[] { ("LF", old), ("CRLF", old.Replace("\n", "\r\n")) })
{
    var added = Core.SetChannels(original, channels);
    Check(added.Contains(" stream_data: 18") && added.Contains(" stream_data[16]: \"http://a/;x|A|Pop|AT|128|0\""), name + " 기존 방송 유지");
    Check(added.Contains("/kbs-happyfm|KBS \\xed\\x95\\xb4\\xed\\x94\\xbcFM 106.1|Variety|KO|128|1\""), name + " 한글 이름 표기");
    Check(Core.SetChannels(added, channels) == added, name + " 다시 설치해도 중복되지 않음");
    Check(Korean(Core.SetChannels(added, channels.Take(3))) == 3, name + " 끈 채널은 빠짐");
    Check(Core.SetChannels(added, []) == original, name + " 삭제하면 원래대로");
}
Check(Korean(Core.SetChannels(head + " stream_data: 0\n" + tail, channels)) == 16, "빈 목록");
var bad = Core.SetChannels(old, [new Channel { Id = "x", Name = "A|B\"\\\n" }]);
Check(bad.Split('\n')[4].Count(c => c == '|') == 5 && bad.Split('\n')[4].Count(c => c == '"') == 2, "이름에 구분 기호가 있어도 안 깨짐");
Check(Fails(() => Core.SetChannels(old.Replace("stream_data: 2", "stream_data: 3"), [])), "개수가 안 맞으면 수정 안 함");
Check(Fails(() => Core.SetChannels("", [])), "빈 파일이면 수정 안 함");
Check(Fails(() => Core.Resolve("file:///etc/passwd").GetAwaiter().GetResult()), "웹 주소만 재생");

var folder = Directory.CreateTempSubdirectory().FullName;
Check(Fails(() => Core.UpdateGame(folder, channels)), "목록 파일이 없으면 알림");
var bytes = new byte[] { 0xEF, 0xBB, 0xBF }.Concat(System.Text.Encoding.UTF8.GetBytes(old.Replace("A|Pop", "가|Pop"))).ToArray();
File.WriteAllBytes(Core.ListFile(folder), bytes);
Core.UpdateGame(folder, channels);
Check(Core.IsInstalled(folder) && File.ReadAllBytes(Core.ListFile(folder) + ".bak").SequenceEqual(bytes), "설치와 백업");
Core.UpdateGame(folder, []);
Check(!Core.IsInstalled(folder) && File.ReadAllBytes(Core.ListFile(folder)).SequenceEqual(bytes), "파일을 지우면 바이트까지 원래대로");
Channel.Save(Path.Combine(folder, "new", "channels.json"), channels);
Check(Channel.Load(Path.Combine(folder, "new", "channels.json")).Select(c => c.Title).SequenceEqual(channels.Select(c => c.Title)), "채널 저장과 불러오기");
Directory.Delete(folder, true);
Console.WriteLine("목록 테스트 OK");

if (args.Length < 2) return;
var notes = new System.Collections.Concurrent.ConcurrentQueue<string>();
var station = new Channel { Id = "live", Name = "시험", Source = args[1] };
var broken = new Channel { Id = "broken", Name = "고장", Source = args[1] + ".missing" };
var relay = new Relay(args[0], id => new[] { station, broken }.FirstOrDefault(c => c.Id == id), notes.Enqueue, d => Console.WriteLine("  ffmpeg: " + d));
relay.Start();
Check(Fails(() => new Relay(args[0], _ => null, notes.Enqueue, notes.Enqueue).Start()), "두 번 켜면 알림");
using var http = new HttpClient();
Check((int)(await http.GetAsync(Core.RelayAddress + "nope")).StatusCode == 404, "모르는 채널은 404");
Check((int)(await http.GetAsync(Core.RelayAddress + "broken")).StatusCode == 502, "안 나오는 방송은 502");

static int Converters() => System.Diagnostics.Process.GetProcessesByName("ffmpeg").Length;
var before = Converters();
var response = await http.GetAsync(Core.RelayAddress + "live", HttpCompletionOption.ResponseHeadersRead);
Check(response.Content.Headers.ContentType?.MediaType == "audio/mpeg", "MP3로 응답");
var stream = await response.Content.ReadAsStreamAsync();
var data = new byte[60_000];
await stream.ReadExactlyAsync(data);
Check(data[0] == 0xFF && (data[1] & 0xE0) == 0xE0, "MP3 프레임으로 시작");
foreach (var p in System.Diagnostics.Process.GetProcessesByName("ffmpeg")) p.Kill();
await stream.ReadExactlyAsync(new byte[200_000]).AsTask().WaitAsync(TimeSpan.FromSeconds(30));
Console.WriteLine("변환이 끊겨도 이어짐");
relay.Stop();
for (var i = 0; i < 100 && Converters() > before; i++) await Task.Delay(200);
Check(Converters() <= before, "중지하면 변환 프로그램도 꺼짐");
relay.Start();
Check((int)(await http.GetAsync(Core.RelayAddress + "nope")).StatusCode == 404, "중지했다가 다시 시작");
relay.Stop();
Console.WriteLine("중계 테스트 OK: " + string.Join(" / ", notes));
