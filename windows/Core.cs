using System.Collections.Concurrent;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace EKRadio;

public class RadioError(string message) : Exception(message);

public record Update(string Version, string Url, string Sha256);

public class Channel : INotifyPropertyChanged
{
    public string Id { get; set; } = Guid.NewGuid().ToString();
    public string Name { get; set; } = "";
    public string Freq { get; set; } = "";
    public string Genre { get; set; } = "Variety";
    public string Source { get; set; } = "";  // "https://…" 또는 방송사가 주소를 발급하는 채널은 "kbs:21" 형태
    public string? Region { get; set; }  // 직접 추가한 채널에는 없다
    [JsonPropertyName("logo")] public string? LogoName { get; set; }  // logos 폴더의 파일 이름. 없으면 Id와 같은 이름을 찾는다
    bool on = true;
    public bool On
    {
        get => on;
        set { on = value; PropertyChanged?.Invoke(this, new(nameof(On))); }
    }

    [JsonIgnore] public string Title => $"{Name} {Freq}".Trim();
    [JsonIgnore] public string? Logo => Path.Combine(AppContext.BaseDirectory, "logos", (LogoName ?? Id) + ".png") is var file && File.Exists(file) ? file : null;

    bool listening;
    [JsonIgnore]
    public bool Listening
    {
        get => listening;
        set { listening = value; PropertyChanged?.Invoke(this, new(nameof(Listening))); }
    }
    public event PropertyChangedEventHandler? PropertyChanged;

    public Channel Copy()
    {
        var copy = (Channel)MemberwiseClone();
        copy.PropertyChanged = null;
        return copy;
    }

    static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };
    public static List<Channel> Load(string file) => JsonSerializer.Deserialize<List<Channel>>(File.ReadAllText(file), Json)!;

    /// <summary>1.2까지 저장된 목록에는 지역이 없다. 지역을 채우고 그 뒤에 생긴 채널(기본으로 꺼져 있다)을 더한다.</summary>
    public static List<Channel> AddRegions(List<Channel> saved, List<Channel> defaults)
    {
        if (saved.Any(c => c.Region is not null)) return saved;
        foreach (var channel in saved) channel.Region = defaults.Find(c => c.Id == channel.Id)?.Region;
        return [.. saved, .. defaults.Where(c => !c.On && saved.All(s => s.Id != c.Id))];
    }

    public static void Save(string file, IEnumerable<Channel> channels)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(file)!);
        Core.Replace(file, JsonSerializer.SerializeToUtf8Bytes(channels, Json));
    }
}

public static class Core
{
    public const int Port = 18951;
    public static readonly string RelayAddress = $"http://127.0.0.1:{Port}/";

    static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10), DefaultRequestHeaders = { { "User-Agent", "Mozilla/5.0" } } };

    /// <summary>쓰다가 멈춰도 원래 파일이 깨지지 않도록 옆에 다 쓴 뒤 바꿔 넣는다.</summary>
    public static void Replace(string file, byte[] content)
    {
        File.WriteAllBytes(file + ".tmp", content);
        File.Move(file + ".tmp", file, overwrite: true);
    }

    public static bool IsWebAddress(string address) =>
        Uri.TryCreate(address.Trim(), UriKind.Absolute, out var url) && url.Scheme is "http" or "https" && url.Host != "";

    /// <summary>GitHub 최신 릴리스가 지금 버전보다 새것이고 윈도우용 설치 파일이 있으면 알려 준다.</summary>
    public static Update? NewerRelease(string json, string current)
    {
        using var release = JsonDocument.Parse(json);
        var version = release.RootElement.GetProperty("tag_name").GetString()!.TrimStart('v');
        if (Version.Parse(version) <= Version.Parse(current)) return null;
        foreach (var asset in release.RootElement.GetProperty("assets").EnumerateArray())
            if (asset.GetProperty("name").GetString()!.EndsWith("-Setup.exe"))
                return new Update(version, asset.GetProperty("browser_download_url").GetString()!, (asset.GetProperty("digest").GetString() ?? "").Replace("sha256:", ""));
        return null;
    }

    public static async Task<Update?> FindUpdate(string current) =>
        NewerRelease(await Http.GetStringAsync("https://api.github.com/repos/YUCHANOH/EKRadio/releases/latest"), current);

    public static byte[] Verified(byte[] data, string sha256) =>
        Convert.ToHexString(SHA256.HashData(data)).Equals(sha256, StringComparison.OrdinalIgnoreCase) ? data : throw new RadioError("받은 파일이 원본과 다릅니다");

    /// <summary>설치 파일을 받아 GitHub가 알려 준 SHA-256과 같을 때만 저장한다.</summary>
    public static async Task<string> Download(Update update)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        var file = Path.Combine(Path.GetTempPath(), $"EKRadio-{update.Version}-Setup.exe");
        await File.WriteAllBytesAsync(file, Verified(await http.GetByteArrayAsync(update.Url), update.Sha256));
        return file;
    }

    /// <summary>부산MBC 방송 주소에 들어가는 오늘 날짜(한국 시간 yyMMdd). 숫자마다 정해진 글자로 바뀐다.</summary>
    public static string BusanDate(DateTimeOffset now) =>
        string.Concat(now.ToOffset(TimeSpan.FromHours(9)).ToString("yyMMdd", CultureInfo.InvariantCulture).Select(d => "qhsagbjcpd"[d - '0']));

    /// <summary>채널의 Source를 재생할 주소로 바꾼다. KBS, MBC, SBS는 만료되는 주소를 주므로 매번 새로 받는다.</summary>
    public static async Task<string> Resolve(string source)
    {
        var code = source[(source.IndexOf(':') + 1)..];
        var address = source;
        if (source.StartsWith("kbs:"))
        {
            using var json = JsonDocument.Parse(await Http.GetStringAsync($"https://cfpwwwapi.kbs.co.kr/api/v1/landing/live/channel_code/{code}"));
            address = json.RootElement.GetProperty("channel_item").EnumerateArray()
                .First(i => i.GetProperty("media_type").GetString() is "radio" or "local").GetProperty("service_url").GetString()!;
        }
        else if (source.StartsWith("mbc:"))
            address = await Http.GetStringAsync($"https://sminiplay.imbc.com/aacplay.ashx?agent=webapp&channel={code}");
        else if (source.StartsWith("bsmbc:"))
            address = $"https://brook.bsmbc.com/live/BusanMBC_{code}_onairstream.{BusanDate(DateTimeOffset.UtcNow)}/playlist.m3u8";
        else if (source.StartsWith("sbs:"))
            address = await Http.GetStringAsync($"https://apis.sbs.co.kr/play-api/1.0/livestream/{code}?protocol=hls&ssl=Y");
        address = address.Trim();
        return IsWebAddress(address) ? address : throw new RadioError($"스트림 주소가 아님: {address[..Math.Min(100, address.Length)]}");
    }

    /// <summary>방송을 output 형식으로 바꿔 표준 출력으로 내보내는 ffmpeg를 실행한다.</summary>
    public static Process Launch(string ffmpeg, string url, Action<string> detail, params string[] output)
    {
        string[] arguments = ["-nostdin", "-loglevel", "error", "-rw_timeout", "15000000", "-i", url, "-vn", "-ar", "44100", "-ac", "2", .. output, "-"];
        var process = Process.Start(new ProcessStartInfo(ffmpeg, arguments)
        {
            CreateNoWindow = true, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
        })!;
        process.ErrorDataReceived += (_, e) => { if (!string.IsNullOrWhiteSpace(e.Data)) detail(e.Data); };
        process.BeginErrorReadLine();
        return process;
    }

    /// <summary>게임 라디오 목록(live_streams.sii) 내용에서 우리 채널을 channels로 바꿔 돌려준다. 비어 있으면 모두 뺀다.</summary>
    public static string SetChannels(string sii, IEnumerable<Channel> channels)
    {
        const string label = " stream_data: ";
        var newline = sii.Contains("\r\n") ? "\r\n" : "\n";
        var lines = sii.Split(newline).ToList();
        var head = lines.FindIndex(l => l.StartsWith(label, StringComparison.Ordinal));
        var old = lines.Skip(head + 1).TakeWhile(l => l.StartsWith(" stream_data[", StringComparison.Ordinal)).ToList();
        var entries = old.Select(l => l[(l.IndexOf("]: ", StringComparison.Ordinal) + 3)..]).ToList();
        if (head < 0 || !int.TryParse(lines[head][label.Length..], out var count) || count != entries.Count
            || entries.Any(e => e.Length < 2 || e[0] != '"' || e[^1] != '"'))
            throw new RadioError("live_streams.sii 형식이 예상과 달라 수정하지 않았습니다.");
        var all = channels.Select(c => $"\"{RelayAddress}{c.Id}|{Clean(c.Title)}|{Clean(c.Genre)}|KO|128|1\"")
            .Concat(entries.Where(e => !e.StartsWith('"' + RelayAddress, StringComparison.Ordinal))).ToList();
        lines.RemoveRange(head, old.Count + 1);
        lines.InsertRange(head, all.Select((e, i) => $" stream_data[{i}]: {e}").Prepend(label + all.Count));
        return string.Join(newline, lines);

        // | 와 " 는 목록 파일의 구분 기호라 이름에 들어가면 파일이 깨진다. ASCII가 아닌 글자는 게임처럼 \xNN으로 적는다.
        static string Clean(string text) => string.Concat(Encoding.UTF8.GetBytes(text).Select(b =>
            b is (byte)'|' or (byte)'"' or (byte)'\\' or < 32 ? " " : b < 128 ? ((char)b).ToString() : $"\\x{b:x2}"));
    }

    public static string ListFile(string gameFolder) => Path.Combine(gameFolder, "live_streams.sii");

    // Latin1로 읽고 쓰면 어떤 바이트든 그대로 보존된다.
    static string ReadList(string gameFolder) => Encoding.Latin1.GetString(File.ReadAllBytes(ListFile(gameFolder)));

    public static bool IsInstalled(string gameFolder)
    {
        try { return ReadList(gameFolder).Contains('"' + RelayAddress); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }

    public static void UpdateGame(string gameFolder, IEnumerable<Channel> channels)
    {
        var file = ListFile(gameFolder);
        if (!File.Exists(file))
            throw new RadioError("이 폴더에 라디오 목록(live_streams.sii)이 없습니다. 게임을 한 번 실행해 라디오를 열거나 유로트럭 폴더를 확인하세요.");
        var old = ReadList(gameFolder);
        var updated = SetChannels(old, channels);
        if (updated == old) return;
        if (!File.Exists(file + ".bak")) File.Copy(file, file + ".bak");
        Replace(file, Encoding.Latin1.GetBytes(updated));
    }
}

/// <summary>게임이 http://127.0.0.1:18951/&lt;채널 id&gt; 로 접속하면 그 방송을 MP3로 바꿔 보내는 작은 서버.</summary>
/// <param name="note">사용자에게 보일 상태</param>
/// <param name="detail">로그에만 남길 ffmpeg 오류</param>
public class Relay(string ffmpeg, Func<string, Channel?> find, Action<string> note, Action<string> detail)
{
    TcpListener? listener;
    readonly ConcurrentDictionary<TcpClient, bool> clients = new();

    public void Start()
    {
        var server = new TcpListener(IPAddress.Loopback, Core.Port);  // 이 컴퓨터 안에서만 접속할 수 있다
        if (OperatingSystem.IsWindows()) server.ExclusiveAddressUse = true;
        try { server.Start(); }
        catch (SocketException) { throw new RadioError("라디오가 이미 다른 곳에서 켜져 있습니다. 먼저 끄고 다시 시작하세요."); }
        listener = server;
        _ = Accept(server);
    }

    public void Stop()
    {
        var server = listener;
        listener = null;
        server?.Stop();
        foreach (var client in clients.Keys) client.Close();  // 보내기가 실패하면서 각 연결이 정리된다
    }

    async Task Accept(TcpListener server)
    {
        while (listener == server)
        {
            try
            {
                var client = await server.AcceptTcpClientAsync();
                _ = Task.Run(() => Serve(client));
            }
            catch (Exception e) when (e is SocketException or ObjectDisposedException or InvalidOperationException) { }  // 중지했거나, 접속하자마자 끊김
        }
    }

    static Task Respond(Stream stream, string status) =>
        stream.WriteAsync(Encoding.ASCII.GetBytes($"HTTP/1.0 {status}\r\nContent-Length: 0\r\n\r\n")).AsTask();

    /// <summary>"GET /&lt;채널 id&gt; HTTP/1.1" 에서 채널 id를 꺼낸다.</summary>
    static async Task<string?> RequestedId(Stream stream)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        var request = "";
        var buffer = new byte[2048];
        while (!request.Contains("\r\n\r\n"))
        {
            var n = await stream.ReadAsync(buffer, timeout.Token);
            if (n == 0 || request.Length > 16384) return null;
            request += Encoding.Latin1.GetString(buffer, 0, n);
        }
        return request.Split(' ', 3) is ["GET", var path, _] ? path.TrimStart('/') : null;
    }

    async Task Serve(TcpClient client)
    {
        clients[client] = true;
        Channel? channel = null;
        var started = false;
        try
        {
            using var connection = client;
            var stream = client.GetStream();
            channel = await RequestedId(stream) is { } id ? find(id) : null;
            if (channel is null) { await Respond(stream, "404 Not Found"); return; }
            while (true)  // 토큰 만료나 순간 끊김으로 ffmpeg가 끝나면 새 주소로 이어서 보낸다
            {
                Process process;
                try { process = Core.Launch(ffmpeg, await Core.Resolve(channel.Source), detail,
                    "-c:a", "libmp3lame", "-b:a", "128k", "-write_xing", "0", "-id3v2_version", "0", "-f", "mp3"); }
                catch (Exception e)  // 방송사 응답은 무엇이든 올 수 있다
                {
                    note($"{channel.Title}: 방송 주소를 받지 못했습니다 ({e.Message})");
                    if (!started) await Respond(stream, "502 Bad Gateway");
                    return;
                }
                using var _ = process;
                try
                {
                    var received = false;
                    var buffer = new byte[4096];
                    int n;
                    while ((n = await process.StandardOutput.BaseStream.ReadAsync(buffer)) > 0)
                    {
                        received = true;
                        if (!started)
                        {
                            started = true;
                            note($"{channel.Title} 재생 시작");
                            await stream.WriteAsync("HTTP/1.0 200 OK\r\nContent-Type: audio/mpeg\r\n\r\n"u8.ToArray());
                        }
                        await stream.WriteAsync(buffer.AsMemory(0, n));
                    }
                    if (!received)
                    {
                        note($"{channel.Title}: 방송이 나오지 않습니다");
                        if (!started) await Respond(stream, "502 Bad Gateway");
                        return;
                    }
                }
                finally { try { process.Kill(); } catch (InvalidOperationException) { } }
            }
        }
        catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException or OperationCanceledException or InvalidOperationException)
        {
            if (started) note($"{channel!.Title} 재생 끝");  // 게임에서 채널을 바꾸거나 라디오를 끔
        }
        finally { clients.TryRemove(client, out bool _); }
    }
}
