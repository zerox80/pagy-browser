# Packs the compiler files and the Windows SDK from Microsoft into one zip, so
# that Linux can build the browser for Windows. Run it once on a Windows computer
# or in a VM, in a PowerShell as administrator:
#
#   powershell -ExecutionPolicy Bypass -File windows-tools.ps1 -AcceptLicense
#
# It installs Visual Studio Community, the Windows SDK and a Python, all from
# Microsoft. -AcceptLicense means that you accept their license terms:
# https://visualstudio.microsoft.com/license-terms/
# Afterwards copy the zip to build/windows on the Linux computer.
param([switch]$AcceptLicense, [string]$Output = 'C:\mavi-windows-tools')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $AcceptLicense) { throw 'Please read the license terms first and then add -AcceptLicense.' }

# Have to match build/vs_toolchain.py in Chromium.
$vsYear = '2026'; $vsNumber = '18'; $sdk = '10.0.28000.0'
$sdkSetup = 'https://download.microsoft.com/download/1212c40d-4d67-46b9-a835-3dd8e9bbfcc4/KIT_BUNDLE_WINDOWSSDK_MEDIACREATION/winsdksetup.exe'
$kits = "${env:ProgramFiles(x86)}\Windows Kits\10"
$python = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Shared\Python39_64\python.exe"
New-Item -ItemType Directory -Force $Output | Out-Null
Set-Location $Output

function Get-FromMicrosoft($url, $file) {
  Invoke-WebRequest -UseBasicParsing $url -OutFile $file
  $signature = Get-AuthenticodeSignature $file
  if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
    throw "$file is not signed by Microsoft."
  }
}

function Install($file, $arguments) {
  $process = Start-Process "$Output\$file" -ArgumentList $arguments -Wait -PassThru
  # 3010 only means that Windows wants to restart at some point.
  if ($process.ExitCode -notin 0, 3010) { throw "$file failed with $($process.ExitCode)." }
}

if (-not (Test-Path "$kits\Lib\$sdk") -or -not (Test-Path $python)) {
  'Installing Visual Studio and the Windows SDK, this takes a while ...'
  Get-FromMicrosoft "https://aka.ms/vs/$vsNumber/stable/vs_community.exe" 'vs_community.exe'
  $parts = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', 'Microsoft.VisualStudio.Component.VC.ATLMFC',
    "Microsoft.VisualStudio.Component.Windows11SDK.$($sdk.Split('.')[2])", 'Component.CPython39.x64'
  Install 'vs_community.exe' ('--quiet --wait --norestart --nocache ' + (($parts | ForEach-Object { "--add $_" }) -join ' '))
}

if (-not (Test-Path "$kits\Debuggers\x64\dbghelp.dll")) {
  'Installing the debugging tools of the SDK ...'
  Get-FromMicrosoft $sdkSetup 'winsdksetup.exe'
  Install 'winsdksetup.exe' '/features OptionId.WindowsDesktopDebuggers /quiet /norestart /ceip off'
}

'Packing ...'
foreach ($file in 'package_from_installed.py', 'get_toolchain_if_necessary.py') {
  $url = "https://chromium.googlesource.com/chromium/tools/depot_tools/+/HEAD/win_toolchain/$($file)?format=TEXT"
  $text = (Invoke-WebRequest -UseBasicParsing $url).Content
  $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($text))
  # Visual Studio answers with umlauts on a German Windows, that stops the script.
  $text = $text.Replace('universal_newlines=True', 'universal_newlines=True, errors="replace"')
  [IO.File]::WriteAllText("$Output\$file", $text)
}
& $python package_from_installed.py $vsYear -w $sdk --noarm | Select-Object -Last 1
if ($LASTEXITCODE -ne 0) { throw 'Packing failed.' }
Get-ChildItem $Output -Filter *.zip | ForEach-Object { "Done, copy this file to build/windows: $($_.FullName)" }
