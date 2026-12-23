<# :
@echo off
setlocal EnableDelayedExpansion
title FFmpeg Auto-Installer ^& Version Manager - by Biraj2004
cd /d "%~dp0"

:: =======================================================================================================
:: GitHub      : https://github.com/Biraj2004
:: Developer   : Biraj
:: Description : Checks FFmpeg installation, shadowed PATH copies, version status, and PATH setup.
::               - Updates WinGet-managed Gyan.FFmpeg natively in place when installed via WinGet.
::               - Otherwise installs/updates FFmpeg Full Build cleanly under %LOCALAPPDATA%\FFmpeg\bin.
::               - Minimal, tasteful color palette: Cyan header titles, White clean body text,
::                 Green status alerts, Yellow warning gates, Gray dividers.
:: =======================================================================================================

where powershell >nul 2>&1
if errorlevel 1 (
    echo [ERROR] PowerShell was not found on this system. Cannot continue.
    echo.
    pause
    exit /b 1
)

powershell -NoProfile -NoLogo -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([System.IO.File]::ReadAllText('%~f0')))" %*
set "PS_EXIT=!ERRORLEVEL!"

echo -------------------------------------------------------------------------------------------------------
echo =======================================================================================================
echo [FINISHED] Script execution finished. GitHub: https://github.com/Biraj2004
echo =======================================================================================================
echo.
if "%~1"=="" pause
endlocal & exit /b %PS_EXIT%
#>

$ErrorActionPreference = 'Stop'
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    if ([Enum]::GetNames([Net.SecurityProtocolType]) -contains 'Tls13') {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls13
    }
} catch { }

function Normalize-Seg([string]$s) {
    if ([string]::IsNullOrWhiteSpace($s)) { return '' }
    $t = $s.Trim().Trim('"').Trim()
    if ($t.Length -gt 3) { $t = $t.TrimEnd('\', '/') }
    return $t
}

function Expand-Seg([string]$s) {
    $c = Normalize-Seg $s
    if (-not $c) { return '' }
    return (Normalize-Seg ([Environment]::ExpandEnvironmentVariables($c)))
}

function To-VerTuple([string]$v) {
    if ([string]::IsNullOrWhiteSpace($v)) { return $null }
    if ($v.Trim() -match 'v?(\d+(?:\.\d+)+)') {
        return ,@($Matches[1] -split '\.' | ForEach-Object { [int]$_ })
    }
    if ($v.Trim() -match '^v?(\d+)$') { return ,@([int]$Matches[1]) }
    return $null
}

function Cmp-VerTuple([int[]]$a, [int[]]$b) {
    if ($null -eq $a -and $null -eq $b) { return 0 }
    if ($null -eq $a) { return -1 }
    if ($null -eq $b) { return 1 }
    $max = [Math]::Max($a.Count, $b.Count)
    for ($i = 0; $i -lt $max; $i++) {
        $va = if ($i -lt $a.Count) { $a[$i] } else { 0 }
        $vb = if ($i -lt $b.Count) { $b[$i] } else { 0 }
        if ($va -lt $vb) { return -1 }
        if ($va -gt $vb) { return 1 }
    }
    return 0
}

function Get-RegPathRaw([string]$scope) {
    $hive = if ($scope -eq 'Machine') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
    $sub  = if ($scope -eq 'Machine') { 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment' } else { 'Environment' }
    $k = $hive.OpenSubKey($sub, $false)
    if (-not $k) { return [PSCustomObject]@{ Raw = ''; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Segs = @() } }
    try {
        $name = $k.GetValueNames() | Where-Object { $_ -ieq 'Path' } | Select-Object -First 1
        if (-not $name) { return [PSCustomObject]@{ Raw = ''; Kind = [Microsoft.Win32.RegistryValueKind]::ExpandString; Segs = @() } }
        $kind = $k.GetValueKind($name)
        $raw  = [string]$k.GetValue($name, '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $segs = @($raw -split ';' | ForEach-Object { Normalize-Seg $_ } | Where-Object { $_ })
        return [PSCustomObject]@{ Raw = $raw; Kind = $kind; Segs = $segs }
    } finally { $k.Dispose() }
}

function Refresh-ProcPath {
    $m = Get-RegPathRaw 'Machine'
    $u = Get-RegPathRaw 'User'
    $list = New-Object System.Collections.Generic.List[string]
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($s in ($m.Segs + $u.Segs)) {
        $ex = Expand-Seg $s
        if ($ex -and $seen.Add($ex)) { [void]$list.Add($ex) }
    }
    $env:Path = ($list -join ';')
}

$autoYes = ($args -contains '--yes' -or $args -contains '-y' -or $args -contains '--audit')
$auditOnly = ($args -contains '--audit')

Write-Host '=======================================================================================================' -ForegroundColor Gray
Write-Host '                      FFMPEG AUTOMATED INSTALLER & VERSION MANAGER                                     ' -ForegroundColor Cyan
Write-Host '                      Developed by : Biraj                                                             ' -ForegroundColor Gray
Write-Host '                      GitHub       : https://github.com/Biraj2004                                     ' -ForegroundColor Gray
Write-Host '=======================================================================================================' -ForegroundColor Gray
Write-Host ''
Write-Host ('[INFO] Working Folder   : ' + (Get-Location).Path) -ForegroundColor White
Write-Host '[INFO] Scope            : User Environment PATH & %LOCALAPPDATA%\FFmpeg\bin (or native WinGet)' -ForegroundColor White
Write-Host '[INFO] Action           : Version Check, Update Detection, Full Build Setup & PATH Setup' -ForegroundColor White
Write-Host '[INFO] Safety           : Interactive confirmation gates protect against accidental execution.' -ForegroundColor White
Write-Host ''

if (-not $autoYes) {
    Write-Host '=======================================================================================================' -ForegroundColor Yellow
    Write-Host ' WARNING: This script will check your FFmpeg installation, version status, and environment PATH.' -ForegroundColor Yellow
    Write-Host '=======================================================================================================' -ForegroundColor Yellow
    Write-Host ''
    $gateConfirm = Read-Host -Prompt 'Type Y and press Enter to proceed, or N to cancel'
    if ($gateConfirm -notmatch '^(y|yes)$') {
        Write-Host ''
        Write-Host '[CANCELLED] Script execution cancelled. No files or environment PATH variables were modified.' -ForegroundColor Yellow
        Write-Host ''
        exit 0
    }
}

Write-Host ''
Write-Host '[PROCESSING] Checking FFmpeg status and checking latest version online...' -ForegroundColor White
Write-Host '=======================================================================================================' -ForegroundColor Gray

Refresh-ProcPath
$targetRoot = Join-Path $env:LOCALAPPDATA 'FFmpeg'
$targetBin  = Join-Path $targetRoot 'bin'

$allFf = @(Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue -All)
$ff = $allFf | Select-Object -First 1
$fp = Get-Command ffprobe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$fy = Get-Command ffplay -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

$latestVer = 'Unknown'
$latestTag = $null
try {
    $rawVer = $null
    if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
        $rawVer = (curl.exe -fsSL --connect-timeout 6 "https://www.gyan.dev/ffmpeg/builds/release-version" 2>$null)
        if (-not $rawVer) {
            $hdrs = curl.exe -sI --connect-timeout 6 "https://github.com/GyanD/codexffmpeg/releases/latest" 2>$null
            foreach ($h in $hdrs) {
                if ($h -match '(?i)^location:\s*.+/releases/tag/([^\s/?#]+)') { $latestTag = $Matches[1].Trim(); break }
            }
        }
    }
    if ($rawVer) { $latestVer = $rawVer.ToString().Trim().TrimStart('v') }
    elseif ($latestTag) { $latestVer = $latestTag.TrimStart('v') }
} catch {
    $latestVer = 'Unable to check online'
}

$needInstallOrUpdate = $false
$updateReason = ''

if ($ff) {
    $binDir = Expand-Seg (Split-Path $ff.Source -Parent)
    $uReg   = Get-RegPathRaw 'User'
    $mReg   = Get-RegPathRaw 'Machine'
    $uSet   = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $mSet   = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($x in $uReg.Segs) { [void]$uSet.Add((Expand-Seg $x)) }
    foreach ($x in $mReg.Segs) { [void]$mSet.Add((Expand-Seg $x)) }

    $isUserSet = $uSet.Contains($binDir)
    $isSysSet  = $mSet.Contains($binDir)
    if ($isUserSet -and $isSysSet) { $pathStatus = 'ALREADY SET in both User and System PATH' }
    elseif ($isUserSet)            { $pathStatus = "Configured in User PATH ($binDir)" }
    elseif ($isSysSet)             { $pathStatus = "Configured in System PATH ($binDir)" }
    else                           { $pathStatus = "ACTIVE in current session PATH ($binDir)" }

    $rawVerLine = (& $ff.Source -version | Select-Object -First 1)
    $installedVer = if ($rawVerLine -match 'version\s+([^\s]+)') { $Matches[1] } else { $rawVerLine }
    $instShort = if ($installedVer -match '^(\d+(?:\.\d+)+)') { $Matches[1] } else { $installedVer }

    Write-Host ''
    Write-Host '=======================================================================================================' -ForegroundColor Cyan
    Write-Host '                                FFMPEG STATUS & VERSION REPORT                                        ' -ForegroundColor Cyan
    Write-Host '=======================================================================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '[INFO] FFmpeg Status         : ALREADY INSTALLED' -ForegroundColor Green
    Write-Host ('[INFO] Current Version       : v' + $instShort + ' (' + $rawVerLine + ')') -ForegroundColor White
    Write-Host ('[INFO] Latest Version        : v' + $latestVer) -ForegroundColor Gray
    Write-Host ('[INFO] Environment PATH      : ' + $pathStatus) -ForegroundColor Green
    if ($allFf.Count -gt 1) {
        Write-Host ('[WARN] Shadowed Copies       : ' + $allFf.Count + ' copies found in PATH (first wins)') -ForegroundColor Yellow
    }
    if ($isSysSet -and -not $isUserSet -and $uReg.Segs.Count -gt 0) {
        $otherUserFf = $allFf | Where-Object { $uSet.Contains((Expand-Seg (Split-Path $_.Source -Parent))) } | Select-Object -First 1
        if ($otherUserFf) {
            Write-Host ('[WARN] System Override       : System PATH copy overrides User PATH (' + $otherUserFf.Source + ')') -ForegroundColor Yellow
        }
    }
    Write-Host ''
    Write-Host (' [ffmpeg]  : ' + $ff.Source) -ForegroundColor White
    if ($fp) { Write-Host (' [ffprobe] : ' + $fp.Source) -ForegroundColor White } else { Write-Host ' [ffprobe] : Not found in PATH' -ForegroundColor Yellow }
    if ($fy) { Write-Host (' [ffplay]  : ' + $fy.Source) -ForegroundColor White } else { Write-Host ' [ffplay]  : Not found in PATH' -ForegroundColor Yellow }
    Write-Host ''

    $isLatest = $false
    $curTup = To-VerTuple $instShort
    $latTup = To-VerTuple $latestVer
    if ($curTup -and $latTup) {
        if ((Cmp-VerTuple $curTup $latTup) -ge 0) { $isLatest = $true }
    } elseif ($latestVer -ne 'Unknown' -and $latestVer -ne 'Unable to check online' -and $installedVer.Contains($latestVer)) {
        $isLatest = $true
    }

    if ($isLatest) {
        Write-Host '[INFO] Version Check         : YOU ARE ON THE LATEST VERSION!' -ForegroundColor Green
        Write-Host '=======================================================================================================' -ForegroundColor Gray
        Write-Host '[SUCCESS] No update needed. Exiting safely.' -ForegroundColor Green
        Write-Host '=======================================================================================================' -ForegroundColor Gray
        exit 0
    } elseif ($auditOnly) {
        Write-Host ('[INFO] Version Check         : UPDATE AVAILABLE (v' + $instShort + ' -> v' + $latestVer + ')') -ForegroundColor Yellow
        exit 0
    } else {
        Write-Host ('[INFO] Version Check         : UPDATE AVAILABLE (v' + $instShort + ' -> v' + $latestVer + ')') -ForegroundColor Yellow
        Write-Host '=======================================================================================================' -ForegroundColor Yellow
        Write-Host ''
        $ans = Read-Host -Prompt "An update is available (v$instShort -> v$latestVer). Type Y to UPDATE, or N to keep current version"
        if ($ans -and $ans -match '^(y|yes)$') {
            $needInstallOrUpdate = $true
            $updateReason = "Updating FFmpeg from v$instShort to v$latestVer"
        } else {
            Write-Host ''
            Write-Host ('[INFO] Update skipped. Keeping current version (v' + $instShort + '). Exiting safely.') -ForegroundColor Yellow
            exit 0
        }
    }
} else {
    Write-Host ''
    Write-Host '=======================================================================================================' -ForegroundColor Cyan
    Write-Host '                                FFMPEG STATUS & VERSION REPORT                                        ' -ForegroundColor Cyan
    Write-Host '=======================================================================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '[INFO] FFmpeg Status         : NOT INSTALLED' -ForegroundColor Yellow
    Write-Host ('[INFO] Latest Version        : v' + $latestVer) -ForegroundColor White
    Write-Host '[INFO] Environment PATH      : NOT CONFIGURED' -ForegroundColor Yellow
    Write-Host ''
    if ($auditOnly) { exit 0 }
    $ans = Read-Host -Prompt "FFmpeg Full Build (v$latestVer) will be installed. Type Y to INSTALL, or N to cancel"
    if ($ans -and $ans -match '^(y|yes)$') {
        $needInstallOrUpdate = $true
        $updateReason = "Installing FFmpeg Full Build (v$latestVer)"
    } else {
        Write-Host ''
        Write-Host '[CANCELLED] Installation cancelled. Exiting safely.' -ForegroundColor Yellow
        exit 0
    }
}

if (-not $needInstallOrUpdate) { exit 0 }

Write-Host ''
Write-Host ('[PROCESSING] ' + $updateReason + ' ...') -ForegroundColor White

# Native WinGet update path if active FFmpeg is managed by WinGet
if ($ff -and ($ff.Source -like '*\Microsoft\WinGet\Packages\Gyan.FFmpeg*') -and (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
    Write-Host '[NATIVE] Updating WinGet-managed Gyan.FFmpeg in place...' -ForegroundColor Cyan
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & winget.exe upgrade --id Gyan.FFmpeg --exact --accept-package-agreements --accept-source-agreements
        $wgCode = $LASTEXITCODE
    } finally { $ErrorActionPreference = $prevPref }
    if ($wgCode -eq 0) {
        Refresh-ProcPath
        $finalFf = Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $finalFp = Get-Command ffprobe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $finalFy = Get-Command ffplay -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $newVerLine = if ($finalFf) { & $finalFf.Source -version | Select-Object -First 1 } else { "v$latestVer" }
        Write-Host ''
        Write-Host '=======================================================================================================' -ForegroundColor Green
        Write-Host ('[SUCCESS] WinGet FFmpeg update complete! Active Version: ' + $newVerLine) -ForegroundColor Green
        if ($finalFf) { Write-Host (' [ffmpeg]  : ' + $finalFf.Source) -ForegroundColor White }
        if ($finalFp) { Write-Host (' [ffprobe] : ' + $finalFp.Source) -ForegroundColor White }
        if ($finalFy) { Write-Host (' [ffplay]  : ' + $finalFy.Source) -ForegroundColor White }
        Write-Host '=======================================================================================================' -ForegroundColor Green
        Write-Host ''
        exit 0
    }
    Write-Host "[WARNING] WinGet upgrade exited with code $wgCode; falling back to %LOCALAPPDATA%\FFmpeg\bin." -ForegroundColor Yellow
}

$zipPath = Join-Path $env:TEMP ("ffmpeg-full_build_" + $PID + ".zip")
$extractTmp = Join-Path $env:TEMP ("ffmpeg_ext_" + $PID)
$ghUrl = if ($latestVer -and $latestVer -ne 'Unknown' -and $latestVer -ne 'Unable to check online') {
    "https://github.com/GyanD/codexffmpeg/releases/download/$latestVer/ffmpeg-$latestVer-full_build.zip"
} else { $null }
$fallbackUrl = 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'

$downloadSuccess = $false
if ($ghUrl) {
    Write-Host ('[PROCESSING] Downloading FFmpeg v' + $latestVer + ' Full Build package archive ...') -ForegroundColor White
    try {
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            & curl.exe -fsSL --retry 2 -o "$zipPath" "$ghUrl"
            if ($LASTEXITCODE -eq 0 -and (Test-Path $zipPath) -and (Get-Item $zipPath).Length -gt 1024000) { $downloadSuccess = $true }
        }
        if (-not $downloadSuccess) {
            Invoke-WebRequest -Uri $ghUrl -OutFile $zipPath -UseBasicParsing
            if ((Test-Path $zipPath) -and (Get-Item $zipPath).Length -gt 1024000) { $downloadSuccess = $true }
        }
    } catch { }
}
if (-not $downloadSuccess) {
    Write-Host '[WARNING] Full Build GitHub URL unavailable; downloading verified gyan.dev essentials archive...' -ForegroundColor Yellow
    try {
        Invoke-WebRequest -Uri $fallbackUrl -OutFile $zipPath -UseBasicParsing
        if ((Test-Path $zipPath) -and (Get-Item $zipPath).Length -gt 1024000) { $downloadSuccess = $true }
    } catch { }
}
if (-not $downloadSuccess) {
    Write-Host '[ERROR] Failed to download FFmpeg release package archive.' -ForegroundColor Red
    exit 1
}

Write-Host ('[PROCESSING] Extracting binaries cleanly to: ' + $targetBin + ' ...') -ForegroundColor White
if (Test-Path -LiteralPath $extractTmp) { Remove-Item -LiteralPath $extractTmp -Recurse -Force -ErrorAction SilentlyContinue }
Expand-Archive -Path $zipPath -DestinationPath $extractTmp -Force
Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue

$binFile = Get-ChildItem -Path $extractTmp -Recurse -Filter 'ffmpeg.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $binFile) {
    Remove-Item -LiteralPath $extractTmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '[ERROR] Could not locate ffmpeg.exe inside extracted files.' -ForegroundColor Red
    exit 1
}
$srcBinDir = $binFile.DirectoryName
if (Test-Path -LiteralPath $targetRoot) {
    Get-ChildItem -LiteralPath $targetRoot -Directory -Filter 'ffmpeg-*' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Path $targetBin -Force | Out-Null
Get-ChildItem -LiteralPath $srcBinDir -File | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $targetBin $_.Name) -Force
}
Remove-Item -LiteralPath $extractTmp -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ('[PROCESSING] Updating User Environment PATH (REG_EXPAND_SZ preserved): ' + $targetBin + ' ...') -ForegroundColor White
$uState = Get-RegPathRaw 'User'
$stalePat = (Expand-Seg $targetRoot) + '\ffmpeg-*\bin'
$kept = New-Object System.Collections.Generic.List[string]
$seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$normTarget = Expand-Seg $targetBin
[void]$seen.Add($normTarget)
[void]$kept.Add($normTarget)
foreach ($seg in $uState.Segs) {
    $ex = Expand-Seg $seg
    if (-not $ex -or ($ex -like $stalePat)) { continue }
    if ($seen.Add($ex)) { [void]$kept.Add($seg) }
}
$newUserRaw = ($kept -join ';')
$targetKind = if ($uState.Kind -eq [Microsoft.Win32.RegistryValueKind]::String -and $newUserRaw -notmatch '%[^%]+%') {
    [Microsoft.Win32.RegistryValueKind]::String
} else {
    [Microsoft.Win32.RegistryValueKind]::ExpandString
}
$regKey = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment', $true)
try { $regKey.SetValue('Path', $newUserRaw, $targetKind) } finally { $regKey.Dispose() }

try {
    Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class FfEnvN { [DllImport("user32.dll", SetLastError=true, CharSet=CharSet.Auto)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, UIntPtr w, string l, uint f, uint t, out UIntPtr r); }' -ErrorAction SilentlyContinue
    $r = [UIntPtr]::Zero
    [void][FfEnvN]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$r)
} catch { }

Refresh-ProcPath
$finalFf = Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$finalFp = Get-Command ffprobe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$finalFy = Get-Command ffplay -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$newVerLine = & "$targetBin\ffmpeg.exe" -version | Select-Object -First 1

Write-Host ''
Write-Host '=======================================================================================================' -ForegroundColor Green
Write-Host ('[SUCCESS] FFmpeg update complete! Active Version: ' + $newVerLine) -ForegroundColor Green
Write-Host (' [User PATH Precedence] : ' + $targetBin) -ForegroundColor Green
if ($finalFf) { Write-Host (' [ffmpeg]               : ' + $finalFf.Source) -ForegroundColor White }
if ($finalFp) { Write-Host (' [ffprobe]              : ' + $finalFp.Source) -ForegroundColor White }
if ($finalFy) { Write-Host (' [ffplay]               : ' + $finalFy.Source) -ForegroundColor White }
Write-Host '=======================================================================================================' -ForegroundColor Green
Write-Host ''
