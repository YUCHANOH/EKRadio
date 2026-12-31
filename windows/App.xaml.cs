using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;

namespace EKRadio;

public partial class App : Application
{
    Mutex? running;  // 설치 프로그램(AppMutex)도 이 이름으로 앱이 켜져 있는지 확인한다

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        RenderOptions.ProcessRenderMode = RenderMode.SoftwareOnly;  // 가상머신 그래픽에서 아이콘이 깨졌다. 게임이 쓸 그래픽카드도 아낀다.
        running = new Mutex(false, "EKRadio", out var first);
        if (first) { new MainWindow().Show(); return; }
        MessageBox.Show("EKRadio가 이미 켜져 있습니다.", "EKRadio");
        Shutdown();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        running?.Dispose();  // 업데이트할 때 설치 프로그램이 앱이 아직 켜져 있다고 막지 않게 먼저 놓는다
        base.OnExit(e);
    }
}
