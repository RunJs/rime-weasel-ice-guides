<#
  fix-weasel-update.ps1

  Repairs the Weasel (Rime for Windows) updater on networks where:
    - some GitHub Pages anycast IPs (185.199.108-111.153) are blackholed, so the
      WinSparkle appcast check (rime.github.io -> rime.im) times out randomly;
    - release-assets.githubusercontent.com is DNS-poisoned to 127.0.0.1, so the
      installer download fails even when the update check succeeds.

  Usage (from an elevated PowerShell):
    powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-weasel-update.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-weasel-update.ps1 -Install

  -Install downloads the latest installer advertised by the appcast, verifies its
  SHA-256 against the GitHub API digest, then runs it silently (/S).
  NOTE: silent install sets CheckForUpdates=0; this script restores it to 1.
  A reboot is required after an upgrade so running apps drop the old weasel.dll
  (otherwise the old TSF component talks the old IPC format to the new server
  and you get: boost::archive::archive_exception: input stream error).
#>
param(
  [switch]$Install,
  [switch]$SkipHosts,
  [string]$LogFile = (Join-Path $PSScriptRoot 'fix-weasel-update.log')
)
$ErrorActionPreference = 'Stop'
$Curl = Join-Path $env:WINDIR 'System32\curl.exe'
$HostsPath = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
$UpdatesKey = 'HKCU:\Software\Rime\Weasel\Updates'
$UninstallKey = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Weasel'
$WeaselKey = 'HKLM:\SOFTWARE\WOW6432Node\Rime\Weasel'

function W([string]$m) {
  $line = "{0}  {1}" -f (Get-Date).ToString('HH:mm:ss'), $m
  try { $line | Out-File -FilePath $LogFile -Append -Encoding utf8 } catch {}
  Write-Host $line
}

# Native commands (curl) write errors to stderr; with EAP=Stop that would abort
# the probe loop on the first blocked IP. Capture stderr into a temp file so the
# expected "connection timed out" noise neither aborts the script nor pollutes
# the -w output we parse.
function Invoke-Curl([string[]]$curlArgs) {
  $errFile = Join-Path ([IO.Path]::GetTempPath()) ('weasel-curl-' + [guid]::NewGuid().ToString('N') + '.txt')
  try {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $out = & $Curl @curlArgs 2>$errFile } finally { $ErrorActionPreference = $old }
    return ((@($out) -join "`n").Trim())
  } finally {
    if (Test-Path -LiteralPath $errFile) { Remove-Item -LiteralPath $errFile -Force -ErrorAction SilentlyContinue }
  }
}

function Test-Endpoint([string]$resolve, [string]$url, [string]$expect) {
  $r = Invoke-Curl @('-sS', '-m', '4', '--connect-timeout', '3', '--resolve', $resolve,
    '-o', 'NUL', '-w', '%{http_code} %{time_total}', $url)
  $ok = ($r -match $expect)
  $t = 99.0
  if ($r -match ' (\d+(?:\.\d+)?)$') { $t = [double]$Matches[1] }
  return [pscustomobject]@{ ok = $ok; time = $t; raw = ($r -replace '\s+', ' ') }
}

function Set-AutoCheck {
  if (-not (Test-Path $UpdatesKey)) { New-Item -Path $UpdatesKey -Force | Out-Null }
  New-ItemProperty -Path $UpdatesKey -Name CheckForUpdates -Value '1' -PropertyType String -Force | Out-Null
}

try {
  W "=== fix-weasel-update start (Install=$Install SkipHosts=$SkipHosts) ==="
  $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
  if (-not $isAdmin) {
    W "ERROR: not running as administrator. Right-click PowerShell -> Run as administrator, or use the .cmd wrapper."
    exit 5
  }

  # ---------- 1. pick fastest working IPs ----------
  if (-not $SkipHosts) {
    Copy-Item $HostsPath (Join-Path $PSScriptRoot ("hosts-{0}.bak" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))) -Force

    # rime.github.io (plain HTTP appcast) and rime.im (HTTPS after 301) share the
    # GitHub Pages anycast range 185.199.108-111.153; .108/.110 were blackholed.
    $bestApp = $null
    foreach ($ip in @('185.199.108.153', '185.199.109.153', '185.199.110.153', '185.199.111.153')) {
      $a = Test-Endpoint "rime.github.io:80:$ip" 'http://rime.github.io/release/weasel/appcast.xml' '^301 '
      $b = Test-Endpoint "rime.im:443:$ip" 'https://rime.im/release/weasel/appcast.xml' '^200 '
      $ok = $a.ok -and $b.ok
      $cost = [Math]::Max($a.time, $b.time)
      W ("  probe {0}: github.io={1} | rime.im={2} => {3}" -f $ip, $a.raw, $b.raw, $(if ($ok) { 'OK' } else { 'FAIL' }))
      if ($ok -and ($null -eq $bestApp -or $cost -lt $bestApp.cost)) {
        $bestApp = [pscustomobject]@{ ip = $ip; cost = $cost }
      }
    }

    # GitHub release assets live on 185.199.108-111.133; DNS for this host is
    # poisoned to 127.0.0.1 on affected networks.
    $bestRel = $null
    foreach ($ip in @('185.199.108.133', '185.199.109.133', '185.199.110.133', '185.199.111.133')) {
      $r = Test-Endpoint "release-assets.githubusercontent.com:443:$ip" 'https://release-assets.githubusercontent.com/' '^[1-5]\d\d '
      W ("  probe {0}: release-assets={1} => {2}" -f $ip, $r.raw, $(if ($r.ok) { 'OK' } else { 'FAIL' }))
      if ($r.ok -and ($null -eq $bestRel -or $r.time -lt $bestRel.cost)) {
        $bestRel = [pscustomobject]@{ ip = $ip; cost = $r.time }
      }
    }

    if ($null -eq $bestApp -or $null -eq $bestRel) {
      W "ERROR: no candidate IP passed the probes; leaving hosts untouched. Your network may be fully offline or use a different blocklist."
      exit 2
    }
    W ("picked: appcast ip={0} ({1:N2}s) | release-assets ip={2} ({3:N2}s)" -f $bestApp.ip, $bestApp.cost, $bestRel.ip, $bestRel.cost)

    # ---------- 2. rewrite managed block in hosts ----------
    $lines = @(Get-Content $HostsPath)
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($l in $lines) {
      if ($l -match '^# >>> Weasel update fix') { $skip = $true; continue }
      if ($l -match '^# <<< Weasel update fix') { $skip = $false; continue }
      if (-not $skip) { $out.Add($l) }
    }
    $out.Add('# >>> Weasel update fix (managed by fix-weasel-update.ps1) >>>')
    $out.Add("$($bestApp.ip)`trime.github.io`t# Weasel appcast, 301 to rime.im")
    $out.Add("$($bestApp.ip)`trime.im`t# redirect target of appcast")
    $out.Add("$($bestRel.ip)`trelease-assets.githubusercontent.com`t# Weasel installer download")
    $out.Add('# <<< Weasel update fix <<<')
    Set-Content -Path $HostsPath -Value $out -Encoding ASCII
    & (Join-Path $env:WINDIR 'System32\ipconfig.exe') /flushdns | Out-Null
    W "hosts updated, DNS cache flushed"
  } else {
    W "SkipHosts: hosts untouched"
  }

  # ---------- 3. verify the whole update chain with the system resolver ----------
  $meta = Invoke-Curl @('-sS', '-L', '-m', '20', '-o', 'NUL', '-w', 'code=%{http_code} total=%{time_total}s', 'http://rime.github.io/release/weasel/appcast.xml')
  W "verify appcast chain: $meta"
  $appcast = Invoke-Curl @('-sS', '-L', '-m', '20', 'http://rime.github.io/release/weasel/appcast.xml')
  if ($appcast -notmatch '<rss') { W "ERROR: appcast fetch failed or unexpected body"; exit 2 }
  $latest = ''
  if ($appcast -match 'sparkle:version="([^"]+)"') { $latest = $Matches[1] }
  $enclosure = ''
  if ($appcast -match '(?s)<enclosure[^>]*url="([^"]+)"') { $enclosure = $Matches[1] }
  W "appcast says latest=$latest enclosure=$enclosure"

  $u = Get-ItemProperty $UninstallKey -ErrorAction SilentlyContinue
  $w = Get-ItemProperty $WeaselKey -ErrorAction SilentlyContinue
  $installed = ''
  if ($u) { $installed = [string]$u.DisplayVersion }
  W "installed: $installed (root=$($w.WeaselRoot))"

  # download probe (first 2 KB of the installer) - proves the asset host works
  if ($enclosure) {
    $dl = Invoke-Curl @('-sS', '-L', '-m', '25', '-r', '0-2047', '-o', 'NUL', '-w', 'code=%{http_code} connect=%{time_connect}s total=%{time_total}s', $enclosure)
    W "verify installer download: $dl"
  }

  # ---------- 4. restore auto update check ----------
  Set-AutoCheck
  W "HKCU CheckForUpdates = 1"

  # ---------- 5. optional: download + verify + silent install ----------
  if ($Install) {
    if (-not $enclosure) { W "ERROR: appcast has no enclosure URL"; exit 3 }
    if ($installed -ne '' -and $latest -ne '' -and ($installed -eq $latest -or $installed -like "$latest.*")) {
      W "already on latest ($installed), skipping install"
    } else {
      $fileName = Split-Path $enclosure -Leaf
      $dlDir = Join-Path $env:TEMP 'weasel-installers'
      if (-not (Test-Path $dlDir)) { New-Item -Path $dlDir -ItemType Directory -Force | Out-Null }
      $installer = Join-Path $dlDir $fileName
      W "downloading $fileName ..."
      $null = Invoke-Curl @('-sS', '-L', '-m', '600', '--retry', '2', '-o', $installer, $enclosure)
      if (-not (Test-Path $installer) -or (Get-Item $installer).Length -lt 1MB) { W "ERROR: download failed"; exit 3 }
      $hash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLower()
      W "downloaded size=$((Get-Item $installer).Length) sha256=$hash"

      # verify against the digest published by the GitHub Releases API
      $apiUrls = @()
      if ($latest -ne '') { $apiUrls += "https://api.github.com/repos/rime/weasel/releases/tags/$latest" }
      $apiUrls += 'https://api.github.com/repos/rime/weasel/releases/latest'
      $asset = $null
      foreach ($api in $apiUrls) {
        $json = Invoke-Curl @('-sS', '-m', '20', '-H', 'User-Agent: fix-weasel-update', $api)
        try { $rel = $json | ConvertFrom-Json } catch { $rel = $null }
        if ($rel -and $rel.assets) {
          $asset = $rel.assets | Where-Object { $_.name -eq $fileName } | Select-Object -First 1
          if ($asset) { break }
        }
      }
      if ($asset -and $asset.digest) {
        $expected = ([string]$asset.digest -replace '^sha256:', '').ToLower()
        if ($expected -ne $hash) { W "ERROR: SHA-256 mismatch! expected=$expected got=$hash. Installer NOT executed."; exit 4 }
        W "SHA-256 verified against GitHub API digest"
      } else {
        W "WARNING: official digest not found in API response; continuing with local hash only"
      }

      W "running installer silently (/S) ..."
      $psi = New-Object Diagnostics.ProcessStartInfo
      $psi.FileName = $installer
      $psi.Arguments = '/S'
      $psi.UseShellExecute = $false
      # Do NOT use Start-Process -Wait: the NSIS installer spawns the resident
      # WeaselServer.exe and -Wait would wait for the whole process tree forever.
      $proc = [Diagnostics.Process]::Start($psi)
      $proc.WaitForExit()
      W "installer exit code: $($proc.ExitCode)"
      Start-Sleep -Seconds 4

      $u = Get-ItemProperty $UninstallKey -ErrorAction SilentlyContinue
      $w = Get-ItemProperty $WeaselKey -ErrorAction SilentlyContinue
      W "after install: $($u.DisplayName) $($u.DisplayVersion) root=$($w.WeaselRoot)"
      Set-AutoCheck
      W "HKCU CheckForUpdates restored to 1 (silent install sets it to 0)"
    }
  }

  # ---------- 6. clean leftover old version folders ----------
  $root = ''
  $w = Get-ItemProperty $WeaselKey -ErrorAction SilentlyContinue
  if ($w) { $root = [string]$w.WeaselRoot }
  if ($root -and (Test-Path $root)) {
    $base = Split-Path $root -Parent
    Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'weasel-*' -and $_.FullName -ne $root } | ForEach-Object {
      try {
        Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop
        W "removed leftover dir: $($_.FullName)"
      } catch {
        W "leftover dir kept (in use?): $($_.FullName) -> $($_.Exception.Message)"
      }
    }
  }

  W "=== DONE === (if an upgrade happened, REBOOT now so apps reload the new weasel.dll)"
  exit 0
}
catch {
  W "ERROR: $($_.Exception.Message)"
  exit 1
}
