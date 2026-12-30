# 설치 → 실제 창 조작 → 제거까지 확인하고 화면을 찍습니다. 시험용 유로트럭 폴더를 만들므로 GitHub Actions에서만 실행합니다.
param([Parameter(Mandatory)] $Setup, [Parameter(Mandatory)] $Out)
$ErrorActionPreference = 'Stop'
if (-not $env:GITHUB_ACTIONS) { throw 'GitHub Actions에서만 실행하세요.' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
$null = New-Item $Out -ItemType Directory -Force
try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { Write-Host "화면 크기 그대로: $_" }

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
function Press($name) { (Need $name).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Fill($name, $text) { (Need $name).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text) }
function Converters { @(Get-Process ffmpeg -ErrorAction Ignore).Count }
function Text($file) { [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes($file)) }

$game = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Euro Truck Simulator 2'
$list = "$game\live_streams.sii"
$null = New-Item $game -ItemType Directory
$original = "SiiNunit`r`n{`r`nlive_stream_def : _nameless.1 {`r`n stream_data: 1`r`n stream_data[0]: `"http://a/;|A|Pop|AT|128|0`"`r`n}`r`n`r`n}`r`n"
[IO.File]::WriteAllText($list, $original)

# 설치 화면과 설치
$wizard = Start-Process $Setup -PassThru; Start-Sleep 4; Shot '1-installer'
Get-Process | Where-Object { $_.Path -like '*EKRadio-*-Setup*' } | Stop-Process -Force
Start-Process $Setup '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait
$exe = "$env:LOCALAPPDATA\Programs\EKRadio\EKRadio.exe"
Check (Test-Path $exe) '관리자 권한 없이 설치'
Check (Test-Path "$([Environment]::GetFolderPath('Programs'))\EKRadio.lnk") '시작 메뉴 바로가기'

$env:DOTNET_ROOT = 'C:\none'  # 설치된 .NET 없이도 실행되는지
$app = Start-Process $exe -PassThru
$null = Need '라디오 꺼짐'; $null = Need '유로트럭 폴더 (자동 감지됨)'; $null = Need '채널 16개 켜짐'
Shot '2-main'
Press '시작'; $null = Need '라디오 켜짐'
Press '설치'; $null = Need '게임에 설치됨'
Check ((Text $list).Contains(' stream_data: 17')) '게임 목록에 16개 추가'
(Need 'KBS 3라디오').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); $null = Need '채널 15개 켜짐'
Check (-not (Text $list).Contains('/kbs-3radio|')) '끈 채널은 게임 목록에서 빠짐'

# 모든 채널을 게임처럼 받아 본다. 해외 서버라 막는 방송사가 있을 수 있어 결과만 적는다.
$ids = (Get-Content "$(Split-Path $exe)\channels.json" -Raw | ConvertFrom-Json).id
$ids | ForEach-Object -Parallel { curl.exe -s -m 15 -o "$env:TEMP\$_.mp3" "http://127.0.0.1:18951/$_" } -ThrottleLimit 16
$ok = $ids | Where-Object { (Test-Path "$env:TEMP\$_.mp3") -and (Get-Item "$env:TEMP\$_.mp3").Length -gt 100000 }
Write-Host "들린 채널 $(@($ok).Count)/16: $ok"; Write-Host "안 들린 채널: $($ids | Where-Object { $_ -notin $ok })"
Check (@($ok).Count -gt 0) '중계로 방송이 나옴'
for ($i = 0; $i -lt 40 -and (Converters); $i++) { Start-Sleep -Milliseconds 500 }
Check (-not (Converters)) '듣기를 끝내면 변환 프로그램도 꺼짐'
Press '로그'; $null = Need 'EKRadio 로그'; Shot '3-log'

# 채널 추가: 주소가 틀리면 저장할 수 없고, 맞으면 게임에도 들어간다
Press '채널 추가'; Fill '이름' '시험 라디오'; Fill '주파수' '100.3'; Fill '방송 주소' 'abc'
Check (-not (Need '추가').Current.IsEnabled) '잘못된 주소는 추가 못 함'
Fill '방송 주소' 'https://example.com/none.m3u8'; Shot '4-editor'
Press '추가'; $null = Need '채널 16개 켜짐'
Check ((Text $list).Contains("|\xec\x8b\x9c\xed\x97\x98 \xeb\x9d\xbc\xeb\x94\x94\xec\x98\xa4 100.3|")) '추가한 채널이 게임 목록에 들어감'
Press '시험 라디오 듣기'; $null = Need '방송을 들을 수 없습니다'; Shot '5-listen-error'; Press 'OK'
Press 'CBS 표준FM 듣기'; Start-Sleep 5; Shot '6-listen'
if (Find '방송을 들을 수 없습니다' 1) { Press 'OK' } else { Press 'CBS 표준FM 그만 듣기' }
Press '시험 라디오 삭제'; Shot '7-delete'; Press 'OK'; $null = Need '채널 15개 켜짐'

# 두 번 실행, 다크 모드, 게임에서 삭제
$first = $app; $app = Start-Process $exe -PassThru; $null = Need 'EKRadio가 이미 켜져 있습니다.'; Press 'OK'; $app.WaitForExit(5000) | Out-Null
Check $app.HasExited '두 번 켜지지 않음'; $app = $first
Set-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize AppsUseLightTheme 0
Press '삭제'; $null = Need '게임에 설치 안 됨'
Check ((Text $list) -ceq $original) '삭제하면 게임 목록이 원래대로'

# 재생 중에 창을 닫으면 모두 꺼진다
$curl = Start-Process curl.exe "-s -m 20 -o $env:TEMP\x.mp3 http://127.0.0.1:18951/$(@($ok)[0])" -PassThru
Start-Sleep 5; Check (Converters) '재생 중'
$null = $app.CloseMainWindow(); $app.WaitForExit(5000) | Out-Null
Check $app.HasExited '창을 닫으면 앱이 꺼짐'
for ($i = 0; $i -lt 40 -and (Converters); $i++) { Start-Sleep -Milliseconds 500 }
Check (-not (Converters)) '앱을 끄면 변환 프로그램도 꺼짐'

$app = Start-Process $exe -PassThru; $null = Need '채널 15개 켜짐'; Shot '8-dark'
$null = $app.CloseMainWindow(); $app.WaitForExit(5000) | Out-Null
Start-Process "$(Split-Path $exe)\unins000.exe" '/VERYSILENT /SUPPRESSMSGBOXES' -Wait; Start-Sleep 3
Check (-not (Test-Path $exe)) '제거'
Write-Host '화면 테스트 OK'
