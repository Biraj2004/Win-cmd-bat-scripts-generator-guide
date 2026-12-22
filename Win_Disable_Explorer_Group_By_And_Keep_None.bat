<# :
@echo off
setlocal EnableDelayedExpansion
title Disable Explorer Group By ^& Keep None - by Biraj2004
cd /d "%~dp0"

:: =======================================================================================================
:: GitHub      : https://github.com/Biraj2004
:: Developer   : Biraj
:: Description : Permanently sets Windows Explorer & Open/Save File Dialog "Group By" to "(None)"
::                across all folder templates (including Downloads, Home, Libraries, and Search Results)
::                and optionally installs a zero-CPU persistent native guard to memorize and enforce
::                Group By = None until you explicitly revert it.
::                - Overrides all HKLM FolderTypes TopViews containing GroupBy in HKCU\...\FolderTypes
::                  (setting GroupBy="" while preserving sort order, columns, and view layouts).
::                - Raises Shell BagMRU Size from the 5,000 default to 25,000 in both Desktop Explorer
::                  and Open/Save File Selection Dialog (ComDlg) hives so folder views are not evicted.
::                - Normalizes all existing grouped Shell Bags and sets AllFolders\Shell defaults to
::                  GroupView=0 across Desktop Explorer and File Selection Dialogs.
::                - Optional Persistent Guard (GroupByNoneGuard.exe): tiny zero-window WinExe using OS
::                  RegNotifyChangeKeyValue events (0% idle CPU) to stop Windows from ever re-enabling
::                  grouping in Explorer or File Selection Dialogs.
::                - Full Safety Gate & 100% Reversal: backs up original registry state before changes
::                  and cleanly stops/removes the guard and restores original Windows grouping on Revert.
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
$Host.UI.RawUI.WindowTitle = 'Disable Explorer Group By & Keep None - by Biraj2004'

$dividerHeavy = '=' * 103
$dividerLight = '-' * 103

# -----------------------------------------------------------------------------
# 1. Visual Header
# -----------------------------------------------------------------------------
Write-Host $dividerHeavy -ForegroundColor Cyan
Write-Host '                 DISABLE WINDOWS EXPLORER GROUP BY & KEEP NONE (ALL CASES)' -ForegroundColor Cyan
Write-Host '                                   Developed by : Biraj' -ForegroundColor Gray
Write-Host '                                   GitHub       : https://github.com/Biraj2004' -ForegroundColor Gray
Write-Host $dividerHeavy -ForegroundColor Cyan
Write-Host ''

# -----------------------------------------------------------------------------
# 2. Constants & Win32 Interop
# -----------------------------------------------------------------------------
$appDir         = Join-Path $env:LOCALAPPDATA 'Biraj2004\ExplorerGroupByNone'
$guardExePath   = Join-Path $appDir 'GroupByNoneGuard.exe'
$backupJsonPath = Join-Path $appDir 'backup_state.json'
$runRegSubKey   = 'Software\Microsoft\Windows\CurrentVersion\Run'
$runValueName   = 'Biraj2004_ExplorerGroupByNoneGuard'

$desktopShellRoot = 'Software\Classes\Local Settings\Software\Microsoft\Windows\Shell'
$dialogShellRoot  = 'Software\Microsoft\Windows\Shell'
$desktopBagsRoot  = "$desktopShellRoot\Bags"
$dialogBagsRoot   = "$dialogShellRoot\Bags"
$hkcuFolderTypes  = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FolderTypes'
$hklmFolderTypes  = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FolderTypes'
$emptyGuid        = '{00000000-0000-0000-0000-000000000000}'
$targetBagMruSize = 25000

$shellNotifySrc = @'
using System;
using System.Runtime.InteropServices;

public static class ExplorerShellNotify {
    [DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

    public static void Flush() {
        SHChangeNotify(0x08000000, 0x1000, IntPtr.Zero, IntPtr.Zero);
    }
}
'@
Add-Type -TypeDefinition $shellNotifySrc -ErrorAction Stop

# -----------------------------------------------------------------------------
# 3. Registry Helpers
# -----------------------------------------------------------------------------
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

function Remove-RegistrySubKeyTreeSafe {
    param(
        [Microsoft.Win32.RegistryKey]$RootKey,
        [string]$SubKeyPath
    )
    $parentPath = [System.IO.Path]::GetDirectoryName($SubKeyPath)
    $leafName   = [System.IO.Path]::GetFileName($SubKeyPath)
    if (-not $parentPath -or -not $leafName) { return }
    $pk = $RootKey.OpenSubKey($parentPath, $true)
    if ($pk) {
        try { $pk.DeleteSubKeyTree($leafName, $false) } finally { $pk.Close() }
    }
}

function Remove-RegistrySubKeyIfEmpty {
    param(
        [Microsoft.Win32.RegistryKey]$RootKey,
        [string]$SubKeyPath
    )
    $k = $RootKey.OpenSubKey($SubKeyPath, $false)
    if (-not $k) { return }
    $empty = ($k.SubKeyCount -eq 0 -and $k.ValueCount -eq 0)
    $k.Close()
    if ($empty) {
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

function Copy-RegistryTreeToHKCU {
    param(
        [Microsoft.Win32.RegistryKey]$SourceKey,
        [string]$DestSubKeyPath
    )
    $destKey = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($DestSubKeyPath, $true)
    try {
        foreach ($vn in $SourceKey.GetValueNames()) {
            $val  = $SourceKey.GetValue($vn, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $kind = $SourceKey.GetValueKind($vn)
            $destKey.SetValue($vn, $val, $kind)
        }
    } finally {
        $destKey.Close()
    }
    foreach ($sn in $SourceKey.GetSubKeyNames()) {
        $childSrc = $SourceKey.OpenSubKey($sn, $false)
        try {
            Copy-RegistryTreeToHKCU -SourceKey $childSrc -DestSubKeyPath "$DestSubKeyPath\$sn"
        } finally {
            $childSrc.Close()
        }
    }
}

# -----------------------------------------------------------------------------
# 4. Diagnostic & Audit Engine
# -----------------------------------------------------------------------------
function Get-FolderTypesWithGroupByInHKLM {
    $results = New-Object System.Collections.Generic.List[PSCustomObject]
    $lmFt = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($hklmFolderTypes, $false)
    if (-not $lmFt) { return $results }
    try {
        foreach ($guid in $lmFt.GetSubKeyNames()) {
            $ftKey = $lmFt.OpenSubKey($guid, $false)
            if (-not $ftKey) { continue }
            try {
                $canon = [string]$ftKey.GetValue('CanonicalName', $guid)
                $tvRoot = $ftKey.OpenSubKey('TopViews', $false)
                if (-not $tvRoot) { continue }
                try {
                    $hasGroupBy = $false
                    $viewIds = New-Object System.Collections.Generic.List[string]
                    foreach ($vid in $tvRoot.GetSubKeyNames()) {
                        $vk = $tvRoot.OpenSubKey($vid, $false)
                        if (-not $vk) { continue }
                        try {
                            $gb = $vk.GetValue('GroupBy', $null)
                            if (-not [string]::IsNullOrWhiteSpace([string]$gb)) {
                                $hasGroupBy = $true
                                $viewIds.Add($vid)
                            }
                        } finally {
                            $vk.Close()
                        }
                    }
                    if ($hasGroupBy) {
                        $results.Add([PSCustomObject]@{
                            Guid          = $guid
                            CanonicalName = $canon
                            ViewIds       = @($viewIds.ToArray())
                        })
                    }
                } finally {
                    $tvRoot.Close()
                }
            } finally {
                $ftKey.Close()
            }
        }
    } finally {
        $lmFt.Close()
    }
    return $results
}

function Get-GroupedBagsList {
    param([string]$BagsRootSubKey)
    $list = New-Object System.Collections.Generic.List[PSCustomObject]
    $rk = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($BagsRootSubKey, $false)
    if (-not $rk) { return $list }
    try {
        foreach ($bagId in $rk.GetSubKeyNames()) {
            $sh = $rk.OpenSubKey("$bagId\Shell", $false)
            if (-not $sh) { continue }
            try {
                foreach ($ftGuid in $sh.GetSubKeyNames()) {
                    $ftk = $sh.OpenSubKey($ftGuid, $false)
                    if (-not $ftk) { continue }
                    try {
                        $gv   = $ftk.GetValue('GroupView', $null)
                        $fmt  = $ftk.GetValue('GroupByKey:FMTID', $null)
                        $pidv = $ftk.GetValue('GroupByKey:PID', $null)

                        $isGrouped = $false
                        if ($null -ne $gv -and ([int]$gv -ne 0)) { $isGrouped = $true }
                        if ($null -ne $fmt -and -not [string]::IsNullOrWhiteSpace([string]$fmt) -and ([string]$fmt -ine $emptyGuid)) { $isGrouped = $true }
                        if ($null -ne $pidv -and ([int]$pidv -ne 0)) { $isGrouped = $true }

                        if ($isGrouped) {
                            $list.Add([PSCustomObject]@{
                                SubKeyPath = "$BagsRootSubKey\$bagId\Shell\$ftGuid"
                                BagId      = $bagId
                                FolderType = $ftGuid
                                GroupView  = $gv
                                Fmtid      = $fmt
                                Pid        = $pidv
                            })
                        }
                    } finally {
                        $ftk.Close()
                    }
                }
            } finally {
                $sh.Close()
            }
        }
    } finally {
        $rk.Close()
    }
    return $list
}

function Get-ExplorerGroupByAudit {
    $hklmGroupedFts = Get-FolderTypesWithGroupByInHKLM
    $overriddenCount = 0
    $pendingFtList = New-Object System.Collections.Generic.List[PSCustomObject]

    foreach ($ft in $hklmGroupedFts) {
        $allOverridden = $true
        foreach ($vid in $ft.ViewIds) {
            $cuInfo = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) `
                -SubKeyPath "$hkcuFolderTypes\$($ft.Guid)\TopViews\$vid" -ValueName 'GroupBy'
            if (-not ($cuInfo.ValueExists -and [string]::IsNullOrEmpty([string]$cuInfo.Value))) {
                $allOverridden = $false
            }
        }
        if ($allOverridden) {
            $overriddenCount++
        } else {
            $pendingFtList.Add($ft)
        }
    }

    $desktopBagCount = 0
    $dbk = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($desktopBagsRoot, $false)
    if ($dbk) { $desktopBagCount = $dbk.SubKeyCount; $dbk.Close() }

    $dialogBagCount = 0
    $cbk = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($dialogBagsRoot, $false)
    if ($cbk) { $dialogBagCount = $cbk.SubKeyCount; $cbk.Close() }

    $desktopMruInfo = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $desktopShellRoot -ValueName 'BagMRU Size'
    $dialogMruInfo  = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $dialogShellRoot  -ValueName 'BagMRU Size'

    $desktopLimit = if ($desktopMruInfo.ValueExists) { [int]$desktopMruInfo.Value } else { 5000 }
    $dialogLimit  = if ($dialogMruInfo.ValueExists)  { [int]$dialogMruInfo.Value }  else { 5000 }

    $desktopAllFolders = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath "$desktopBagsRoot\AllFolders\Shell" -ValueName 'GroupView'
    $dialogAllFolders  = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath "$dialogBagsRoot\AllFolders\Shell"  -ValueName 'GroupView'

    $groupedDesktopBags = @(Get-GroupedBagsList -BagsRootSubKey $desktopBagsRoot)
    $groupedDialogBags  = @(Get-GroupedBagsList -BagsRootSubKey $dialogBagsRoot)

    $guardProcs      = @(Get-Process -Name 'GroupByNoneGuard' -ErrorAction SilentlyContinue)
    $runEntry        = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $runRegSubKey -ValueName $runValueName
    $guardRegistered = ($runEntry.ValueExists -and (Test-Path -LiteralPath $guardExePath))

    return [PSCustomObject]@{
        HklmGroupedFolderTypes = @($hklmGroupedFts)
        OverriddenFtCount      = $overriddenCount
        PendingFtList          = @($pendingFtList)
        DesktopBagCount        = $desktopBagCount
        DialogBagCount         = $dialogBagCount
        DesktopMruLimit        = $desktopLimit
        DialogMruLimit         = $dialogLimit
        DesktopMruExplicit     = $desktopMruInfo.ValueExists
        DialogMruExplicit      = $dialogMruInfo.ValueExists
        DesktopAllFoldersSet   = ($desktopAllFolders.ValueExists -and [int]$desktopAllFolders.Value -eq 0)
        DialogAllFoldersSet    = ($dialogAllFolders.ValueExists -and [int]$dialogAllFolders.Value -eq 0)
        GroupedDesktopBags     = @($groupedDesktopBags)
        GroupedDialogBags      = @($groupedDialogBags)
        GuardRunningCount      = $guardProcs.Count
        GuardRegistered        = $guardRegistered
        GuardExeExists         = (Test-Path -LiteralPath $guardExePath)
        BackupExists           = (Test-Path -LiteralPath $backupJsonPath)
    }
}

# -----------------------------------------------------------------------------
# 5. Native Persistent Guard Compiler (Zero-Window, Zero-Idle-CPU WinExe)
# -----------------------------------------------------------------------------
function Build-GroupByNoneGuardBinary {
    param([string]$DestinationPath)

    $parentDir = [System.IO.Path]::GetDirectoryName($DestinationPath)
    if (-not (Test-Path -LiteralPath $parentDir)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }

    $csharpSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

public static class Program {
    private const string MutexName = @"Local\Biraj2004_ExplorerGroupByNoneGuard_Mutex";
    private const string EmptyGuid = "{00000000-0000-0000-0000-000000000000}";

    private const uint REG_NOTIFY_CHANGE_NAME     = 0x00000001;
    private const uint REG_NOTIFY_CHANGE_LAST_SET = 0x00000004;

    [DllImport("advapi32.dll", SetLastError = false)]
    private static extern int RegNotifyChangeKeyValue(
        SafeRegistryHandle hKey,
        bool bWatchSubtree,
        uint dwNotifyFilter,
        SafeWaitHandle hEvent,
        bool fAsynchronous
    );

    private static readonly string[] BagRoots = new string[] {
        @"Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags",
        @"Software\Microsoft\Windows\Shell\Bags"
    };

    private const string FolderTypesRoot = @"Software\Microsoft\Windows\CurrentVersion\Explorer\FolderTypes";

    [STAThread]
    public static int Main(string[] args) {
        bool runOnce = false;
        foreach (string a in args) {
            if (string.Equals(a, "--once", StringComparison.OrdinalIgnoreCase)) {
                runOnce = true;
            }
        }

        if (runOnce) {
            EnforceAll();
            return 0;
        }

        bool createdNew;
        using (Mutex mutex = new Mutex(true, MutexName, out createdNew)) {
            if (!createdNew) {
                return 0;
            }

            EnforceAll();

            while (true) {
                List<RegistryKey> openKeys = new List<RegistryKey>();
                List<AutoResetEvent> events = new List<AutoResetEvent>();

                try {
                    foreach (string root in BagRoots) {
                        RegistryKey k = Registry.CurrentUser.CreateSubKey(root, false);
                        if (k != null) {
                            AutoResetEvent ev = new AutoResetEvent(false);
                            int rc = RegNotifyChangeKeyValue(
                                k.Handle,
                                true,
                                REG_NOTIFY_CHANGE_NAME | REG_NOTIFY_CHANGE_LAST_SET,
                                ev.SafeWaitHandle,
                                true
                            );
                            if (rc == 0) {
                                openKeys.Add(k);
                                events.Add(ev);
                            } else {
                                ev.Dispose();
                                k.Close();
                            }
                        }
                    }

                    RegistryKey ftKey = Registry.CurrentUser.OpenSubKey(FolderTypesRoot, false);
                    if (ftKey != null) {
                        AutoResetEvent evFt = new AutoResetEvent(false);
                        int rcFt = RegNotifyChangeKeyValue(
                            ftKey.Handle,
                            true,
                            REG_NOTIFY_CHANGE_NAME | REG_NOTIFY_CHANGE_LAST_SET,
                            evFt.SafeWaitHandle,
                            true
                        );
                        if (rcFt == 0) {
                            openKeys.Add(ftKey);
                            events.Add(evFt);
                        } else {
                            evFt.Dispose();
                            ftKey.Close();
                        }
                    }

                    if (events.Count == 0) {
                        Thread.Sleep(5000);
                        continue;
                    }

                    WaitHandle[] waitHandles = events.ToArray();
                    // Blocks in kernel at 0% CPU until Explorer or a File Dialog writes to Bags or FolderTypes
                    WaitHandle.WaitAny(waitHandles, 60000);
                    Thread.Sleep(250);
                } catch {
                    Thread.Sleep(2000);
                } finally {
                    foreach (AutoResetEvent ev in events) {
                        try { ev.Dispose(); } catch {}
                    }
                    foreach (RegistryKey k in openKeys) {
                        try { k.Close(); } catch {}
                    }
                }

                // Enforce BEFORE re-arming RegNotifyChangeKeyValue so our own writes never trigger a loop
                EnforceAll();
            }
        }
    }

    private static void EnforceAll() {
        foreach (string bagRoot in BagRoots) {
            try {
                EnforceBagsRoot(bagRoot);
            } catch {}
        }
        try {
            EnforceFolderTypes();
        } catch {}
    }

    private static void EnforceBagsRoot(string bagRoot) {
        using (RegistryKey root = Registry.CurrentUser.OpenSubKey(bagRoot, false)) {
            if (root == null) return;
            string[] bagNames = root.GetSubKeyNames();
            foreach (string bagId in bagNames) {
                using (RegistryKey shellKey = root.OpenSubKey(bagId + @"\Shell", false)) {
                    if (shellKey == null) continue;

                    // AllFolders\Shell itself stores GroupView directly
                    if (string.Equals(bagId, "AllFolders", StringComparison.OrdinalIgnoreCase)) {
                        EnforceBagEntry(bagRoot + @"\AllFolders\Shell");
                    }

                    foreach (string ftGuid in shellKey.GetSubKeyNames()) {
                        EnforceBagEntry(bagRoot + @"\" + bagId + @"\Shell\" + ftGuid);
                    }
                }
            }
        }
    }

    private static void EnforceBagEntry(string subKeyPath) {
        using (RegistryKey k = Registry.CurrentUser.OpenSubKey(subKeyPath, false)) {
            if (k == null) return;

            object gvObj  = k.GetValue("GroupView", null);
            object fmtObj = k.GetValue("GroupByKey:FMTID", null);
            object pidObj = k.GetValue("GroupByKey:PID", null);

            bool needsFix = false;
            if (gvObj != null && Convert.ToInt32(gvObj) != 0) needsFix = true;
            if (fmtObj != null) {
                string fmtStr = fmtObj.ToString();
                if (!string.IsNullOrEmpty(fmtStr) && !string.Equals(fmtStr, EmptyGuid, StringComparison.OrdinalIgnoreCase)) {
                    needsFix = true;
                }
            }
            if (pidObj != null && Convert.ToInt32(pidObj) != 0) needsFix = true;

            if (!needsFix) return;
        }

        using (RegistryKey wk = Registry.CurrentUser.OpenSubKey(subKeyPath, true)) {
            if (wk == null) return;
            wk.SetValue("GroupView", 0, RegistryValueKind.DWord);
            wk.SetValue("GroupByKey:FMTID", EmptyGuid, RegistryValueKind.String);
            wk.SetValue("GroupByKey:PID", 0, RegistryValueKind.DWord);
            wk.SetValue("GroupByDirection", 1, RegistryValueKind.DWord);
        }
    }

    private static void EnforceFolderTypes() {
        using (RegistryKey ftRoot = Registry.CurrentUser.OpenSubKey(FolderTypesRoot, false)) {
            if (ftRoot == null) return;
            foreach (string guid in ftRoot.GetSubKeyNames()) {
                using (RegistryKey tvRoot = ftRoot.OpenSubKey(guid + @"\TopViews", false)) {
                    if (tvRoot == null) continue;
                    foreach (string vid in tvRoot.GetSubKeyNames()) {
                        string viewPath = FolderTypesRoot + @"\" + guid + @"\TopViews\" + vid;
                        using (RegistryKey vk = Registry.CurrentUser.OpenSubKey(viewPath, false)) {
                            if (vk == null) continue;
                            object gb = vk.GetValue("GroupBy", null);
                            if (gb != null && !string.IsNullOrEmpty(gb.ToString())) {
                                using (RegistryKey wvk = Registry.CurrentUser.OpenSubKey(viewPath, true)) {
                                    if (wvk != null) {
                                        wvk.SetValue("GroupBy", "", RegistryValueKind.String);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
'@

    $params = New-Object System.CodeDom.Compiler.CompilerParameters
    $params.GenerateExecutable = $true
    $params.OutputAssembly     = $DestinationPath
    $params.CompilerOptions    = '/target:winexe /optimize'
    $params.ReferencedAssemblies.Add('System.dll') | Out-Null

    $provider      = New-Object Microsoft.CSharp.CSharpCodeProvider
    $compileResult = $provider.CompileAssemblyFromSource($params, $csharpSource)
    if ($compileResult.Errors.Count -gt 0) {
        $firstErr = $compileResult.Errors[0].ErrorText
        throw "Failed to compile GroupByNoneGuard binary: $firstErr"
    }
}

# -----------------------------------------------------------------------------
# 6. Backup Management Helpers (Idempotent & 100% Reversible)
# -----------------------------------------------------------------------------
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
        [bool]$FolderTypesRootExisted,
        [string]$CreatedAt,
        [System.Collections.Generic.List[string]]$CreatedFolderTypeGuids,
        [System.Collections.Generic.List[PSCustomObject]]$TrackedValues
    )
    if (-not (Test-Path -LiteralPath $appDir)) {
        New-Item -ItemType Directory -Path $appDir -Force | Out-Null
    }
    $stamp = if ($CreatedAt) { $CreatedAt } else { (Get-Date).ToString('o') }
    $payload = [PSCustomObject]@{
        Version                = 1
        CreatedAt              = $stamp
        FolderTypesRootExisted = $FolderTypesRootExisted
        CreatedFolderTypeGuids = @($CreatedFolderTypeGuids.ToArray())
        TrackedValues          = @($TrackedValues.ToArray())
    }
    $json    = $payload | ConvertTo-Json -Depth 6
    $tmpPath = "$backupJsonPath.tmp"
    [System.IO.File]::WriteAllText($tmpPath, $json, [System.Text.Encoding]::UTF8)
    Move-Item -LiteralPath $tmpPath -Destination $backupJsonPath -Force
}

function Add-TrackedValueIfMissing {
    param(
        [System.Collections.Generic.List[PSCustomObject]]$TrackedList,
        [System.Collections.Generic.HashSet[string]]$TrackedSet,
        [string]$SubKeyPath,
        [string]$ValueName
    )
    $id = "$SubKeyPath||$ValueName"
    if ($TrackedSet.Contains($id)) { return }
    $cur = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $SubKeyPath -ValueName $ValueName
    $TrackedList.Add([PSCustomObject]@{
        SubKeyPath   = $SubKeyPath
        ValueName    = $ValueName
        KeyExisted   = [bool]$cur.KeyExists
        ValueExisted = [bool]$cur.ValueExists
        Value        = $cur.Value
        Kind         = [string]$cur.Kind
    })
    [void]$TrackedSet.Add($id)
}

function Set-TrackedValue {
    param(
        [System.Collections.Generic.List[PSCustomObject]]$TrackedList,
        [System.Collections.Generic.HashSet[string]]$TrackedSet,
        [string]$SubKeyPath,
        [string]$ValueName,
        [object]$NewValue,
        [string]$Kind = 'String'
    )
    Add-TrackedValueIfMissing -TrackedList $TrackedList -TrackedSet $TrackedSet -SubKeyPath $SubKeyPath -ValueName $ValueName
    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $SubKeyPath -ValueName $ValueName -ValueData $NewValue -Kind $Kind
}

# -----------------------------------------------------------------------------
# 7. Action: Apply Group By = None Everywhere (+ Optional Persistent Guard)
# -----------------------------------------------------------------------------
function Invoke-ApplyGroupByNone {
    param(
        [bool]$InstallGuard,
        [bool]$AutoRestartExplorer,
        [bool]$IsInteractive
    )

    $auditBefore    = Get-ExplorerGroupByAudit
    $existingBackup = Get-BackupState

    $ftRootExisted  = $false
    $origCreatedAt  = $null
    $createdFtGuids = New-Object System.Collections.Generic.List[string]
    $createdFtSet   = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $trackedValues  = New-Object System.Collections.Generic.List[PSCustomObject]
    $trackedSet     = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    if ($existingBackup) {
        $origCreatedAt = [string]$existingBackup.CreatedAt
        $ftRootExisted = [bool]$existingBackup.FolderTypesRootExisted
        foreach ($g in @($existingBackup.CreatedFolderTypeGuids)) {
            if ($g -and $createdFtSet.Add([string]$g)) { $createdFtGuids.Add([string]$g) }
        }
        foreach ($tv in @($existingBackup.TrackedValues)) {
            $trackedValues.Add($tv)
            [void]$trackedSet.Add("$($tv.SubKeyPath)||$($tv.ValueName)")
        }
        Write-Host ('[INFO]     Preserving existing reversal backup (' + $trackedValues.Count + ' tracked entries).') -ForegroundColor Green
    } else {
        $ftProbe = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($hkcuFolderTypes, $false)
        if ($ftProbe) { $ftRootExisted = $true; $ftProbe.Close() }
    }

    $grandApplied = 0
    $grandSkipped = 0
    $grandErrors  = 0

    # 7a. Override all HKLM FolderTypes that contain GroupBy in HKCU
    Write-Host '[PROCESSING] Overriding built-in FolderTypes templates (Downloads, Home, Libraries, Search)...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    foreach ($ft in $auditBefore.HklmGroupedFolderTypes) {
        try {
            $cuFtPath = "$hkcuFolderTypes\$($ft.Guid)"
            $cuFtKey  = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($cuFtPath, $false)
            $alreadyExists = ($null -ne $cuFtKey)
            if ($cuFtKey) { $cuFtKey.Close() }

            if (-not $alreadyExists) {
                $lmSrc = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$hklmFolderTypes\$($ft.Guid)", $false)
                if ($lmSrc) {
                    try {
                        Copy-RegistryTreeToHKCU -SourceKey $lmSrc -DestSubKeyPath $cuFtPath
                        if ($createdFtSet.Add($ft.Guid)) { $createdFtGuids.Add($ft.Guid) }
                    } finally {
                        $lmSrc.Close()
                    }
                }
            }

            $changedThisFt = $false
            foreach ($vid in $ft.ViewIds) {
                $viewSubKey = "$cuFtPath\TopViews\$vid"
                $cuVidKey   = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($viewSubKey, $false)
                $vidExists  = ($null -ne $cuVidKey)
                if ($cuVidKey) { $cuVidKey.Close() }

                if (-not $vidExists) {
                    $lmVidSrc = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$hklmFolderTypes\$($ft.Guid)\TopViews\$vid", $false)
                    if ($lmVidSrc) {
                        try {
                            Copy-RegistryTreeToHKCU -SourceKey $lmVidSrc -DestSubKeyPath $viewSubKey
                            $relPath = "$($ft.Guid)\TopViews\$vid"
                            if ($createdFtSet.Add($relPath)) { $createdFtGuids.Add($relPath) }
                        } finally {
                            $lmVidSrc.Close()
                        }
                    }
                }

                $curGb = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $viewSubKey -ValueName 'GroupBy'
                if (-not ($curGb.ValueExists -and [string]::IsNullOrEmpty([string]$curGb.Value))) {
                    Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $viewSubKey -ValueName 'GroupBy' -NewValue '' -Kind 'String'
                    $changedThisFt = $true
                }
            }

            if ($changedThisFt -or -not $alreadyExists) {
                Write-Host ("[SET]      FolderType: $($ft.CanonicalName) ($($ft.Guid))") -ForegroundColor Green
                Write-Host ('     -->   GroupBy = "" (None)') -ForegroundColor Cyan
                $grandApplied++
            } else {
                Write-Host ("[SKIP]     FolderType: $($ft.CanonicalName) (already GroupBy = None)") -ForegroundColor DarkGray
                $grandSkipped++
            }
        } catch {
            Write-Host ("[ERROR]    FolderType $($ft.CanonicalName) -- " + $_.Exception.Message) -ForegroundColor Red
            $grandErrors++
        }
    }

    # 7b. Raise BagMRU Size to 25,000 in Desktop Explorer & File Dialog hives
    Write-Host ''
    Write-Host '[PROCESSING] Raising BagMRU Size capacity (5,000 -> 25,000) & setting AllFolders defaults...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    foreach ($shellRoot in @($desktopShellRoot, $dialogShellRoot)) {
        try {
            $curMru = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $shellRoot -ValueName 'BagMRU Size'
            if ($curMru.ValueExists -and [int]$curMru.Value -ge $targetBagMruSize) {
                Write-Host ("[SKIP]     HKCU\$shellRoot\BagMRU Size (already $($curMru.Value))") -ForegroundColor DarkGray
                $grandSkipped++
            } else {
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet `
                    -SubKeyPath $shellRoot -ValueName 'BagMRU Size' -NewValue $targetBagMruSize -Kind 'DWord'
                Write-Host ("[SET]      HKCU\$shellRoot\BagMRU Size  -->  $targetBagMruSize") -ForegroundColor Green
                $grandApplied++
            }
        } catch {
            Write-Host ("[ERROR]    BagMRU Size ($shellRoot) -- " + $_.Exception.Message) -ForegroundColor Red
            $grandErrors++
        }
    }

    # 7c. Set AllFolders\Shell defaults in both Desktop Explorer and Open/Save File Dialog hives
    foreach ($bagsRoot in @($desktopBagsRoot, $dialogBagsRoot)) {
        try {
            $allShell = "$bagsRoot\AllFolders\Shell"
            $curGv    = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $allShell -ValueName 'GroupView'
            $curFmt   = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $allShell -ValueName 'GroupByKey:FMTID'
            if ($curGv.ValueExists -and [int]$curGv.Value -eq 0 -and $curFmt.ValueExists -and [string]$curFmt.Value -ieq $emptyGuid) {
                Write-Host ("[SKIP]     HKCU\$allShell (already GroupView=0)") -ForegroundColor DarkGray
                $grandSkipped++
            } else {
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $allShell -ValueName 'GroupView'        -NewValue 0          -Kind 'DWord'
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $allShell -ValueName 'GroupByKey:FMTID' -NewValue $emptyGuid -Kind 'String'
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $allShell -ValueName 'GroupByKey:PID'   -NewValue 0          -Kind 'DWord'
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $allShell -ValueName 'GroupByDirection' -NewValue 1          -Kind 'DWord'
                Write-Host ("[SET]      HKCU\$allShell  -->  GroupView = 0 (None)") -ForegroundColor Green
                $grandApplied++
            }
        } catch {
            Write-Host ("[ERROR]    AllFolders ($bagsRoot) -- " + $_.Exception.Message) -ForegroundColor Red
            $grandErrors++
        }
    }

    # 7d. Clear grouping on ALL existing grouped Shell Bags (Desktop Explorer + Open/Save Dialogs)
    Write-Host ''
    Write-Host '[PROCESSING] Scanning & clearing existing grouped Shell Bags (Explorer + File Dialogs)...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    $allGrouped = @()
    $allGrouped += @($auditBefore.GroupedDesktopBags)
    $allGrouped += @($auditBefore.GroupedDialogBags)

    if ($allGrouped.Count -eq 0) {
        Write-Host '[SKIP]     All existing Desktop Explorer & File Dialog Shell Bags already have Group By = None.' -ForegroundColor DarkGray
    } else {
        foreach ($bag in $allGrouped) {
            try {
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $bag.SubKeyPath -ValueName 'GroupView'        -NewValue 0          -Kind 'DWord'
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $bag.SubKeyPath -ValueName 'GroupByKey:FMTID' -NewValue $emptyGuid -Kind 'String'
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $bag.SubKeyPath -ValueName 'GroupByKey:PID'   -NewValue 0          -Kind 'DWord'
                Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet -SubKeyPath $bag.SubKeyPath -ValueName 'GroupByDirection' -NewValue 1          -Kind 'DWord'
                Write-Host ("[CLEARED]  $($bag.SubKeyPath)") -ForegroundColor Green
                Write-Host ('     -->   GroupView = 0 (None)') -ForegroundColor Cyan
                $grandApplied++
            } catch {
                Write-Host ("[ERROR]    $($bag.SubKeyPath) -- " + $_.Exception.Message) -ForegroundColor Red
                $grandErrors++
            }
        }
    }

    # 7e. Optional Persistent Guard Extension (GroupByNoneGuard.exe)
    if ($InstallGuard) {
        Write-Host ''
        Write-Host '[PROCESSING] Building & activating zero-CPU Persistent Guard Extension...' -ForegroundColor Cyan
        Write-Host $dividerLight -ForegroundColor Gray

        try {
            # Stop existing guard instance before recompiling
            Get-Process -Name 'GroupByNoneGuard' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 200

            Build-GroupByNoneGuardBinary -DestinationPath $guardExePath
            Write-Host ('[SET]      Compiled native WinExe guard -> ' + $guardExePath) -ForegroundColor Green

            Set-TrackedValue -TrackedList $trackedValues -TrackedSet $trackedSet `
                -SubKeyPath $runRegSubKey -ValueName $runValueName -NewValue "`"$guardExePath`"" -Kind 'String'
            Write-Host ('[SET]      Startup auto-launch registered -> HKCU\' + $runRegSubKey + '\' + $runValueName) -ForegroundColor Green

            Start-Process -FilePath $guardExePath -WindowStyle Hidden
            Start-Sleep -Milliseconds 400
            $runningNow = @(Get-Process -Name 'GroupByNoneGuard' -ErrorAction SilentlyContinue)
            if ($runningNow.Count -gt 0) {
                Write-Host ('[SET]      Persistent Guard active in background (PID ' + $runningNow[0].Id + ', 0% idle CPU)') -ForegroundColor Green
                $grandApplied++
            } else {
                Write-Host '[WARNING]  Guard compiled and registered at startup, but background process check returned 0.' -ForegroundColor Yellow
            }
        } catch {
            Write-Host ('[ERROR]    Persistent Guard setup failed: ' + $_.Exception.Message) -ForegroundColor Red
            $grandErrors++
        }
    }

    # Save backup state atomically
    try {
        Save-BackupState -FolderTypesRootExisted $ftRootExisted -CreatedAt $origCreatedAt `
            -CreatedFolderTypeGuids $createdFtGuids -TrackedValues $trackedValues
        Write-Host ''
        Write-Host ('[INFO]     Backup state saved (' + $trackedValues.Count + ' values, ' + $createdFtGuids.Count + ' FolderTypes) -> ' + $backupJsonPath) -ForegroundColor Green
    } catch {
        Write-Host ('[ERROR]    Failed to save backup state: ' + $_.Exception.Message) -ForegroundColor Red
        $grandErrors++
    }

    try {
        [ExplorerShellNotify]::Flush()
        Write-Host '[INFO]     Windows Explorer shell cache flushed (SHChangeNotify).' -ForegroundColor Green
    } catch {}

    $auditAfter = Get-ExplorerGroupByAudit

    Write-Host ''
    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host ('[SUMMARY] FolderTypes Overridden   : ' + $auditAfter.OverriddenFtCount + ' / ' + $auditAfter.HklmGroupedFolderTypes.Count) -ForegroundColor Green
    Write-Host ('[SUMMARY] Actions Applied          : ' + $grandApplied) -ForegroundColor Green
    Write-Host ('[SUMMARY] Already OK (Skipped)     : ' + $grandSkipped) -ForegroundColor Green
    Write-Host ('[SUMMARY] Remaining Grouped Bags   : ' + (@($auditAfter.GroupedDesktopBags).Count + @($auditAfter.GroupedDialogBags).Count)) -ForegroundColor Green
    Write-Host ('[SUMMARY] BagMRU Size Limit        : ' + $auditAfter.DesktopMruLimit + ' (Desktop) / ' + $auditAfter.DialogMruLimit + ' (Dialogs)') -ForegroundColor Green
    Write-Host ('[SUMMARY] Persistent Guard         : ' + $(if ($auditAfter.GuardRunningCount -gt 0) { 'ACTIVE (Running + Startup)' } elseif ($InstallGuard) { 'REGISTERED' } else { 'Not Enabled (Registry-Only Mode)' })) -ForegroundColor Green
    Write-Host ('[SUMMARY] Errors                   : ' + $grandErrors) -ForegroundColor $(if ($grandErrors -gt 0) { 'Yellow' } else { 'Green' })

    if ($grandErrors -eq 0) {
        Write-Host '[SUCCESS] Windows Explorer & File Dialogs are locked to Group By = None!' -ForegroundColor Green
    } else {
        Write-Host '[WARNING] Completed with errors. Check messages above.' -ForegroundColor Yellow
    }

    # Explorer caches FolderTypes in memory until explorer.exe restarts
    if ($AutoRestartExplorer) {
        Write-Host ''
        Write-Host '[PROCESSING] Restarting explorer.exe so open Explorer & Dialog windows reload FolderTypes...' -ForegroundColor Cyan
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Start-Process explorer.exe
        }
        Write-Host '[INFO]     Windows Explorer restarted successfully.' -ForegroundColor Green
    } elseif ($IsInteractive) {
        Write-Host ''
        Write-Host 'Tip: Windows Explorer caches FolderType templates until explorer.exe restarts.' -ForegroundColor Cyan
        $ans = (Read-Host -Prompt 'Restart Windows Explorer now so changes apply immediately? (Y/N)').Trim()
        if ($ans -match '^(?i:y|yes)$') {
            Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
            if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
                Start-Process explorer.exe
            }
            Write-Host '[INFO]     Windows Explorer restarted successfully.' -ForegroundColor Green
        }
    }

    return $(if ($grandErrors -gt 0 -and $grandApplied -eq 0) { 1 } else { 0 })
}

# -----------------------------------------------------------------------------
# 8. Action: Revert / Restore Original Windows Explorer Grouping Behavior
# -----------------------------------------------------------------------------
function Invoke-RevertGroupByNone {
    param(
        [bool]$AutoRestartExplorer,
        [bool]$IsInteractive
    )

    $grandRestored = 0
    $grandErrors   = 0

    Write-Host '[PROCESSING] Reverting Group By = None changes & stopping Persistent Guard...' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray

    # 8a. Stop running GroupByNoneGuard.exe & remove startup entry + binary
    try {
        $procs = @(Get-Process -Name 'GroupByNoneGuard' -ErrorAction SilentlyContinue)
        if ($procs.Count -gt 0) {
            $procs | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 300
            Write-Host ('[REMOVED]  Stopped ' + $procs.Count + ' running GroupByNoneGuard.exe process(es).') -ForegroundColor Yellow
            $grandRestored++
        }
    } catch {
        Write-Host ('[ERROR]    Stopping GroupByNoneGuard.exe -- ' + $_.Exception.Message) -ForegroundColor Red
        $grandErrors++
    }

    try {
        $runEntry = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $runRegSubKey -ValueName $runValueName
        if ($runEntry.ValueExists) {
            Remove-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $runRegSubKey -ValueName $runValueName
            Write-Host ('[REMOVED]  Startup entry HKCU\' + $runRegSubKey + '\' + $runValueName) -ForegroundColor Yellow
            $grandRestored++
        }
    } catch {
        Write-Host ('[ERROR]    Removing startup entry -- ' + $_.Exception.Message) -ForegroundColor Red
        $grandErrors++
    }

    if (Test-Path -LiteralPath $guardExePath) {
        try {
            Remove-Item -LiteralPath $guardExePath -Force
            Write-Host ('[REMOVED]  Guard binary ' + $guardExePath) -ForegroundColor Yellow
            $grandRestored++
        } catch {
            Write-Host ('[ERROR]    Removing guard binary -- ' + $_.Exception.Message) -ForegroundColor Red
            $grandErrors++
        }
    }

    # 8b. Restore registry from backup_state.json (or smart-clean fallback)
    $backup = Get-BackupState
    if ($backup) {
        Write-Host ('[INFO]     Restoring registry from backup (created ' + $backup.CreatedAt + ')...') -ForegroundColor Green

        $tracked = @($backup.TrackedValues)
        for ($i = $tracked.Count - 1; $i -ge 0; $i--) {
            $tv = $tracked[$i]
            try {
                if ($tv.ValueExisted) {
                    Set-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) `
                        -SubKeyPath $tv.SubKeyPath -ValueName $tv.ValueName -ValueData $tv.Value -Kind $tv.Kind
                } else {
                    Remove-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) `
                        -SubKeyPath $tv.SubKeyPath -ValueName $tv.ValueName
                    if (-not $tv.KeyExisted) {
                        Remove-RegistrySubKeyIfEmpty -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $tv.SubKeyPath
                    }
                }
                $grandRestored++
            } catch {
                Write-Host ("[ERROR]    $($tv.SubKeyPath)\$($tv.ValueName) -- " + $_.Exception.Message) -ForegroundColor Red
                $grandErrors++
            }
        }

        foreach ($guid in @($backup.CreatedFolderTypeGuids)) {
            if (-not $guid) { continue }
            try {
                Remove-RegistrySubKeyTreeSafe -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath "$hkcuFolderTypes\$guid"
                Write-Host ("[RESTORED] Removed HKCU FolderTypes override $guid (reverts to Windows default)") -ForegroundColor Yellow
                $grandRestored++
            } catch {
                Write-Host ("[ERROR]    Removing FolderType $guid -- " + $_.Exception.Message) -ForegroundColor Red
                $grandErrors++
            }
        }

        if (-not $backup.FolderTypesRootExisted) {
            Remove-RegistrySubKeyIfEmpty -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $hkcuFolderTypes
        }

        if ($grandErrors -eq 0 -and (Test-Path -LiteralPath $backupJsonPath)) {
            $archivedPath = Join-Path $appDir ("backup_state.reverted_" + (Get-Date).ToString('yyyyMMdd_HHmmss') + '.json')
            Move-Item -LiteralPath $backupJsonPath -Destination $archivedPath -Force
            Write-Host ('[INFO]     Archived backup snapshot to ' + $archivedPath) -ForegroundColor Green
        }
    } else {
        Write-Host '[INFO]     No backup_state.json found; performing clean fallback reset...' -ForegroundColor Yellow
        foreach ($ft in (Get-FolderTypesWithGroupByInHKLM)) {
            $p = "$hkcuFolderTypes\$($ft.Guid)"
            $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($p, $false)
            if ($k) {
                $k.Close()
                Remove-RegistrySubKeyTreeSafe -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $p
                Write-Host ("[RESTORED] Removed HKCU FolderTypes override $($ft.CanonicalName)") -ForegroundColor Yellow
                $grandRestored++
            }
        }
        Remove-RegistrySubKeyIfEmpty -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $hkcuFolderTypes
        foreach ($shellRoot in @($desktopShellRoot, $dialogShellRoot)) {
            $mru = Get-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $shellRoot -ValueName 'BagMRU Size'
            if ($mru.ValueExists -and [int]$mru.Value -in @(20000, $targetBagMruSize)) {
                Remove-RegistryRawValue -RootKey ([Microsoft.Win32.Registry]::CurrentUser) -SubKeyPath $shellRoot -ValueName 'BagMRU Size'
                $grandRestored++
            }
        }
    }

    try {
        [ExplorerShellNotify]::Flush()
        Write-Host '[INFO]     Windows Explorer shell cache flushed (SHChangeNotify).' -ForegroundColor Green
    } catch {}

    Write-Host ''
    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host ('[SUMMARY] Entries Reverted         : ' + $grandRestored) -ForegroundColor Green
    Write-Host ('[SUMMARY] Errors                   : ' + $grandErrors) -ForegroundColor $(if ($grandErrors -gt 0) { 'Yellow' } else { 'Green' })

    if ($grandErrors -eq 0) {
        Write-Host '[SUCCESS] Reverted cleanly! Windows Explorer defaults & grouping behavior restored.' -ForegroundColor Green
    } else {
        Write-Host '[WARNING] Revert finished with some errors. See messages above.' -ForegroundColor Yellow
    }

    if ($AutoRestartExplorer) {
        Write-Host ''
        Write-Host '[PROCESSING] Restarting explorer.exe to apply restored FolderTypes...' -ForegroundColor Cyan
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Start-Process explorer.exe
        }
        Write-Host '[INFO]     Windows Explorer restarted successfully.' -ForegroundColor Green
    } elseif ($IsInteractive) {
        Write-Host ''
        $ans = (Read-Host -Prompt 'Restart Windows Explorer now so restored defaults apply immediately? (Y/N)').Trim()
        if ($ans -match '^(?i:y|yes)$') {
            Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1
            if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
                Start-Process explorer.exe
            }
            Write-Host '[INFO]     Windows Explorer restarted successfully.' -ForegroundColor Green
        }
    }

    return $(if ($grandErrors -gt 0 -and $grandRestored -eq 0) { 1 } else { 0 })
}

# -----------------------------------------------------------------------------
# 9. Action: Detailed Audit View
# -----------------------------------------------------------------------------
function Show-GroupByAudit {
    param([PSCustomObject]$Audit)

    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host '                      WINDOWS EXPLORER GROUP BY DIAGNOSTIC AUDIT' -ForegroundColor Cyan
    Write-Host $dividerLight -ForegroundColor Gray
    Write-Host ''

    Write-Host ('[INFO] Built-in HKLM FolderTypes enforcing GroupBy : ' + $Audit.HklmGroupedFolderTypes.Count) -ForegroundColor White
    Write-Host ('       Overridden to None in HKCU                  : ' + $Audit.OverriddenFtCount) -ForegroundColor $(if ($Audit.OverriddenFtCount -eq $Audit.HklmGroupedFolderTypes.Count) { 'Green' } else { 'Yellow' })
    if ($Audit.PendingFtList.Count -gt 0) {
        Write-Host '       Still forcing GroupBy (e.g. Downloads/Home) :' -ForegroundColor Yellow
        foreach ($p in $Audit.PendingFtList) {
            Write-Host ("         - {0,-30} ({1})" -f $p.CanonicalName, $p.Guid) -ForegroundColor Yellow
        }
    }

    Write-Host ''
    $capWarning = if ($Audit.DesktopBagCount -ge $Audit.DesktopMruLimit) { ' [AT CAPACITY - EVICTING OLD VIEWS!]' } else { '' }
    $capColor   = if ($Audit.DesktopBagCount -ge $Audit.DesktopMruLimit) { 'Red' } else { 'Green' }
    Write-Host ('[INFO] Desktop Explorer Shell Bags : ' + $Audit.DesktopBagCount + ' / ' + $Audit.DesktopMruLimit + $capWarning) -ForegroundColor $capColor
    Write-Host ('[INFO] Open/Save Dialog Shell Bags : ' + $Audit.DialogBagCount  + ' / ' + $Audit.DialogMruLimit) -ForegroundColor White
    Write-Host ('[INFO] Grouped Desktop Bags Found  : ' + @($Audit.GroupedDesktopBags).Count) -ForegroundColor $(if (@($Audit.GroupedDesktopBags).Count -eq 0) { 'Green' } else { 'Yellow' })
    Write-Host ('[INFO] Grouped Dialog Bags Found   : ' + @($Audit.GroupedDialogBags).Count) -ForegroundColor $(if (@($Audit.GroupedDialogBags).Count -eq 0) { 'Green' } else { 'Yellow' })
    Write-Host ('[INFO] AllFolders Default = None   : Desktop=' + $Audit.DesktopAllFoldersSet + ' | Dialogs=' + $Audit.DialogAllFoldersSet) -ForegroundColor White
    Write-Host ('[INFO] Persistent Guard Extension  : Running=' + ($Audit.GuardRunningCount -gt 0) + ' | Startup=' + $Audit.GuardRegistered) -ForegroundColor $(if ($Audit.GuardRunningCount -gt 0) { 'Green' } else { 'Gray' })
}

# -----------------------------------------------------------------------------
# 10. Main Detection Summary & Interactive Menu
# -----------------------------------------------------------------------------
$audit = Get-ExplorerGroupByAudit

Write-Host ('[INFO] Working Directory : ' + (Get-Location).Path) -ForegroundColor White
$ftColor = if ($audit.OverriddenFtCount -eq $audit.HklmGroupedFolderTypes.Count) { 'Green' } else { 'Yellow' }
Write-Host ('[INFO] FolderTypes Lock  : ' + $audit.OverriddenFtCount + ' / ' + $audit.HklmGroupedFolderTypes.Count + ' HKLM GroupBy templates overridden to None') -ForegroundColor $ftColor
$bagColor = if ($audit.DesktopBagCount -ge $audit.DesktopMruLimit) { 'Red' } else { 'Green' }
Write-Host ('[INFO] Shell Bag Cache   : ' + $audit.DesktopBagCount + ' / ' + $audit.DesktopMruLimit + ' (Desktop) | ' + $audit.DialogBagCount + ' / ' + $audit.DialogMruLimit + ' (File Dialogs)') -ForegroundColor $bagColor
Write-Host ('[INFO] Grouped Bags Now  : ' + @($audit.GroupedDesktopBags).Count + ' Desktop | ' + @($audit.GroupedDialogBags).Count + ' File Dialogs') -ForegroundColor White
if ($audit.GuardRunningCount -gt 0 -and $audit.GuardRegistered) {
    Write-Host '[INFO] Persistent Guard  : ACTIVE (Running in background + Auto-start enabled)' -ForegroundColor Green
} elseif ($audit.GuardRegistered) {
    Write-Host '[INFO] Persistent Guard  : REGISTERED (Auto-start enabled; not currently running)' -ForegroundColor Yellow
} else {
    Write-Host '[INFO] Persistent Guard  : NOT INSTALLED' -ForegroundColor Gray
}
Write-Host ('[INFO] Reversal Backup   : ' + $(if ($audit.BackupExists) { "AVAILABLE ($backupJsonPath)" } else { 'Not created yet (auto-saved before any change)' })) -ForegroundColor $(if ($audit.BackupExists) { 'Green' } else { 'Gray' })
Write-Host '[INFO] Safety            : HKCU-only + local 0% CPU guard (no downloads/files touched); Y/N gate + auto-backup -> Revert anytime' -ForegroundColor Green
Write-Host ''

# Parse optional CLI flags (--apply, --apply-noguard, --revert, --audit, --restart-explorer, -y)
$selectedAction      = $null
$forceMode           = $false
$autoRestartExplorer = $false

if ($args -and $args.Count -gt 0) {
    foreach ($a in $args) {
        if (-not $a) { continue }
        $clean = $a.ToLowerInvariant().Trim('-', '/')
        if ($clean -in @('apply', 'enable', 'guard', '1')) {
            $selectedAction = '1'
        } elseif ($clean -in @('apply-noguard', 'once', 'registry', '2')) {
            $selectedAction = '2'
        } elseif ($clean -in @('revert', 'reverse', 'restore', 'uninstall', '3')) {
            $selectedAction = '3'
        } elseif ($clean -in @('audit', 'status', 'check', '4')) {
            $selectedAction = '4'
        } elseif ($clean -in @('restart-explorer', 'restart')) {
            $autoRestartExplorer = $true
        } elseif ($clean -in @('y', 'yes', 'force', 'quiet')) {
            $forceMode = $true
        }
    }
}

if (-not $selectedAction) {
    Write-Host $dividerHeavy -ForegroundColor Gray
    Write-Host '  Select an option:' -ForegroundColor White
    Write-Host '    [1] Set Group By = None Everywhere + Enable Persistent Guard (Recommended)' -ForegroundColor Cyan
    Write-Host '        (Fixes Downloads, Explorer, Open/Save Dialogs, raises Bag limit, + 0% CPU Guard)' -ForegroundColor Gray
    Write-Host '    [2] Set Group By = None Once (Registry Fix Only, No Background Guard)' -ForegroundColor Cyan
    Write-Host '    [3] Revert / Restore Original Windows Explorer Grouping Behavior' -ForegroundColor Yellow
    Write-Host '    [4] Audit Current Group By Status (Read-Only Diagnostic)' -ForegroundColor White
    Write-Host '    [5] Exit' -ForegroundColor Gray
    Write-Host $dividerHeavy -ForegroundColor Gray
    Write-Host ''

    $rawChoice = (Read-Host -Prompt 'Enter choice (1, 2, 3, 4, or 5)').Trim()
    if ($rawChoice -in @('1', '2', '3', '4')) {
        $selectedAction = $rawChoice
    } else {
        Write-Host ''
        Write-Host '[CANCELLED] No settings or files were modified. Exiting safely.' -ForegroundColor Yellow
        exit 0
    }
}

Write-Host ''
if ($selectedAction -eq '4') {
    Show-GroupByAudit -Audit $audit
    exit 0
} elseif ($selectedAction -in @('1', '2')) {
    $useGuard = ($selectedAction -eq '1')
    if (-not $forceMode) {
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ' WARNING: This will override FolderTypes templates in HKCU, increase BagMRU Size to 25,000,' -ForegroundColor Yellow
        Write-Host '          clear GroupView in Explorer & File Dialog Shell Bags, and set AllFolders = None.' -ForegroundColor Yellow
        if ($useGuard) {
            Write-Host '          It will also compile & launch GroupByNoneGuard.exe (0% idle CPU) at Windows startup.' -ForegroundColor Yellow
        }
        Write-Host '          A full backup is saved automatically so Option [3] can revert everything cleanly.' -ForegroundColor Yellow
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ''
        $confirm = (Read-Host -Prompt 'Type Y and press Enter to proceed, or N to cancel').Trim()
        if ($confirm -notmatch '^(?i:y|yes)$') {
            Write-Host ''
            Write-Host '[CANCELLED] Operation cancelled by user. No changes were made. Exiting safely.' -ForegroundColor Yellow
            exit 0
        }
        Write-Host ''
    }
    $isInteractive = ($args.Count -eq 0)
    $rc = Invoke-ApplyGroupByNone -InstallGuard $useGuard -AutoRestartExplorer $autoRestartExplorer -IsInteractive $isInteractive
    exit $rc
} elseif ($selectedAction -eq '3') {
    if (-not $forceMode) {
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ' WARNING: This will stop & remove GroupByNoneGuard.exe (if installed), remove startup entry,' -ForegroundColor Yellow
        Write-Host '          and REVERT FolderTypes, BagMRU Size, AllFolders, and Bags back to original state.' -ForegroundColor Yellow
        Write-Host $dividerHeavy -ForegroundColor Yellow
        Write-Host ''
        $confirm = (Read-Host -Prompt 'Type Y and press Enter to revert, or N to cancel').Trim()
        if ($confirm -notmatch '^(?i:y|yes)$') {
            Write-Host ''
            Write-Host '[CANCELLED] Revert cancelled by user. No changes were made. Exiting safely.' -ForegroundColor Yellow
            exit 0
        }
        Write-Host ''
    }
    $isInteractive = ($args.Count -eq 0)
    $rc = Invoke-RevertGroupByNone -AutoRestartExplorer $autoRestartExplorer -IsInteractive $isInteractive
    exit $rc
}
