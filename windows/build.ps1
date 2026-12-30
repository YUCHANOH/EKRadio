# build/EKRadio-<버전>-Setup.exe를 만듭니다. PowerShell 7, .NET 10 SDK, MSYS2, Inno Setup 6이 필요합니다.
param($Msys = 'C:\msys64', $Iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe")
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/.."
if (-not (Test-Path build/ffmpeg.exe)) {
    $env:MSYSTEM = 'UCRT64'; $env:CHERE_INVOKING = '1'
    & "$Msys\usr\bin\bash.exe" -lc 'pacman -S --needed --noconfirm make diffutils mingw-w64-ucrt-x86_64-gcc && ./windows/build-ffmpeg.sh'
}
if (Test-Path build/win) { Remove-Item build/win -Recurse }
dotnet publish windows/EKRadio.csproj -c Release -o build/win
Copy-Item build/ffmpeg.exe build/win
Copy-Item build/licenses build/win -Recurse
$dotnet = Split-Path (Get-Command dotnet).Source
Copy-Item "$dotnet/LICENSE.txt" build/win/licenses/dotnet-LICENSE.txt
Copy-Item "$dotnet/ThirdPartyNotices.txt" build/win/licenses/dotnet-ThirdPartyNotices.txt
& $Iscc /Qp windows/installer.iss
Get-Item build/EKRadio-*-Setup.exe
