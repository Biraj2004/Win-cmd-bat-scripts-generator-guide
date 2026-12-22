<# :
@echo off
setlocal EnableDelayedExpansion
title Replace VS Code Default Open With RS Code - by Biraj2004
cd /d "%~dp0"

:: =======================================================================================================
:: GitHub      : https://github.com/Biraj2004
:: Developer   : Biraj
:: Description : Detects the current default Windows code editor and replaces VS Code's DEFAULT
::                double-click file associations with RS Code (Rust client of VS Code) while keeping
::                EXPLICIT VS Code launch options working normally.
::                - Auto-detects the active default code editor via Windows Shell (AssocQueryString)
::                  across all code extensions and active ProgIDs.
::                - Redirects ONLY active default (double-click) ProgIDs that currently resolve to
::                  Code.exe (e.g. VSCode.py, VSCode.js, VSCode.rs, conf_auto_file) -> rscode.exe.
::                - Explicitly PRESERVES VS Code when chosen intentionally:
::                    * Explorer right-click "Open with Code" (*, Directory, Background, Drive)
::                    * Right-click "Open with -> Visual Studio Code" (Applications\Code.exe & OpenWithList)
::                    * Non-VSCode-default OpenWithProgids (e.g. VSCode.html, VSCode.md, VSCode.txt)
::                    * App Paths\code.exe (Win+R / code CLI) & vscode:// URL protocol
::                - Preserves original state in %LOCALAPPDATA%\Biraj2004\ReplaceVSCodeWithRSCode\ so
::                  re-running Replace is 100% idempotent and Reverse restores byte-for-byte.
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
endlocal
exit /b !PS_EXIT!
#>

$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'Replace VS Code Default Open With RS Code - by Biraj2004'

$dividerHeavy = '=' * 103
$dividerLight = '-' * 103

# -----------------------------------------------------------------------------
# 1. Visual Header
# -----------------------------------------------------------------------------
Write-Host $dividerHeavy -ForegroundColor Cyan
Write-Host '               REPLACE VS CODE DEFAULT OPEN WITH RS CODE (KEEP EXPLICIT VS CODE)' -ForegroundColor Cyan
Write-Host '                                   Developed by : Biraj' -ForegroundColor Gray
Write-Host '                                   GitHub       : https://github.com/Biraj2004' -ForegroundColor Gray
Write-Host $dividerHeavy -ForegroundColor Cyan
Write-Host ''

# -----------------------------------------------------------------------------
# 2. Win32 Interop (AssocQueryString + SHChangeNotify)
# -----------------------------------------------------------------------------
$win32Source = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class WinShellHelper {
    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint AssocQueryString(
        uint flags,
        uint str,
        string pszAssoc,
        string pszExtra,
        StringBuilder pszOut,
        ref uint pcchOut
    );

    [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

    public static string QueryAssoc(string ext, uint assocStr) {
        string[] verbs = new string[] { "open", null };
        foreach (string verb in verbs) {
            StringBuilder sb = new StringBuilder(1024);
            uint len = (uint)sb.Capacity;
            uint hr = AssocQueryString(0, assocStr, ext, verb, sb, ref len);
            if (hr == 0 && sb.Length > 0) {
                return sb.ToString();
            }
        }
        return "";
    }

    public static void FlushShellCache() {
        // SHCNE_ASSOCCHANGED = 0x08000000, SHCNF_FLUSH = 0x1000
        SHChangeNotify(0x08000000, 0x1000, IntPtr.Zero, IntPtr.Zero);
    }
}
'@
Add-Type -TypeDefinition $win32Source -ErrorAction Stop

# -----------------------------------------------------------------------------
# 3. Constants & Configuration
# -----------------------------------------------------------------------------
$backupDir      = Join-Path $env:LOCALAPPDATA 'Biraj2004\ReplaceVSCodeWithRSCode'
$backupJsonPath = Join-Path $backupDir 'backup_state.json'

$coreCodeExtensions = @(
    '.py', '.js', '.ts', '.tsx', '.jsx', '.mjs', '.cjs',
    '.c', '.cpp', '.cc', '.h', '.hpp', '.rs', '.go', '.java',
    '.cs', '.php', '.rb', '.lua', '.dart', '.vue', '.json',
    '.yaml', '.yml', '.toml', '.xml', '.css', '.scss', '.less',
    '.sql', '.sh', '.bash', '.ps1', '.md', '.code-workspace',
    '.gitignore', '.dockerfile', '.cmake', '.ipynb', '.conf', '.cfg'
)

$explicitShellMenuSubKeys = @(
    @{ SubKey = 'Software\Classes\*\shell\VSCode';                    Desc = 'Files (*) Open with Code' },
    @{ SubKey = 'Software\Classes\Directory\shell\VSCode';            Desc = 'Folders Open with Code' },
    @{ SubKey = 'Software\Classes\Directory\Background\shell\VSCode'; Desc = 'Background Open with Code' },
    @{ SubKey = 'Software\Classes\Drive\shell\VSCode';                Desc = 'Drives Open with Code' }
)

# -----------------------------------------------------------------------------
# 4. Registry & Path Helpers
# -----------------------------------------------------------------------------
function Test-IsVSCodeExePath {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    # Match Code.exe specifically, never rscode.exe
    return ($Text -match '(?i)(?:^|[\\/])Code\.exe(?:"|\s|$)')
}

function Test-IsRSCodeExePath {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    return ($Text -match '(?i)(?:^|[\\/])rscode\.exe(?:"|\s|$)')
}

function Get-RegistryRawValue {
    param(
        [Microsoft.Win32.RegistryKey]$RootKey,
        [string]$SubKeyPath,
        [string]$ValueName
    )
    $k = $RootKey.OpenSubKey($SubKeyPath, $false)
    if (-not $k) {
        return [PSCustomObject]@{ KeyExists = $false; ValueExists = $false; Value = $null; Kind = 'String' }
    }
    try {
        $exists = $false
        foreach ($n in $k.GetValueNames()) {
            if ($n -eq $ValueName) { $exists = $true; break }
        }
        if (-not $exists) {
            return [PSCustomObject]@{ KeyExists = $true; ValueExists = $false; Value = $null; Kind = 'String' }
        }
        $val  = $k.GetValue($ValueName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $kind = $k.GetValueKind($ValueName).ToString()
        return [PSCustomObject]@{ KeyExists = $true; ValueExists = $true; Value = $val; Kind = $kind }
    } finally {
        $k.Close()
    }
}

function Set-RegistryRawValue {
    param(
        [Microsoft.Win32.RegistryKey]$RootKey,
        [string]$SubKeyPath,
        [string]$ValueName,
        [object]$ValueData,
        [string]$Kind = 'String'
    )
    $k = $RootKey.CreateSubKey($SubKeyPath, $true)
    try {
        $regKind = [Microsoft.Win32.RegistryValueKind]::$Kind
        if ($null -eq $ValueData -and $regKind -eq [Microsoft.Win32.RegistryValueKind]::String) {
            $ValueData = ''
        }
        $k.SetValue($ValueName, $ValueData, $regKind)
    } finally {
        $k.Close()
    }
}

function Remove-RegistryRawValue {
    param(
        [Microsoft.Win32.RegistryKey]$RootKey,
        [string]$SubKeyPath,
        [string]$ValueName
    )
    $k = $RootKey.OpenSubKey($SubKeyPath, $true)
    if (-not $k) { return }
    try {
        $k.DeleteValue($ValueName, $false)
    } finally {
        $k.Close()
    }
}

function Remove-RegistrySubKeyIfEmpty {
    param(
        [Microsoft.Win32.RegistryKey]$RootKey,
        [string]$SubKeyPath
    )
    $k = $RootKey.OpenSubKey($SubKeyPath, $false)
    if (-not $k) { return }
    $hasChildren = ($k.SubKeyCount -gt 0 -or $k.ValueCount -gt 0)
    $k.Close()
    if (-not $hasChildren) {
        $parentPath = [System.IO.Path]::GetDirectoryName($SubKeyPath)
        $leafName   = [System.IO.Path]::GetFileName($SubKeyPath)
        if ($parentPath -and $leafName) {
            $pk = $RootKey.OpenSubKey($parentPath, $true)
            if ($pk) {
                try { $pk.DeleteSubKey($leafName, $false) } finally { $pk.Close() }
            }
        }
    }
}

function Find-RSCodeExecutable {
    param([string[]]$ScriptArgs)

    if ($ScriptArgs -and $ScriptArgs.Count -gt 0) {
        foreach ($arg in $ScriptArgs) {
            if ($arg -and -not $arg.StartsWith('-') -and (Test-Path -LiteralPath $arg) -and (Test-IsRSCodeExePath $arg)) {
                return (Resolve-Path -LiteralPath $arg).Path
            }
        }
    }

    $candidates = New-Object System.Collections.Generic.List[string]

    $appPathInfo = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath 'Software\Microsoft\Windows\CurrentVersion\App Paths\rscode.exe' -ValueName ''
    if ($appPathInfo.ValueExists -and $appPathInfo.Value) { $candidates.Add([string]$appPathInfo.Value) }

    $cmdExe = Get-Command 'rscode.exe' -ErrorAction SilentlyContinue
    if ($cmdExe -and $cmdExe.Source) { $candidates.Add($cmdExe.Source) }

    $cmdWrapper = Get-Command 'rscode.cmd' -ErrorAction SilentlyContinue
    if ($cmdWrapper -and $cmdWrapper.Source) {
        $parentBin = Split-Path -Parent $cmdWrapper.Source
        $candidates.Add((Join-Path (Split-Path -Parent $parentBin) 'rscode.exe'))
    }

    $candidates.Add("$env:LOCALAPPDATA\Programs\RSCode\rscode.exe")
    $candidates.Add("$env:ProgramFiles\RSCode\rscode.exe")
    $candidates.Add("${env:ProgramFiles(x86)}\RSCode\rscode.exe")
    $candidates.Add("$env:USERPROFILE\scoop\apps\rscode\current\rscode.exe")

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            return (Resolve-Path -LiteralPath $c).Path
        }
    }
    return $null
}

function Find-VSCodeExecutable {
    param([string]$BackupCodePath)

    $candidates = New-Object System.Collections.Generic.List[string]
    if ($BackupCodePath) { $candidates.Add($BackupCodePath) }

    $appPathInfo = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath 'Software\Microsoft\Windows\CurrentVersion\App Paths\code.exe' -ValueName ''
    if ($appPathInfo.ValueExists -and $appPathInfo.Value -and (Test-IsVSCodeExePath $appPathInfo.Value)) {
        $candidates.Add([string]$appPathInfo.Value)
    }

    $cmdWrapper = Get-Command 'code.cmd' -ErrorAction SilentlyContinue
    if ($cmdWrapper -and $cmdWrapper.Source) {
        $parentBin = Split-Path -Parent $cmdWrapper.Source
        $candidates.Add((Join-Path (Split-Path -Parent $parentBin) 'Code.exe'))
    }

    $candidates.Add("$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe")
    $candidates.Add("$env:ProgramFiles\Microsoft VS Code\Code.exe")
    $candidates.Add("${env:ProgramFiles(x86)}\Microsoft VS Code\Code.exe")
    $candidates.Add("$env:LOCALAPPDATA\Programs\Microsoft VS Code Insiders\Code - Insiders.exe")
    $candidates.Add("$env:USERPROFILE\scoop\apps\vscode\current\Code.exe")

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            return (Resolve-Path -LiteralPath $c).Path
        }
    }
    return $null
}

function Resolve-EditorLabel {
    param(
        [string]$ExePath,
        [string]$ProgId,
        [string]$AppName
    )
    if (Test-IsRSCodeExePath $ExePath) { return 'RS Code' }
    if (Test-IsVSCodeExePath $ExePath) { return 'VS Code' }

    $leaf = if ($ExePath) { [System.IO.Path]::GetFileNameWithoutExtension($ExePath) } else { '' }
    switch -Regex ($leaf) {
        '^Antigravity$'  { return 'Antigravity' }
        '^Cursor$'       { return 'Cursor' }
        '^Windsurf$'     { return 'Windsurf' }
        '^Zed$'          { return 'Zed' }
        '^pycharm'       { return 'PyCharm' }
        '^webstorm'      { return 'WebStorm' }
        '^idea'          { return 'IntelliJ IDEA' }
        '^clion'         { return 'CLion' }
        '^goland'        { return 'GoLand' }
        '^rider'         { return 'Rider' }
        '^notepad\+\+$'  { return 'Notepad++' }
        '^sublime_text$' { return 'Sublime Text' }
        '^Typora$'       { return 'Typora' }
        '^Notepads$'     { return 'Notepads' }
        '^notepad$'      { return 'Windows Notepad' }
        '^devenv$'       { return 'Visual Studio' }
        '^atom$'         { return 'Atom' }
    }

    if ($AppName) { return $AppName }
    if ($leaf)    { return $leaf }
    if ($ProgId) {
        switch -Regex ($ProgId) {
            '^IdeaIC'   { return 'IntelliJ IDEA' }
            '^PyCharm'  { return 'PyCharm' }
            '^WebStorm' { return 'WebStorm' }
        }
        return $ProgId
    }
    return '(Unassigned)'
}

function Get-BackupState {
    if (-not (Test-Path -LiteralPath $backupJsonPath)) { return $null }
    try {
        return (Get-Content -LiteralPath $backupJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Save-BackupState {
    param(
        [string]$VSCodePath,
        [string]$RSCodePath,
        [string]$CreatedAt,
        [System.Collections.Generic.List[string]]$RedirectedProgIds,
        [System.Collections.Generic.List[PSCustomObject]]$Entries
    )
    if (-not (Test-Path -LiteralPath $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    $stamp = if ($CreatedAt) { $CreatedAt } else { (Get-Date).ToString('o') }
    $payload = [PSCustomObject]@{
        Version           = 2
        CreatedAt         = $stamp
        VSCodePath        = $VSCodePath
        RSCodePath        = $RSCodePath
        RedirectedProgIds = @($RedirectedProgIds.ToArray())
        Entries           = @($Entries.ToArray())
    }
    $json    = $payload | ConvertTo-Json -Depth 6
    $tmpPath = "$backupJsonPath.tmp"
    [System.IO.File]::WriteAllText($tmpPath, $json, [System.Text.Encoding]::UTF8)
    Move-Item -LiteralPath $tmpPath -Destination $backupJsonPath -Force
}

function Add-BackupEntryIfMissing {
    param(
        [System.Collections.Generic.List[PSCustomObject]]$BackupList,
        [System.Collections.Generic.HashSet[string]]$BackupKeySet,
        [string]$SubKeyPath,
        [string]$ValueName
    )
    $id = "$SubKeyPath||$ValueName"
    if ($BackupKeySet.Contains($id)) { return }

    $current = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $SubKeyPath -ValueName $ValueName
    $entry = [PSCustomObject]@{
        SubKeyPath   = $SubKeyPath
        ValueName    = $ValueName
        KeyExisted   = [bool]$current.KeyExists
        ValueExisted = [bool]$current.ValueExists
        Value        = $current.Value
        Kind         = [string]$current.Kind
    }
    $BackupList.Add($entry)
    [void]$BackupKeySet.Add($id)
}

function Set-TrackedRegistryValue {
    param(
        [System.Collections.Generic.List[PSCustomObject]]$BackupList,
        [System.Collections.Generic.HashSet[string]]$BackupKeySet,
        [string]$SubKeyPath,
        [string]$ValueName,
        [object]$NewValue,
        [string]$Kind = 'String'
    )
    Add-BackupEntryIfMissing -BackupList $BackupList -BackupKeySet $BackupKeySet -SubKeyPath $SubKeyPath -ValueName $ValueName
    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $SubKeyPath -ValueName $ValueName -ValueData $NewValue -Kind $Kind
}

# -----------------------------------------------------------------------------
# 5. Code Editor & Explicit-Launch Audit
# -----------------------------------------------------------------------------
function Get-AllDiscoverableExtensions {
    $extSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($e in $coreCodeExtensions) { [void]$extSet.Add($e) }

    foreach ($root in @([Microsoft.Win32.Registry]::CurrentUser, [Microsoft.Win32.Registry]::LocalMachine)) {
        $classes = $root.OpenSubKey('Software\Classes', $false)
        if (-not $classes) { continue }
        try {
            foreach ($name in $classes.GetSubKeyNames()) {
                if ($name.StartsWith('.')) {
                    [void]$extSet.Add($name)
                } elseif ($name -like 'VSCode.*' -and $name -ne 'VSCode.code') {
                    [void]$extSet.Add('.' + $name.Substring(7))
                }
            }
        } finally {
            $classes.Close()
        }
    }

    $fe = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts', $false)
    if ($fe) {
        try {
            foreach ($name in $fe.GetSubKeyNames()) {
                if ($name.StartsWith('.')) { [void]$extSet.Add($name) }
            }
        } finally {
            $fe.Close()
        }
    }

    return @($extSet | Sort-Object)
}

function Get-CodeEditorDetectionReport {
    $backup = Get-BackupState
    $trackedRedirected = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    if ($backup -and $backup.RedirectedProgIds) {
        foreach ($rp in @($backup.RedirectedProgIds)) {
            if ($rp) { [void]$trackedRedirected.Add([string]$rp) }
        }
    }

    $allExts = Get-AllDiscoverableExtensions

    $coreAudit         = New-Object System.Collections.Generic.List[PSCustomObject]
    $coreCounts        = @{}
    $vsCodeDefaultExts = New-Object System.Collections.Generic.List[PSCustomObject]
    $rsCodeDefaultExts = New-Object System.Collections.Generic.List[PSCustomObject]
    $defaultProgIdSet  = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $pinnedAppCodeExts = New-Object System.Collections.Generic.List[string]
    $allExtCount       = 0
    $vsCodeAllCount    = 0
    $rsCodeAllCount    = 0

    foreach ($ext in $allExts) {
        $exe     = [WinShellHelper]::QueryAssoc($ext, 2)
        $progId  = [WinShellHelper]::QueryAssoc($ext, 20)
        $appName = [WinShellHelper]::QueryAssoc($ext, 4)
        $editor  = Resolve-EditorLabel -ExePath $exe -ProgId $progId -AppName $appName
        $isCore  = ($coreCodeExtensions -contains $ext)
        $isVsc   = ($editor -eq 'VS Code')
        $isRsc   = ($editor -eq 'RS Code')

        if ($isCore -or $isVsc -or $isRsc) {
            $allExtCount++
            if ($isVsc) { $vsCodeAllCount++ }
            if ($isRsc) { $rsCodeAllCount++ }
        }

        if ($isVsc) {
            $vsCodeDefaultExts.Add([PSCustomObject]@{ Ext = $ext; ProgId = $progId; Exe = $exe })
            if ($progId -ieq 'Applications\Code.exe') {
                $pinnedAppCodeExts.Add($ext)
            } elseif ($progId) {
                [void]$defaultProgIdSet.Add($progId)
            }
        } elseif ($isRsc) {
            $rsCodeDefaultExts.Add([PSCustomObject]@{ Ext = $ext; ProgId = $progId; Exe = $exe })
            if ($progId -and $trackedRedirected.Contains($progId)) {
                [void]$defaultProgIdSet.Add($progId)
            }
        }

        if ($isCore) {
            $coreAudit.Add([PSCustomObject]@{
                Ext    = $ext
                Editor = $editor
                ProgId = $progId
                Exe    = $exe
            })
            if (-not $coreCounts.ContainsKey($editor)) { $coreCounts[$editor] = 0 }
            $coreCounts[$editor]++
        }
    }

    # Include any already-redirected ProgIDs from backup for idempotency checks
    foreach ($rp in $trackedRedirected) {
        [void]$defaultProgIdSet.Add($rp)
    }

    # Check explicit VS Code launchers (must stay on Code.exe)
    $explicitMenusOnVSCode = 0
    $explicitMenusTotal    = 0
    foreach ($m in $explicitShellMenuSubKeys) {
        $cmdInfo = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath ($m.SubKey + '\command') -ValueName ''
        if ($cmdInfo.ValueExists) {
            $explicitMenusTotal++
            if (Test-IsVSCodeExePath ([string]$cmdInfo.Value)) { $explicitMenusOnVSCode++ }
        }
    }

    $appCodeCmd = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath 'Software\Classes\Applications\Code.exe\shell\open\command' -ValueName ''
    $appCodeIntact = ($appCodeCmd.ValueExists -and (Test-IsVSCodeExePath ([string]$appCodeCmd.Value)))

    $appPathCode = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath 'Software\Microsoft\Windows\CurrentVersion\App Paths\code.exe' -ValueName ''
    $appPathIntact = ($appPathCode.ValueExists -and (Test-IsVSCodeExePath ([string]$appPathCode.Value)))

    $protoCode = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath 'Software\Classes\vscode\shell\open\command' -ValueName ''
    $protoIntact = ($protoCode.ValueExists -and (Test-IsVSCodeExePath ([string]$protoCode.Value)))

    $assignedCore = $coreCounts.GetEnumerator() | Where-Object { $_.Key -ne '(Unassigned)' } | Sort-Object Value -Descending
    $primaryEditor = if ($assignedCore -and $assignedCore.Count -gt 0) { @($assignedCore)[0].Key } else { '(None Detected)' }

    $classification = if ($primaryEditor -eq 'VS Code') {
        'VSCode'
    } elseif ($primaryEditor -eq 'RS Code') {
        'RSCode'
    } else {
        'Other'
    }

    return [PSCustomObject]@{
        PrimaryEditor         = $primaryEditor
        Classification        = $classification
        CoreCounts            = $coreCounts
        CoreAudit             = $coreAudit
        VSCodeDefaultExts     = @($vsCodeDefaultExts)
        RSCodeDefaultExts     = @($rsCodeDefaultExts)
        VSCodeAllCount        = $vsCodeAllCount
        RSCodeAllCount        = $rsCodeAllCount
        OtherAllCount         = ($allExtCount - $vsCodeAllCount - $rsCodeAllCount)
        TargetDefaultProgIds  = @($defaultProgIdSet | Sort-Object)
        PinnedAppCodeExts     = @($pinnedAppCodeExts)
        ExplicitMenusOnVSCode = $explicitMenusOnVSCode
        ExplicitMenusTotal    = $explicitMenusTotal
        AppCodeIntact         = $appCodeIntact
        AppPathIntact         = $appPathIntact
        ProtoIntact           = $protoIntact
    }
}

# -----------------------------------------------------------------------------
# 6. Action 1: Replace Default (Double-Click) VS Code Opens With RS Code
# -----------------------------------------------------------------------------
function Invoke-ReplaceVSCodeDefaultWithRSCode {
    param(
        [string]$RSCodePath,
        [string]$VSCodePath,
        [PSCustomObject]$Report
    )

    if (-not $RSCodePath -or -not (Test-Path -LiteralPath $RSCodePath)) {
        Write-Host '[ERROR] RS Code (rscode.exe) was NOT found on this system.' -ForegroundColor Red
        Write-Host '        Expected path example: %LOCALAPPDATA%\Programs\RSCode\rscode.exe' -ForegroundColor Yellow
        Write-Host '        You can also pass a custom path as argument:' -ForegroundColor White
        Write-Host '          Win_Replace_VSCode_With_RSCode.bat "C:\path\to\rscode.exe"' -ForegroundColor Cyan
        return 1
    }

    Write-Host '[PROCESSING] Preparing backup & verifying RS Code capabilities (preserving explicit VS Code)...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    $existingBackup    = Get-BackupState
    $backupEntries     = New-Object System.Collections.Generic.List[PSCustomObject]
    $backupKeySet      = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $redirectedList    = New-Object System.Collections.Generic.List[string]
    $redirectedSet     = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $origCreatedAt     = $null

    if ($existingBackup) {
        $origCreatedAt = [string]$existingBackup.CreatedAt
        if ($existingBackup.VSCodePath -and -not $VSCodePath) {
            $VSCodePath = [string]$existingBackup.VSCodePath
        }
        foreach ($rp in @($existingBackup.RedirectedProgIds)) {
            if ($rp -and $redirectedSet.Add([string]$rp)) { $redirectedList.Add([string]$rp) }
        }
        foreach ($e in @($existingBackup.Entries)) {
            $backupEntries.Add($e)
            [void]$backupKeySet.Add("$($e.SubKeyPath)||$($e.ValueName)")
        }
        Write-Host ('[INFO]     Preserving existing original VS Code backup (' + $backupEntries.Count + ' entries).') -ForegroundColor Green
    } else {
        Write-Host ('[INFO]     Initializing reversible backup in: ' + $backupDir) -ForegroundColor Green
    }

    $grandReplaced = 0
    $grandSkipped  = 0
    $grandErrors   = 0

    # 6a. Ensure RS Code native app registration (App Paths, Applications\rscode.exe, rscode://)
    try {
        Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
            -SubKeyPath 'Software\Microsoft\Windows\CurrentVersion\App Paths\rscode.exe' -ValueName '' -NewValue $RSCodePath

        $rscodeAppKey = 'Software\Classes\Applications\rscode.exe'
        Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
            -SubKeyPath $rscodeAppKey -ValueName 'FriendlyAppName' -NewValue 'RSCode'
        Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
            -SubKeyPath "$rscodeAppKey\DefaultIcon" -ValueName '' -NewValue "$RSCodePath,0"
        Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
            -SubKeyPath "$rscodeAppKey\shell\open\command" -ValueName '' -NewValue "`"$RSCodePath`" `"%1`""

        foreach ($extObj in $Report.VSCodeDefaultExts) {
            Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
                -SubKeyPath "$rscodeAppKey\SupportedTypes" -ValueName $extObj.Ext -NewValue ''
        }

        $rscodeProto = 'Software\Classes\rscode'
        $protoCmd = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath "$rscodeProto\shell\open\command" -ValueName ''
        if (-not $protoCmd.ValueExists) {
            Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet -SubKeyPath $rscodeProto -ValueName '' -NewValue 'URL:rscode'
            Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet -SubKeyPath $rscodeProto -ValueName 'URL Protocol' -NewValue ''
            Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet -SubKeyPath "$rscodeProto\DefaultIcon" -ValueName '' -NewValue "$RSCodePath,0"
            Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet -SubKeyPath "$rscodeProto\shell\open\command" -ValueName '' -NewValue "`"$RSCodePath`" --open-url -- `"%1`""
        }

        Write-Host '[INFO]     RS Code application registration verified (explicit VS Code entries untouched).' -ForegroundColor Green
    } catch {
        Write-Host ('[ERROR]    RS Code registration failed: ' + $_.Exception.Message) -ForegroundColor Red
        $grandErrors++
    }

    Write-Host ''
    Write-Host '[PROCESSING] Redirecting ONLY active default (double-click) VS Code ProgIDs -> RS Code...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    # 6b. Redirect ONLY the ProgIDs actively used as double-click defaults for VS Code extensions
    foreach ($progId in $Report.TargetDefaultProgIds) {
        if ($progId -ieq 'Applications\Code.exe' -or $progId -ieq 'vscode') {
            continue
        }

        try {
            $baseSubKey = "Software\Classes\$progId"
            $cmdSubKey  = "$baseSubKey\shell\open\command"
            $openSubKey = "$baseSubKey\shell\open"
            $iconSubKey = "$baseSubKey\DefaultIcon"

            $targetCmd = "`"$RSCodePath`" `"%1`""

            $hkcuCmd = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $cmdSubKey -ValueName ''
            $effCmd  = if ($hkcuCmd.ValueExists) { $hkcuCmd } else { Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::LocalMachine) -SubKeyPath $cmdSubKey -ValueName '' }

            if (-not $effCmd.ValueExists) {
                Write-Host ("[SKIP]     $progId`t(no open command)") -ForegroundColor DarkGray
                $grandSkipped++
                continue
            }

            if (Test-IsRSCodeExePath ([string]$effCmd.Value)) {
                Write-Host ("[SKIP]     $progId`t(already opens in RS Code)") -ForegroundColor DarkGray
                if ($redirectedSet.Add($progId)) { $redirectedList.Add($progId) }
                $grandSkipped++
                continue
            }

            if (-not (Test-IsVSCodeExePath ([string]$effCmd.Value))) {
                Write-Host ("[SKIP]     $progId`t(points to non-VS Code binary)") -ForegroundColor DarkGray
                $grandSkipped++
                continue
            }

            Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
                -SubKeyPath $cmdSubKey -ValueName '' -NewValue $targetCmd

            $hkcuOpenIcon = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $openSubKey -ValueName 'Icon'
            if ($hkcuOpenIcon.ValueExists -and (Test-IsVSCodeExePath ([string]$hkcuOpenIcon.Value))) {
                Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
                    -SubKeyPath $openSubKey -ValueName 'Icon' -NewValue "`"$RSCodePath`""
            }

            $hkcuOpenDef = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $openSubKey -ValueName ''
            if ($hkcuOpenDef.ValueExists -and (Test-IsVSCodeExePath ([string]$hkcuOpenDef.Value))) {
                Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
                    -SubKeyPath $openSubKey -ValueName '' -NewValue "`"$RSCodePath`""
            }

            $hkcuDefIcon = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $iconSubKey -ValueName ''
            if ($hkcuDefIcon.ValueExists) {
                $iconVal = [string]$hkcuDefIcon.Value
                if ((Test-IsVSCodeExePath $iconVal) -or $iconVal -match '(?i)(?:\\|/)(code|default)\.ico(?:,\d+)?$') {
                    Set-TrackedRegistryValue -BackupList $backupEntries -BackupKeySet $backupKeySet `
                        -SubKeyPath $iconSubKey -ValueName '' -NewValue "$RSCodePath,0"
                }
            }

            if ($redirectedSet.Add($progId)) { $redirectedList.Add($progId) }

            Write-Host ("[REPLACED] $progId") -ForegroundColor Green
            Write-Host ("     -->   $targetCmd") -ForegroundColor Cyan
            $grandReplaced++
        } catch {
            Write-Host ("[ERROR]    $progId -- " + $_.Exception.Message) -ForegroundColor Red
            $grandErrors++
        }
    }

    # Warn if any extension is explicitly pinned via UserChoice = Applications\Code.exe
    if ($Report.PinnedAppCodeExts.Count -gt 0) {
        Write-Host ''
        Write-Host ('[WARNING]  The following extension(s) use UserChoice = Applications\Code.exe: ' + ($Report.PinnedAppCodeExts -join ', ')) -ForegroundColor Yellow
        Write-Host '           Applications\Code.exe was kept on VS Code so explicit "Open with -> Visual Studio Code" still works.' -ForegroundColor Yellow
        Write-Host '           Use Windows Settings > Default apps to set RSCode for those specific extension(s).' -ForegroundColor White
    }

    # Persist backup state atomically
    try {
        Save-BackupState -VSCodePath $VSCodePath -RSCodePath $RSCodePath -CreatedAt $origCreatedAt `
            -RedirectedProgIds $redirectedList -Entries $backupEntries
        Write-Host ''
        Write-Host ('[INFO]     Backup state saved (' + $backupEntries.Count + ' entries, ' + $redirectedList.Count + ' default ProgIDs) -> ' + $backupJsonPath) -ForegroundColor Green
    } catch {
        Write-Host ('[ERROR]    Could not save backup state: ' + $_.Exception.Message) -ForegroundColor Red
        $grandErrors++
    }

    try {
        [WinShellHelper]::FlushShellCache()
        Write-Host '[INFO]     Windows Explorer shell cache flushed successfully (SHChangeNotify).' -ForegroundColor Green
    } catch {}

    $postReport = Get-CodeEditorDetectionReport

    Write-Host ''
    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host ('[SUMMARY] Default ProgIDs Checked    : ' + $Report.TargetDefaultProgIds.Count) -ForegroundColor Green
    Write-Host ('[SUMMARY] Default ProgIDs Redirected : ' + $grandReplaced) -ForegroundColor Green
    Write-Host ('[SUMMARY] Already RS Code (Skipped)  : ' + $grandSkipped) -ForegroundColor Green
    Write-Host ('[SUMMARY] Explicit VS Code Preserved : Menus=' + $postReport.ExplicitMenusOnVSCode + '/' + $postReport.ExplicitMenusTotal + ' | OpenWith=' + $postReport.AppCodeIntact + ' | CLI=' + $postReport.AppPathIntact + ' | URI=' + $postReport.ProtoIntact) -ForegroundColor Cyan
    Write-Host ('[SUMMARY] Errors                     : ' + $grandErrors) -ForegroundColor $(if ($grandErrors -gt 0) { 'Yellow' } else { 'Green' })
    Write-Host ('[SUMMARY] Post-Check Double-Click    : ' + $postReport.PrimaryEditor + ' (' + $postReport.RSCodeAllCount + ' extensions -> RS Code, ' + $postReport.VSCodeAllCount + ' -> VS Code)') -ForegroundColor Green

    if ($postReport.VSCodeAllCount -eq 0 -and $grandErrors -eq 0) {
        Write-Host '[SUCCESS] Double-click defaults now open RS Code, while explicit VS Code launches stay on VS Code!' -ForegroundColor Green
    } elseif ($grandErrors -eq 0) {
        Write-Host '[SUCCESS] Replacement completed; check warnings above for any UserChoice-pinned extensions.' -ForegroundColor Yellow
    } else {
        Write-Host '[WARNING] Completed with errors. See details above.' -ForegroundColor Yellow
    }

    return $(if ($grandErrors -gt 0 -and $grandReplaced -eq 0) { 1 } else { 0 })
}

# -----------------------------------------------------------------------------
# 7. Action 2: Reverse / Restore VS Code Back to Original State
# -----------------------------------------------------------------------------
function Invoke-ReverseVSCodeRestoration {
    param(
        [string]$VSCodePath,
        [PSCustomObject]$Report
    )

    $backupState   = Get-BackupState
    $grandRestored = 0
    $grandSkipped  = 0
    $grandErrors   = 0

    Write-Host '[PROCESSING] Restoring original VS Code default associations...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    if ($backupState -and $backupState.Entries) {
        $entries = @($backupState.Entries)
        Write-Host ('[INFO]     Restoring from saved backup (' + $entries.Count + ' entries, created ' + $backupState.CreatedAt + ')...') -ForegroundColor Green

        for ($i = $entries.Count - 1; $i -ge 0; $i--) {
            $e = $entries[$i]
            try {
                if ($e.ValueExisted) {
                    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) `
                        -SubKeyPath $e.SubKeyPath -ValueName $e.ValueName -ValueData $e.Value -Kind $e.Kind
                } else {
                    Remove-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) `
                        -SubKeyPath $e.SubKeyPath -ValueName $e.ValueName
                    if (-not $e.KeyExisted) {
                        Remove-RegistrySubKeyIfEmpty -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $e.SubKeyPath
                    }
                }
                $grandRestored++
            } catch {
                Write-Host ("[ERROR]    $($e.SubKeyPath)\$($e.ValueName) -- " + $_.Exception.Message) -ForegroundColor Red
                $grandErrors++
            }
        }

        if ($grandErrors -eq 0 -and (Test-Path -LiteralPath $backupJsonPath)) {
            $archivedPath = Join-Path $backupDir ("backup_state.restored_" + (Get-Date).ToString('yyyyMMdd_HHmmss') + '.json')
            Move-Item -LiteralPath $backupJsonPath -Destination $archivedPath -Force
            Write-Host ('[RESTORED] All backed-up entries reverted; backup archived to ' + $archivedPath) -ForegroundColor Green
        }
    } else {
        if (-not $VSCodePath -or -not (Test-Path -LiteralPath $VSCodePath)) {
            Write-Host '[ERROR] No backup state found AND VS Code (Code.exe) could not be located on this system.' -ForegroundColor Red
            return 1
        }

        Write-Host ('[INFO]     No backup JSON found; performing smart restore using: ' + $VSCodePath) -ForegroundColor Yellow
        $vsCodeWin32Dir = Join-Path (Split-Path -Parent $VSCodePath) 'resources\app\resources\win32'
        if (-not (Test-Path -LiteralPath $vsCodeWin32Dir)) {
            $verDir = Get-ChildItem -LiteralPath (Split-Path -Parent $VSCodePath) -Directory -ErrorAction SilentlyContinue |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'resources\app\resources\win32') } |
                Select-Object -First 1
            if ($verDir) { $vsCodeWin32Dir = Join-Path $verDir.FullName 'resources\app\resources\win32' }
        }
        $defaultIco = if (Test-Path -LiteralPath (Join-Path $vsCodeWin32Dir 'default.ico')) { Join-Path $vsCodeWin32Dir 'default.ico' } else { "$VSCodePath,0" }
        $codeIco    = if (Test-Path -LiteralPath (Join-Path $vsCodeWin32Dir 'code.ico')) { Join-Path $vsCodeWin32Dir 'code.ico' } else { $defaultIco }

        foreach ($progId in $Report.TargetDefaultProgIds) {
            try {
                $baseSubKey = "Software\Classes\$progId"
                $cmdSubKey  = "$baseSubKey\shell\open\command"
                $openSubKey = "$baseSubKey\shell\open"
                $iconSubKey = "$baseSubKey\DefaultIcon"

                $cmdInfo = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $cmdSubKey -ValueName ''
                if (-not $cmdInfo.ValueExists -or -not (Test-IsRSCodeExePath ([string]$cmdInfo.Value))) {
                    $grandSkipped++
                    continue
                }

                $targetCmd = "`"$VSCodePath`" `"%1`""
                Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $cmdSubKey -ValueName '' -NewValue $targetCmd

                $openIcon = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $openSubKey -ValueName 'Icon'
                if ($openIcon.ValueExists -and (Test-IsRSCodeExePath ([string]$openIcon.Value))) {
                    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $openSubKey -ValueName 'Icon' -NewValue "`"$VSCodePath`""
                }

                $openDef = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $openSubKey -ValueName ''
                if ($openDef.ValueExists -and (Test-IsRSCodeExePath ([string]$openDef.Value))) {
                    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $openSubKey -ValueName '' -NewValue "`"$VSCodePath`""
                }

                $defIcon = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $iconSubKey -ValueName ''
                if ($defIcon.ValueExists -and (Test-IsRSCodeExePath ([string]$defIcon.Value))) {
                    $restoredIco = if ($progId -eq 'VSCode.code-workspace') { $codeIco } else { $defaultIco }
                    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $iconSubKey -ValueName '' -NewValue $restoredIco
                }

                Write-Host ("[RESTORED] $progId  -->  $targetCmd") -ForegroundColor Green
                $grandRestored++
            } catch {
                Write-Host ("[ERROR]    $progId -- " + $_.Exception.Message) -ForegroundColor Red
                $grandErrors++
            }
        }
    }

    try {
        [WinShellHelper]::FlushShellCache()
        Write-Host '[INFO]     Windows Explorer shell cache flushed successfully (SHChangeNotify).' -ForegroundColor Green
    } catch {}

    $postReport = Get-CodeEditorDetectionReport

    Write-Host ''
    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host ('[SUMMARY] Entries Restored         : ' + $grandRestored) -ForegroundColor Green
    Write-Host ('[SUMMARY] Unchanged / Skipped      : ' + $grandSkipped) -ForegroundColor Green
    Write-Host ('[SUMMARY] Errors                   : ' + $grandErrors) -ForegroundColor $(if ($grandErrors -gt 0) { 'Yellow' } else { 'Green' })
    Write-Host ('[SUMMARY] Post-Check Double-Click  : ' + $postReport.PrimaryEditor + ' (' + $postReport.VSCodeAllCount + ' extensions -> VS Code, ' + $postReport.RSCodeAllCount + ' -> RS Code)') -ForegroundColor Green

    if ($grandErrors -eq 0) {
        Write-Host '[SUCCESS] Reversal complete! VS Code default associations have been restored.' -ForegroundColor Green
    } else {
        Write-Host '[ERROR]   Some entries encountered errors during restoration. See details above.' -ForegroundColor Red
    }

    return $(if ($grandErrors -gt 0 -and $grandRestored -eq 0) { 1 } else { 0 })
}

# -----------------------------------------------------------------------------
# 8. Action 3: Detailed Audit View
# -----------------------------------------------------------------------------
function Show-DetailedAudit {
    param([PSCustomObject]$Report)

    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host '                          DETAILED CODE EDITOR & ASSOCIATION AUDIT' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host ''

    Write-Host '[INFO] Core Code Extensions Breakdown (Double-Click Default):' -ForegroundColor White
    foreach ($kv in ($Report.CoreCounts.GetEnumerator() | Sort-Object Value -Descending)) {
        $color = if ($kv.Key -eq 'VS Code') { 'Yellow' } elseif ($kv.Key -eq 'RS Code') { 'Green' } else { 'Gray' }
        Write-Host ("         - {0,-20} : {1}" -f $kv.Key, $kv.Value) -ForegroundColor $color
    }

    Write-Host ''
    Write-Host '[INFO] Core Extension Associations (Double-Click Resolution):' -ForegroundColor White
    foreach ($row in $Report.CoreAudit) {
        $color = if ($row.Editor -eq 'VS Code') { 'Yellow' } elseif ($row.Editor -eq 'RS Code') { 'Green' } else { 'DarkGray' }
        Write-Host ("         {0,-16} -> {1,-18} [{2}]" -f $row.Ext, $row.Editor, $row.ProgId) -ForegroundColor $color
    }

    Write-Host ''
    Write-Host '[INFO] Explicit VS Code Entry Points (Preserved for Intentional Open):' -ForegroundColor Cyan
    Write-Host ('         Explorer "Open with Code" Menus : ' + $Report.ExplicitMenusOnVSCode + ' / ' + $Report.ExplicitMenusTotal + ' -> Code.exe') -ForegroundColor $(if ($Report.ExplicitMenusOnVSCode -eq $Report.ExplicitMenusTotal) { 'Green' } else { 'Yellow' })
    Write-Host ('         Open With (Applications\Code.exe): ' + $(if ($Report.AppCodeIntact) { 'Intact (Code.exe)' } else { 'Modified / Missing' })) -ForegroundColor $(if ($Report.AppCodeIntact) { 'Green' } else { 'Yellow' })
    Write-Host ('         App Paths\code.exe               : ' + $(if ($Report.AppPathIntact) { 'Intact (Code.exe)' } else { 'Modified / Missing' })) -ForegroundColor $(if ($Report.AppPathIntact) { 'Green' } else { 'Yellow' })
    Write-Host ('         vscode:// URL Protocol           : ' + $(if ($Report.ProtoIntact)   { 'Intact (Code.exe)' } else { 'Modified / Missing' })) -ForegroundColor $(if ($Report.ProtoIntact)   { 'Green' } else { 'Yellow' })
}

# -----------------------------------------------------------------------------
# 9. Main Detection & Interactive Flow
# -----------------------------------------------------------------------------
$backupState      = Get-BackupState
$backupVSCodePath = if ($backupState -and $backupState.VSCodePath) { [string]$backupState.VSCodePath } else { $null }

$rscodePath = Find-RSCodeExecutable -ScriptArgs $args
$vscodePath = Find-VSCodeExecutable -BackupCodePath $backupVSCodePath
$report     = Get-CodeEditorDetectionReport

Write-Host ('[INFO] Working Directory : ' + (Get-Location).Path) -ForegroundColor White
if ($rscodePath) {
    Write-Host ('[INFO] RS Code Binary    : ' + $rscodePath) -ForegroundColor Green
} else {
    Write-Host '[INFO] RS Code Binary    : NOT FOUND (Install RS Code or pass rscode.exe path as argument)' -ForegroundColor Red
}

if ($vscodePath) {
    Write-Host ('[INFO] VS Code Binary    : ' + $vscodePath) -ForegroundColor White
} else {
    Write-Host '[INFO] VS Code Binary    : Not detected on disk' -ForegroundColor DarkGray
}

$defaultColor = switch ($report.Classification) {
    'VSCode' { 'Yellow' }
    'RSCode' { 'Green' }
    default  { 'Cyan' }
}
$defaultTag = switch ($report.Classification) {
    'VSCode' { 'Microsoft Visual Studio Code (VS Code)' }
    'RSCode' { 'RS Code (Rust VS Code Client)' }
    default  { $report.PrimaryEditor + ' (Other than VS Code)' }
}

Write-Host ('[INFO] Default Editor    : ' + $defaultTag) -ForegroundColor $defaultColor
Write-Host ('[INFO] Double-Click Exts : ' + $report.VSCodeAllCount + ' -> VS Code | ' + $report.RSCodeAllCount + ' -> RS Code | ' + $report.OtherAllCount + ' -> Other/Unassigned') -ForegroundColor White
Write-Host ('[INFO] Explicit VS Code  : "Open with Code"=' + $report.ExplicitMenusOnVSCode + '/' + $report.ExplicitMenusTotal + ' | OpenWith=' + $report.AppCodeIntact + ' | CLI=' + $report.AppPathIntact + ' | URI=' + $report.ProtoIntact) -ForegroundColor Cyan
if ($backupState) {
    Write-Host ('[INFO] Reversal Backup   : AVAILABLE (' + @($backupState.Entries).Count + ' entries saved on ' + $backupState.CreatedAt + ')') -ForegroundColor Green
} else {
    Write-Host '[INFO] Reversal Backup   : Not created yet (will be saved automatically before any Replace)' -ForegroundColor Gray
}
Write-Host '[INFO] Safety            : HKCU-only (no system/user files touched); Y/N gate + full auto-backup -> Reverse anytime' -ForegroundColor Green
Write-Host ''

# Parse optional CLI arguments (--replace / --reverse / --audit / -y)
$selectedAction = $null
$forceMode      = $false

if ($args -and $args.Count -gt 0) {
    foreach ($a in $args) {
        if (-not $a) { continue }
        $clean = $a.ToLowerInvariant().Trim('-', '/')
        if ($clean -in @('replace', 'switch', 'rscode', '1')) {
            $selectedAction = '1'
        } elseif ($clean -in @('reverse', 'restore', 'revert', 'undo', 'vscode', '2')) {
            $selectedAction = '2'
        } elseif ($clean -in @('audit', 'status', 'detect', '3')) {
            $selectedAction = '3'
        } elseif ($clean -in @('y', 'yes', 'force', 'quiet')) {
            $forceMode = $true
        }
    }
}

# Interactive Adaptive Menu
if (-not $selectedAction) {
    Write-Host $dividerHeavy -ForegroundColor Gray
    if ($report.Classification -eq 'VSCode') {
        Write-Host '  [DETECTED] Your current default code editor is VS Code.' -ForegroundColor Yellow
        Write-Host '  Select an action:' -ForegroundColor White
        Write-Host '    [1] Replace VS Code Default Open (Double-Click) With RS Code (Keep Explicit VS Code)' -ForegroundColor Cyan
        Write-Host '    [2] Reverse / Restore VS Code Back to Original State' -ForegroundColor Cyan
        Write-Host '    [3] Detailed Detection Audit (Inspect defaults & explicit VS Code launchers)' -ForegroundColor White
        Write-Host '    [4] Exit' -ForegroundColor Gray
    } elseif ($report.Classification -eq 'RSCode') {
        Write-Host '  [DETECTED] Your current default code editor is RS Code (explicit VS Code opens preserved).' -ForegroundColor Green
        Write-Host '  Select an action:' -ForegroundColor White
        Write-Host '    [1] Re-apply / Sync Default Open (Double-Click) -> RS Code (Idempotent)' -ForegroundColor Cyan
        Write-Host '    [2] Reverse / Restore VS Code Back to Original State' -ForegroundColor Cyan
        Write-Host '    [3] Detailed Detection Audit (Inspect defaults & explicit VS Code launchers)' -ForegroundColor White
        Write-Host '    [4] Exit' -ForegroundColor Gray
    } else {
        Write-Host ('  [DETECTED] Your primary default code editor is "' + $report.PrimaryEditor + '" (not VS Code).') -ForegroundColor Cyan
        if ($report.VSCodeAllCount -gt 0) {
            Write-Host ('             Note: VS Code is still the double-click default for ' + $report.VSCodeAllCount + ' extension(s).') -ForegroundColor Yellow
        }
        Write-Host '  VS Code Specific Options:' -ForegroundColor White
        Write-Host '    [1] [VS Code Specific] Replace VS Code Default Open (Double-Click) With RS Code' -ForegroundColor Cyan
        Write-Host '    [2] [VS Code Specific] Reverse / Restore VS Code Back to Original State' -ForegroundColor Cyan
        Write-Host '    [3] Detailed Detection Audit (Inspect defaults & explicit VS Code launchers)' -ForegroundColor White
        Write-Host '    [4] Exit' -ForegroundColor Gray
    }
    Write-Host $dividerHeavy -ForegroundColor Gray
    Write-Host ''

    $rawChoice = (Read-Host -Prompt 'Enter choice (1, 2, 3, or 4)').Trim()
    if ($rawChoice -in @('1', '2', '3')) {
        $selectedAction = $rawChoice
    } else {
        Write-Host ''
        Write-Host '[CANCELLED] No files or registry keys were modified. Exiting safely.' -ForegroundColor Yellow
        exit 0
    }
}

Write-Host ''
if ($selectedAction -eq '3') {
    Show-DetailedAudit -Report $report
    exit 0
} elseif ($selectedAction -eq '1') {
    if (-not $forceMode) {
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ' WARNING: This will redirect ONLY VS Code''s active DEFAULT (double-click) ProgIDs' -ForegroundColor Yellow
        Write-Host '          to RS Code. Explicit VS Code launches ("Open with Code", "Open with -> VS Code",' -ForegroundColor Yellow
        Write-Host '          code CLI, and vscode://) will stay intact on VS Code.' -ForegroundColor Yellow
        Write-Host '          A full backup is saved automatically so you can reverse anytime.' -ForegroundColor Yellow
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ''
        $confirm = (Read-Host -Prompt 'Type Y and press Enter to proceed, or N to cancel').Trim()
        if ($confirm -notmatch '^(?i:y|yes)$') {
            Write-Host ''
            Write-Host '[CANCELLED] Replacement cancelled by user. No registry entries were modified. Exiting safely.' -ForegroundColor Yellow
            exit 0
        }
        Write-Host ''
    }
    $exitCode = Invoke-ReplaceVSCodeDefaultWithRSCode -RSCodePath $rscodePath -VSCodePath $vscodePath -Report $report
    exit $exitCode
} elseif ($selectedAction -eq '2') {
    if (-not $forceMode) {
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ' WARNING: This will REVERSE the RS Code default redirect and restore VS Code' -ForegroundColor Yellow
        Write-Host '          associations in HKCU Registry back to their original state.' -ForegroundColor Yellow
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ''
        $confirm = (Read-Host -Prompt 'Type Y and press Enter to proceed, or N to cancel').Trim()
        if ($confirm -notmatch '^(?i:y|yes)$') {
            Write-Host ''
            Write-Host '[CANCELLED] Restoration cancelled by user. No registry entries were modified. Exiting safely.' -ForegroundColor Yellow
            exit 0
        }
        Write-Host ''
    }
    $exitCode = Invoke-ReverseVSCodeRestoration -VSCodePath $vscodePath -Report $report
    exit $exitCode
}
