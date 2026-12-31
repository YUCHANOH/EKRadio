# 설치 → 실제 창 조작 → 제거까지 확인하고 화면을 찍습니다. 시험용 유로트럭 폴더를 만들었다 지우므로 게임이나 EKRadio를 쓰는 컴퓨터에서는 실행되지 않습니다.
param([Parameter(Mandatory)] $Setup, [Parameter(Mandatory)] $Out)
$ErrorActionPreference = 'Stop'
$game = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Euro Truck Simulator 2'
$settings = "$env:APPDATA\EKRadio"
$exe = "$env:LOCALAPPDATA\Programs\EKRadio\EKRadio.exe"
foreach ($used in $game, $settings, $exe) { if (Test-Path $used) { throw "이미 쓰고 있는 컴퓨터라 시험하지 않습니다: $used" } }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(1)] interface IEnumerator { int EnumAudioEndpoints(); [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IDevice device); }
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(1)] interface IDevice { [PreserveSig] int Activate(ref Guid id, int context, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
[ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(1)] interface IMeter { [PreserveSig] int GetPeakValue(out float peak); }
public static class Win { [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, int message, IntPtr w, IntPtr l); }
public static class Sound {  // 기본 스피커로 나가는 소리의 크기
  static object Open(Type t) { IDevice d; object o = null; var id = t.GUID;
    var e = (IEnumerator)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")));
    return e.GetDefaultAudioEndpoint(0, 1, out d) == 0 && d.Activate(ref id, 23, IntPtr.Zero, out o) == 0 ? o : null; }
  public static bool Exists { get { return Open(typeof(IMeter)) != null; } }
  public static float Peak { get { float p; ((IMeter)Open(typeof(IMeter))).GetPeakValue(out p); return p; } }
}
'@
$null = New-Item $Out -ItemType Directory -Force
$temp = (New-Item "$env:TEMP\ekradio-test" -ItemType Directory -Force).FullName
if ($env:GITHUB_ACTIONS) { try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { Write-Host "화면 크기 그대로: $_" } }
$yes = if ((Get-UICulture).Name -like 'ko*') { '확인' } else { 'OK' }
$theme = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$oldTheme = (Get-ItemProperty $theme).AppsUseLightTheme
Set-ItemProperty $theme AppsUseLightTheme 1
$sound = [Sound]::Exists

function Shot($name) {
    Start-Sleep -Milliseconds 700
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $image = [System.Drawing.Bitmap]::new($b.Width, $b.Height)
    [System.Drawing.Graphics]::FromImage($image).CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $image.Save("$Out/$name.png")
}
function Check($ok, $what) { if (-not $ok) { Shot 'failure'; throw "실패: $what" }; Write-Host "OK  $what" }
$A = [System.Windows.Automation.AutomationElement]
function Find($name, $seconds = 10) {
    $mine = [System.Windows.Automation.PropertyCondition]::new($A::ProcessIdProperty, $app.Id)
    $named = [System.Windows.Automation.PropertyCondition]::new($A::NameProperty, $name)
    $end = (Get-Date).AddSeconds($seconds)
    do {
        foreach ($w in $A::RootElement.FindAll('Children', $mine)) {
            if ($w.Current.Name -eq $name) { return $w }
            if ($e = $w.FindFirst('Descendants', $named)) { return $e }
        }
        Start-Sleep -Milliseconds 200
    } while ((Get-Date) -lt $end)
}
function Need($name) { $e = Find $name; Check $e "화면에 '$name' 있음"; $e }
function Press($name) {
    $e = Need $name; $invoke = $null
    if ($e.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$invoke)) { $invoke.Invoke() }
    else { $null = [Win]::PostMessage($e.Current.NativeWindowHandle, 0xF5, 0, 0) }  # 윈도우 기본 알림 창의 버튼: BM_CLICK
}
function Fill($name, $text) { (Need $name).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text) }
function Toggle($name) { (Need $name).GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle() }
function Seen($name) { ($e = Find $name 1) -and $e.Current.BoundingRectangle.Width -gt 0 }
function Uninstall { Start-Process "$(Split-Path $exe)\unins000.exe" '/VERYSILENT /SUPPRESSMSGBOXES' -Wait; Start-Sleep 3 }
function Converters { @(Get-Process ffmpeg -ErrorAction Ignore).Count }
function Text($file) { [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes($file)) }

try {
    $list = "$game\live_streams.sii"
    $null = New-Item $game -ItemType Directory
    $original = "SiiNunit`r`n{`r`nlive_stream_def : _nameless.1 {`r`n stream_data: 1`r`n stream_data[0]: `"http://a/;|A|Pop|AT|128|0`"`r`n}`r`n`r`n}`r`n"
    [IO.File]::WriteAllText($list, $original)

    # 설치 화면과 설치
    (New-Object -ComObject Shell.Application).MinimizeAll()
    Start-Process $Setup; Start-Sleep 4; Shot '1-installer'
    Get-Process | Where-Object { $_.Path -like '*EKRadio-*-Setup*' } | Stop-Process -Force
    Start-Process $Setup '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait
    Check (Test-Path $exe) '관리자 권한 없이 설치'
    Check (Test-Path "$([Environment]::GetFolderPath('Programs'))\EKRadio.lnk") '시작 메뉴 바로가기'

    $env:DOTNET_ROOT = 'C:\none'  # 설치된 .NET 없이도 실행되는지
    $app = Start-Process $exe -PassThru
    $null = Need '라디오 꺼짐'; $null = Need '유로트럭 폴더 (자동 감지됨)'; $null = Need '채널 16개 켜짐'
    $null = Need "버전 $((Get-Item $exe).VersionInfo.ProductVersion)"; $null = Need '업데이트 확인'
    Shot '2-main'
    Press '시작'; $null = Need '라디오 켜짐'
    Press '설치'; $null = Need '게임에 설치됨'
    Check ((Text $list).Contains(' stream_data: 17')) '게임 목록에 16개 추가'
    Toggle 'KBS 3라디오'; $null = Need '채널 15개 켜짐'
    Check (-not (Text $list).Contains('/kbs-3radio|')) '끈 채널은 게임 목록에서 빠짐'

    # 다른 지역 채널을 섞어 켜고, 선택한 채널만 본다
    (Need '부산광역시').GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
    Toggle '부산MBC FM4U'; $null = Need '채널 16개 켜짐'
    Check ((Text $list).Contains('/mbc-busan-fm4u|') -and (Text $list).Contains('/kbs-1radio|')) '여러 지역을 섞어 게임 목록에 넣음'
    Check ((Seen '부산MBC 표준FM') -and (Seen '대구광역시')) '전체 보기'; Shot '2-region'
    Toggle '선택한 채널만 보기'; Start-Sleep 1
    Check ((Seen '부산MBC FM4U') -and -not (Seen '부산MBC 표준FM') -and -not (Seen '대구광역시')) '선택한 채널만 보기'; Shot '2-only-on'
    Toggle '선택한 채널만 보기'; Toggle '부산MBC FM4U'; $null = Need '채널 15개 켜짐'

    # 처음부터 켜진 채널과 지역마다 한 채널씩 게임처럼 받아 본다. 해외 서버라 막는 방송사가 있을 수 있어 결과만 적는다.
    $all = Get-Content "$(Split-Path $exe)\channels.json" -Raw | ConvertFrom-Json
    $ids = @($all | Where-Object on) + @($all | Where-Object { -not $_.on } | Group-Object region | ForEach-Object { $_.Group[0] }) | ForEach-Object id
    $ids | ForEach-Object -Parallel { curl.exe -s -m 15 -o "$using:temp\$_.mp3" "http://127.0.0.1:18951/$_" } -ThrottleLimit 4
    $heard = $ids | Where-Object { (Test-Path "$temp\$_.mp3") -and (Get-Item "$temp\$_.mp3").Length -gt 50000 }
    Write-Host "들린 채널 $(@($heard).Count)/$(@($ids).Count): $heard"; Write-Host "안 들린 채널: $($ids | Where-Object { $_ -notin $heard })"
    Check (@($heard).Count -gt 0) '중계로 방송이 나옴'
    for ($i = 0; $i -lt 40 -and (Converters); $i++) { Start-Sleep -Milliseconds 500 }
    Check (-not (Converters)) '듣기를 끝내면 변환 프로그램도 꺼짐'
    Press '로그'; $null = Need 'EKRadio 로그'; Shot '3-log'

    # 채널 추가: 주소가 틀리면 저장할 수 없고, 맞으면 게임에도 들어간다
    Press '채널 추가'; Fill '이름' '시험 라디오'; Fill '주파수' '100.3'; Fill '방송 주소' 'abc'
    Check (-not (Need '추가').Current.IsEnabled) '잘못된 주소는 추가 못 함'
    Fill '방송 주소' 'https://example.com/none.m3u8'; Shot '4-editor'
    Press '추가'; $null = Need '채널 16개 켜짐'
    Check ((Text $list).Contains("|\xec\x8b\x9c\xed\x97\x98 \xeb\x9d\xbc\xeb\x94\x94\xec\x98\xa4 100.3|")) '추가한 채널이 게임 목록에 들어감'
    Press '시험 라디오 듣기'; $null = Need '방송을 들을 수 없습니다'; Shot '5-listen-error'; Press $yes
    Press 'CBS 표준FM 듣기'
    if ($sound) {
        for ($i = 0; $i -lt 75 -and ($peak = [Sound]::Peak) -lt 0.01; $i++) { Start-Sleep -Milliseconds 200 }
        Check ($peak -ge 0.01) "앱에서 듣기: 스피커로 소리가 나감 (크기 $peak)"
        Shot '6-listen'; Press 'CBS 표준FM 그만 듣기'; Start-Sleep 1
        Check (([Sound]::Peak -lt 0.001) -and -not (Converters)) '그만 듣기'
    } else { $null = Need '방송을 들을 수 없습니다'; Shot '6-listen'; Press $yes; Write-Host '소리 장치가 없어 듣기 소리는 확인하지 못함' }
    Press '시험 라디오 삭제'; Shot '7-delete'; Press $yes; $null = Need '채널 15개 켜짐'

    # 두 번 실행, 다크 모드, 게임에서 삭제
    $first = $app; $app = Start-Process $exe -PassThru; $null = Need 'EKRadio가 이미 켜져 있습니다.'; Press $yes; $app.WaitForExit(5000) | Out-Null
    Check $app.HasExited '두 번 켜지지 않음'; $app = $first
    Set-ItemProperty $theme AppsUseLightTheme 0
    Press '삭제'; $null = Need '게임에 설치 안 됨'
    Check ((Text $list) -ceq $original) '삭제하면 게임 목록이 원래대로'

    # 재생 중에 창을 닫으면 모두 꺼진다
    $curl = Start-Process curl.exe "-s -m 20 -o $temp\x.mp3 http://127.0.0.1:18951/$(@($heard)[0])" -PassThru
    Start-Sleep 5; Check (Converters) '재생 중'
    $null = $app.CloseMainWindow(); $app.WaitForExit(5000) | Out-Null
    Check $app.HasExited '창을 닫으면 앱이 꺼짐'
    for ($i = 0; $i -lt 40 -and (Converters); $i++) { Start-Sleep -Milliseconds 500 }
    Check (-not (Converters)) '앱을 끄면 변환 프로그램도 꺼짐'

    $app = Start-Process $exe -PassThru; $null = Need '채널 15개 켜짐'; Shot '8-dark'
    $null = $app.CloseMainWindow(); $app.WaitForExit(5000) | Out-Null
    Uninstall
    Check (-not (Test-Path $exe)) '제거'
    Write-Host '화면 테스트 OK'
} finally {
    Get-Process EKRadio -ErrorAction Ignore | Stop-Process -Force
    if (Test-Path $exe) { Uninstall }
    Set-ItemProperty $theme AppsUseLightTheme $oldTheme
    Remove-Item $game, $settings, $temp -Recurse -ErrorAction Ignore
}
