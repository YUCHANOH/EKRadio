using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using Microsoft.Win32;

namespace EKRadio;

/// <summary>화면에서 한 지역으로 묶인 채널들</summary>
public class Region(string name, List<Channel> channels) : INotifyPropertyChanged
{
    public const string Own = "직접 추가";
    public string Name => name;
    public List<Channel> Channels => channels;
    public bool Open { get; set; }
    public int On => channels.Count(c => c.On);
    public string Count => $"{channels.Count}개 중 {On}개 켜짐";
    public event PropertyChangedEventHandler? PropertyChanged;
    public void Refresh() => PropertyChanged?.Invoke(this, new(null));
}

public partial class MainWindow : Window
{
    const string RadioHint = "게임하는 동안 켜 두세요. 이 창을 닫으면 함께 꺼집니다.";
    static readonly string Support = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "EKRadio");
    static readonly string ChannelFile = Path.Combine(Support, "channels.json"), FolderFile = Path.Combine(Support, "folder.txt"), OnlyOnFile = Path.Combine(Support, "only-on.txt");
    static readonly string DefaultChannelFile = Path.Combine(AppContext.BaseDirectory, "channels.json");
    static readonly string Ffmpeg = Path.Combine(AppContext.BaseDirectory, "ffmpeg.exe");
    // 윈도우에서 유로트럭 2가 쓰는 폴더. 문서 폴더를 OneDrive 등으로 옮겼어도 윈도우가 실제 위치를 알려 준다.
    static readonly string DefaultGameFolder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "Euro Truck Simulator 2");

    readonly List<Channel> channels;
    List<Region> regions = [];
    readonly Relay relay;
    readonly List<string> log = [];
    LogWindow? logWindow;
    string? customGameFolder;
    bool running, installed;
    static readonly string AppVersion = FileVersionInfo.GetVersionInfo(Environment.ProcessPath!).ProductVersion!;
    Update? update;  // 설치할 수 있는 새 버전
    string? listening;  // 앱에서 듣고 있는 채널의 id
    CancellationTokenSource listenStop = new();

    string GameFolder => customGameFolder ?? DefaultGameFolder;

    public MainWindow()
    {
        InitializeComponent();
        Height = Math.Min(Height, SystemParameters.WorkArea.Height);
        channels = LoadChannels();
        OnlyOn.IsChecked = File.Exists(OnlyOnFile);
        ShowChannels();
        foreach (var region in regions) region.Open = region.On > 0;
        try { customGameFolder = File.ReadAllText(FolderFile); } catch (IOException) { }  // 지정한 적 없음
        relay = new Relay(Ffmpeg, id => Dispatcher.Invoke(() => channels.FirstOrDefault(c => c.Id == id)?.Copy()),
            text => Dispatcher.BeginInvoke(() => { if (running) RadioNote.Text = text; Write(text); }), Detail);
        RadioNote.Text = RadioHint;
        Refresh();
        VersionTitle.Text = $"버전 {AppVersion}";
        _ = CheckUpdate();
        Closed += (_, _) => { StopListening(); relay.Stop(); };
    }

    async Task CheckUpdate()
    {
        UpdateButton.IsEnabled = false;
        UpdateNote.Text = "새 버전을 확인하는 중…";
        try
        {
            update = await Core.FindUpdate(AppVersion);
            UpdateNote.Text = update is null ? "최신 버전입니다." : "업데이트를 누르면 설치 파일을 받아 열고 EKRadio를 끕니다.";
        }
        catch (Exception e) { UpdateNote.Text = $"새 버전을 확인하지 못했습니다. {e.Message}"; }  // 인터넷이나 GitHub 응답은 무엇이든 될 수 있다
        VersionTitle.Text = $"버전 {AppVersion}" + (update is null ? "" : $" → 새 버전 {update.Version}");
        UpdateButton.Content = update is null ? "업데이트 확인" : "업데이트";
        UpdateButton.IsEnabled = true;
        Write($"{VersionTitle.Text}: {UpdateNote.Text}");
    }

    async void CheckOrInstall(object sender, RoutedEventArgs e)
    {
        if (update is null) { await CheckUpdate(); return; }
        UpdateButton.IsEnabled = false;
        UpdateNote.Text = $"새 버전 {update.Version} 받는 중…";
        try
        {
            var file = await Core.Download(update);
            Application.Current.Exit += (_, _) => Process.Start(new ProcessStartInfo(file) { UseShellExecute = true });
            Application.Current.Shutdown();
        }
        catch (Exception error)
        {
            UpdateNote.Text = $"업데이트하지 못했습니다. {error.Message}";
            UpdateButton.IsEnabled = true;
            Write(UpdateNote.Text);
        }
    }

    static List<Channel> LoadChannels()
    {
        var defaults = Channel.Load(DefaultChannelFile);
        try { return Channel.AddRegions(Channel.Load(ChannelFile), defaults); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Text.Json.JsonException) { return defaults; }
    }

    /// <summary>채널을 지역별로 묶어 보인다. 목록에 나온 순서대로, 직접 추가한 채널은 맨 뒤. 펼쳐 둔 지역은 그대로 둔다.</summary>
    void ShowChannels()
    {
        var open = regions.Where(r => r.Open).Select(r => r.Name).ToHashSet();
        regions = channels.GroupBy(c => c.Region ?? Region.Own).OrderBy(g => g.Key == Region.Own)
            .Select(g => new Region(g.Key, [.. g]) { Open = open.Contains(g.Key) }).ToList();
        ChannelList.ItemsSource = regions;
    }

    void ToggleOnlyOn(object sender, RoutedEventArgs e)
    {
        foreach (var region in regions.Where(r => r.On > 0)) { region.Open = true; region.Refresh(); }
        try
        {
            Directory.CreateDirectory(Support);
            if (OnlyOn.IsChecked == true) File.WriteAllText(OnlyOnFile, ""); else File.Delete(OnlyOnFile);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { Write($"보기 설정을 저장하지 못했습니다: {error.Message}"); }
    }

    void Detail(string text) => Dispatcher.BeginInvoke(() => Write(text));

    void Write(string text)
    {
        log.Add($"{DateTime.Now:T}  {text}");
        if (log.Count > 1000) log.RemoveAt(0);
        logWindow?.Show(log);
    }

    void Refresh()
    {
        installed = Core.IsInstalled(GameFolder);
        var found = File.Exists(Core.ListFile(GameFolder));
        RadioIcon.Text = running ? "\uEC05" : "\uE769";
        RadioTitle.Text = running ? "라디오 켜짐" : "라디오 꺼짐";
        RadioButton.Content = running ? "중지" : "시작";
        GameIcon.Text = installed ? "\uE930" : "\uEA3A";
        GameTitle.Text = installed ? "게임에 설치됨" : "게임에 설치 안 됨";
        GameButton.Content = installed ? "삭제" : "설치";
        FolderTitle.Text = $"유로트럭 폴더 ({(!found ? "라디오 목록 없음" : customGameFolder is null ? "자동 감지됨" : "직접 지정")})";
        FolderPath.Text = GameFolder;
        AutoButton.Visibility = customGameFolder is null ? Visibility.Collapsed : Visibility.Visible;
        ChannelCount.Text = $"채널 {channels.Count(c => c.On)}개 켜짐";
        foreach (var region in regions) region.Refresh();
    }

    void ToggleRadio(object sender, RoutedEventArgs e)
    {
        if (running)
        {
            relay.Stop();
            running = false;
            RadioNote.Text = RadioHint;
            Write("라디오를 껐습니다.");
        }
        else
        {
            try
            {
                relay.Start();
                running = true;
                RadioNote.Text = "준비됐습니다. 게임 라디오에서 채널을 고르세요.";
            }
            catch (RadioError error) { RadioNote.Text = error.Message; }
            Write(RadioNote.Text);
        }
        Refresh();
    }

    void ToggleGame(object sender, RoutedEventArgs e)
    {
        if (installed) UpdateGame(false, "게임에서 한국 라디오를 뺐습니다.");
        else UpdateGame(true, "게임 라디오 목록에 넣었습니다.");
    }

    void UpdateGame(bool install, string done)
    {
        try
        {
            Core.UpdateGame(GameFolder, install ? channels.Where(c => c.On) : []);
            GameNote.Text = done + (Process.GetProcessesByName("eurotrucks2").Length > 0 ? " 게임을 다시 시작해야 보입니다." : "");
        }
        catch (Exception e) when (e is RadioError or IOException or UnauthorizedAccessException) { GameNote.Text = e.Message; }
        Write(GameNote.Text);
        Refresh();
    }

    void ChooseFolder(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog { Title = "Euro Truck Simulator 2 폴더 선택", InitialDirectory = Directory.Exists(GameFolder) ? GameFolder : "" };
        if (dialog.ShowDialog(this) == true) SetGameFolder(dialog.FolderName);
    }

    void DetectFolder(object sender, RoutedEventArgs e) => SetGameFolder(null);

    void SetGameFolder(string? folder)
    {
        customGameFolder = folder;
        try
        {
            Directory.CreateDirectory(Support);
            if (folder is null) File.Delete(FolderFile); else File.WriteAllText(FolderFile, folder);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Write($"폴더 설정을 저장하지 못했습니다: {e.Message}"); }
        Refresh();
        Write($"유로트럭 폴더: {GameFolder}" + (File.Exists(Core.ListFile(GameFolder)) ? "" : " (라디오 목록 없음)"));
    }

    /// <summary>채널이 바뀔 때마다 저장하고, 설치되어 있으면 게임에도 반영한다.</summary>
    void ChannelsChanged()
    {
        if (listening is not null && channels.All(c => c.Id != listening)) StopListening();
        MarkListening();
        try { Channel.Save(ChannelFile, channels); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            GameNote.Text = $"채널을 저장하지 못했습니다: {e.Message}";
            Refresh();
            return;
        }
        if (installed) UpdateGame(true, "변경한 채널을 게임에 반영했습니다."); else Refresh();
    }

    static Channel Clicked(object sender) => (Channel)((FrameworkElement)sender).DataContext;

    void ToggleChannel(object sender, RoutedEventArgs e) => ChannelsChanged();

    void AddChannel(object sender, RoutedEventArgs e) => Edit(new Channel());

    void EditChannel(object sender, RoutedEventArgs e) => Edit(Clicked(sender));

    void Edit(Channel channel)
    {
        var editor = new Editor(channel.Copy()) { Owner = this };
        if (editor.ShowDialog() != true) return;
        var i = channels.IndexOf(channel);
        if (i < 0) channels.Add(editor.Channel); else channels[i] = editor.Channel;
        ShowChannels();
        if (i < 0) regions[^1].Open = true;
        ChannelsChanged();
    }

    bool Confirm(string question) =>
        MessageBox.Show(this, question, "EKRadio", MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel) == MessageBoxResult.OK;

    void DeleteChannel(object sender, RoutedEventArgs e)
    {
        var channel = Clicked(sender);
        if (!Confirm($"{channel.Name} 채널을 삭제할까요?")) return;
        channels.Remove(channel);
        ShowChannels();
        ChannelsChanged();
    }

    void ResetChannels(object sender, RoutedEventArgs e)
    {
        if (!Confirm("기본 채널로 되돌릴까요?\n직접 추가하거나 고친 채널이 사라집니다.")) return;
        channels.Clear();
        channels.AddRange(Channel.Load(DefaultChannelFile));
        ShowChannels();
        ChannelsChanged();
    }

    void MarkListening() { foreach (var c in channels) c.Listening = c.Id == listening; }

    void StopListening()
    {
        listenStop.Cancel();
        listening = null;
        MarkListening();
    }

    async void ToggleListening(object sender, RoutedEventArgs e)
    {
        var channel = Clicked(sender);
        var wasListening = channel.Listening;
        StopListening();
        if (wasListening) return;
        listenStop = new();
        var stop = listenStop.Token;
        listening = channel.Id;
        MarkListening();
        try
        {
            var url = await Core.Resolve(channel.Source);
            var played = false;
            await Task.Run(() => Speaker.Play(Ffmpeg, url, () => { played = true; Detail($"{channel.Title} 앱에서 듣는 중"); }, Detail, stop), stop);
            if (!stop.IsCancellationRequested) throw new RadioError(played ? "방송이 끊겼습니다." : "방송이 나오지 않습니다.");
        }
        catch (Exception error)  // 방송사 응답은 무엇이든 올 수 있다
        {
            if (stop.IsCancellationRequested) return;  // 이미 그만 듣기를 눌렀거나 다른 채널로 바꿈
            StopListening();
            var reason = $"{channel.Title}: 재생하지 못했습니다. {error.Message}";
            Write(reason);
            MessageBox.Show(this, reason, "방송을 들을 수 없습니다", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    void OpenGitHub(object sender, RoutedEventArgs e) => Process.Start(new ProcessStartInfo("https://github.com/YUCHANOH/EKRadio") { UseShellExecute = true });

    void OpenLog(object sender, RoutedEventArgs e)
    {
        if (logWindow is null)
        {
            logWindow = new LogWindow(() => { log.Clear(); logWindow?.Show(log); });
            logWindow.Closed += (_, _) => logWindow = null;
            logWindow.Show();
        }
        logWindow.Show(log);
        logWindow.Activate();
    }
}
