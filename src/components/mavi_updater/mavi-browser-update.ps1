# Copyright 2026 The mavi-browser Authors
# Use of this source code is governed by the MIT license in the LICENSE file.
#
# Checks GitHub for a newer release and installs it after the browser closed.
# It is started hidden by the browser at most once a day. MAVI_NO_UPDATE=1
# turns it off, MAVI_UPDATE_BASE overrides the download URL and
# MAVI_UPDATE_DEBUG=1 writes a log next to the state file.
# The installer puts this script and the key next to chrome.dll, in the folder
# of the version. The browser is in the folder above.
# When an update is downloaded or installed, Windows shows a notification.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$StateDir = Join-Path $env:LOCALAPPDATA 'mavi-browser-pc'
$LogPath = Join-Path $StateDir 'update.log'
$TagPath = Join-Path $StateDir 'release-tag'
$UpdateAvailablePath = Join-Path $StateDir 'update-available'
$AppDir = Split-Path -Parent $PSScriptRoot

function Write-DebugLog($Message) {
  if ($env:MAVI_UPDATE_DEBUG) {
    try {
      New-Item -ItemType Directory -Force $StateDir | Out-Null
      Add-Content -LiteralPath $LogPath -Value ((Get-Date -Format o) + ' ' + $Message)
    } catch {}
  }
}

function Get-File($Url, $Destination) {
  $Headers = @{ 'User-Agent' = 'mavi-browser-pc' }
  Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Destination -Headers $Headers -TimeoutSec 30
}

function Test-BrowserRunning {
  $Running = @(Get-Process -Name chrome -ErrorAction SilentlyContinue |
    Where-Object {
      $ProcPath = $null
      try { $ProcPath = $_.Path } catch {}
      $ProcPath -and $ProcPath.StartsWith($AppDir, [StringComparison]::OrdinalIgnoreCase)
    })
  return $Running.Count -gt 0
}

# The id under which Windows knows the browser, it is on its shortcuts.
function Get-AppId {
  $Shell = New-Object -ComObject Shell.Application
  $Wsh = New-Object -ComObject WScript.Shell
  $Menus = @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
    (Join-Path $env:ALLUSERSPROFILE 'Microsoft\Windows\Start Menu\Programs'))
  foreach ($Menu in $Menus) {
    if (-not (Test-Path -LiteralPath $Menu)) { continue }
    foreach ($Item in $Shell.Namespace($Menu).Items()) {
      if ($Item.Path -notlike '*.lnk') { continue }
      if (($Wsh.CreateShortcut($Item.Path)).TargetPath -eq (Join-Path $AppDir 'chrome.exe')) {
        $Id = $Item.ExtendedProperty('System.AppUserModel.ID')
        if ($Id) { return $Id }
      }
    }
  }
  return 'mavi-browser'
}

# Shows a notification with the name and the icon of the browser.
function Show-Notice($Title, $Text) {
  try {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $Xml = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent(
      [Windows.UI.Notifications.ToastTemplateType]::ToastText02)
    $Lines = $Xml.GetElementsByTagName('text')
    [void]$Lines.Item(0).AppendChild($Xml.CreateTextNode($Title))
    [void]$Lines.Item(1).AppendChild($Xml.CreateTextNode($Text))
    $Toast = New-Object Windows.UI.Notifications.ToastNotification $Xml
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier((Get-AppId)).Show($Toast)
  } catch {
    Write-DebugLog ('no notification: ' + $_.Exception.Message)
  }
}

function Main {
  if ($env:MAVI_NO_UPDATE) {
    return
  }
  New-Item -ItemType Directory -Force $StateDir | Out-Null

  $LockPath = Join-Path $StateDir 'update.lock'
  try {
    $Lock = [IO.File]::Open($LockPath, 'OpenOrCreate', 'ReadWrite', 'None')
  } catch {
    return
  }
  $Tmp = Join-Path $StateDir ('download-' + [Guid]::NewGuid().ToString('N'))
  try {
    New-Item -ItemType Directory -Force $Tmp | Out-Null

    $Base = if ($env:MAVI_UPDATE_BASE) {
      $env:MAVI_UPDATE_BASE.TrimEnd('/')
    } else {
      'https://github.com/zerox80/mavi-browser-pc/releases/latest/download'
    }
    $ManifestName = 'mavi-browser-pc-windows-x64.json'
    $ManifestPath = Join-Path $Tmp 'manifest'
    $SigPath = Join-Path $Tmp 'manifest.sig'

    Get-File ($Base + '/' + $ManifestName) $ManifestPath
    Get-File ($Base + '/' + $ManifestName + '.sig') $SigPath

    $KeyPath = Join-Path $PSScriptRoot 'mavi-update-key.xml'
    if (-not (Test-Path -LiteralPath $KeyPath)) {
      Write-DebugLog 'missing mavi-update-key.xml'
      return
    }
    $ManifestBytes = [IO.File]::ReadAllBytes($ManifestPath)
    $SigBytes = [IO.File]::ReadAllBytes($SigPath)
    $Rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    $Rsa.FromXmlString((Get-Content -Raw -LiteralPath $KeyPath))
    $Ok = $Rsa.VerifyData($ManifestBytes, $SigBytes,
      [System.Security.Cryptography.HashAlgorithmName]::SHA256,
      [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    if (-not $Ok) {
      Write-DebugLog 'bad signature'
      return
    }

    $Fields = @{}
    Get-Content -LiteralPath $ManifestPath | ForEach-Object {
      if ($_ -match '^([A-Z]+)=(.*)$') {
        $Fields[$Matches[1]] = $Matches[2].Trim()
      }
    }
    foreach ($Name in 'TAG', 'VERSION', 'BUILD', 'ASSET', 'SHA') {
      if (-not $Fields.ContainsKey($Name) -or -not $Fields[$Name]) {
        Write-DebugLog ('missing field ' + $Name)
        return
      }
    }
    if ($Fields['TAG'] -notmatch '^v[0-9]') { return }
    if ($Fields['ASSET'] -match '[\\/]' -or $Fields['ASSET'] -eq '') { return }
    if ($Fields['SHA'] -notmatch '^[0-9a-fA-F]{64}$') { return }
    if ($Fields['BUILD'] -notmatch '^[0-9]+$') { return }

    $ChromeExe = Join-Path $AppDir 'chrome.exe'
    if (-not (Test-Path -LiteralPath $ChromeExe)) { return }
    $LocalVersion = (Get-Item -LiteralPath $ChromeExe).VersionInfo.ProductVersion
    if (-not $LocalVersion) {
      $LocalVersion = (Get-Item -LiteralPath $ChromeExe).VersionInfo.FileVersion
    }
    if ($LocalVersion -match '([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)') {
      $LocalVersion = $Matches[1]
    } else {
      Write-DebugLog ('unknown local version: ' + $LocalVersion)
      return
    }

    $LocalV = [version]$LocalVersion
    $RemoteV = [version]$Fields['VERSION']
    if ($LocalV -gt $RemoteV) { return }

    $StateTag = $null
    if (Test-Path -LiteralPath $TagPath) {
      $StateTag = (Get-Content -Raw -LiteralPath $TagPath).Trim()
    }
    if ($LocalV -eq $RemoteV) {
      if (-not $StateTag) {
        Set-Content -LiteralPath $TagPath -Value $Fields['TAG'] -NoNewline
        return
      }
      if ($StateTag -eq $Fields['TAG']) { return }
      $StateBuild = 1
      $StateVersion = ''
      if ($StateTag -match '^v([0-9.]+)(?:-([0-9]+))?$') {
        $StateVersion = $Matches[1]
        if ($Matches[2]) { $StateBuild = [int]$Matches[2] }
      }
      if ($StateVersion -ne $Fields['VERSION']) { $StateBuild = 0 }
      if ([int]$Fields['BUILD'] -le $StateBuild) { return }
    }

    $AssetPath = Join-Path $Tmp $Fields['ASSET']
    Get-File ($Base + '/' + $Fields['ASSET']) $AssetPath
    $Hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $AssetPath).Hash.ToLowerInvariant()
    if ($Hash -ne $Fields['SHA'].ToLowerInvariant()) {
      Write-DebugLog 'checksum does not match'
      return
    }

    # The browser reads this marker itself, independently of Windows toasts.
    Set-Content -LiteralPath $UpdateAvailablePath -Value $Fields['TAG'] -NoNewline

    $Number = $Fields['TAG'].TrimStart('v')
    $German = (Get-UICulture).Name -like 'de*'

    # Wait until this installation is closed, an installer cannot replace it.
    if (Test-BrowserRunning) {
      if ($German) {
        Show-Notice "mavi-browser $Number ist geladen" 'Das Update wird installiert, sobald der Browser geschlossen ist.'
      } else {
        Show-Notice "mavi-browser $Number is downloaded" 'The update is installed as soon as the browser is closed.'
      }
      while (Test-BrowserRunning) {
        Start-Sleep -Seconds 5
      }
    }

    Write-DebugLog ('installing ' + $Fields['TAG'])
    $Proc = Start-Process -FilePath $AssetPath -ArgumentList '--do-not-launch-chrome' -PassThru -Wait
    if ($Proc.ExitCode -eq 0 -or $Proc.ExitCode -eq 3010) {
      try {
        if (Test-Path -LiteralPath $UpdateAvailablePath) {
          Remove-Item -LiteralPath $UpdateAvailablePath -Force -ErrorAction Stop
        }
      } catch {
        Write-DebugLog ('could not remove pending marker: ' + $_.Exception.Message)
      }
      Set-Content -LiteralPath $TagPath -Value $Fields['TAG'] -NoNewline
      if ($German) {
        Show-Notice "mavi-browser $Number wurde installiert" 'Das Update ist beim nächsten Start des Browsers aktiv.'
      } else {
        Show-Notice "mavi-browser $Number is installed" 'The update is used the next time the browser starts.'
      }
    } else {
      Write-DebugLog ('installer exit code ' + $Proc.ExitCode)
    }
  } catch {
    Write-DebugLog ('error: ' + $_.Exception.Message)
  } finally {
    try { $Lock.Dispose() } catch {}
    try { Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue } catch {}
  }
}

Main
