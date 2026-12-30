using System.Runtime.InteropServices;
using System.Windows;

namespace EKRadio;

public partial class LogWindow : Window
{
    readonly Action clear;

    public LogWindow(Action clear)
    {
        InitializeComponent();
        this.clear = clear;
    }

    public void Show(List<string> log)
    {
        Lines.Text = log.Count == 0 ? "아직 기록이 없습니다." : string.Join(Environment.NewLine, log);
        Lines.ScrollToEnd();
    }

    void Copy(object sender, RoutedEventArgs e)
    {
        try { Clipboard.SetText(Lines.Text); }
        catch (COMException) { MessageBox.Show(this, "다른 프로그램이 클립보드를 쓰고 있습니다. 다시 눌러 주세요.", "EKRadio"); }
    }

    void Clear(object sender, RoutedEventArgs e) => clear();
}
