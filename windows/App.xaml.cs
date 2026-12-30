using System.Windows;

namespace EKRadio;

public partial class App : Application
{
    Mutex? running;  // 설치 프로그램(AppMutex)도 이 이름으로 앱이 켜져 있는지 확인한다

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        running = new Mutex(false, "EKRadio", out var first);
        if (first) { new MainWindow().Show(); return; }
        MessageBox.Show("EKRadio가 이미 켜져 있습니다.", "EKRadio");
        Shutdown();
    }
}
