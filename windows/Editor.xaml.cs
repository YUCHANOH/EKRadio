using System.Windows;

namespace EKRadio;

public partial class Editor : Window
{
    readonly bool official;  // 주소를 방송사에서 자동으로 받는 채널
    public Channel Channel { get; }

    public Editor(Channel channel)
    {
        Channel = channel;
        official = new[] { "kbs:", "mbc:", "sbs:", "bsmbc:" }.Any(channel.Source.StartsWith);
        InitializeComponent();
        DataContext = channel;
        var isNew = channel.Name == "";
        Title = isNew ? "채널 추가" : "채널 수정";
        SaveButton.Content = isNew ? "추가" : "저장";
        if (official) { SourceBox.Visibility = Visibility.Collapsed; OfficialNote.Visibility = Visibility.Visible; }
        Validate(this, null);
        NameBox.Focus();
    }

    void Validate(object sender, RoutedEventArgs? e)
    {
        if (SaveButton is not null) SaveButton.IsEnabled = Channel.Name.Trim() != "" && (official || Core.IsWebAddress(Channel.Source));
    }

    void Save(object sender, RoutedEventArgs e)
    {
        Channel.Name = Channel.Name.Trim();
        Channel.Freq = Channel.Freq.Trim();
        Channel.Source = Channel.Source.Trim();
        DialogResult = true;
    }
}
