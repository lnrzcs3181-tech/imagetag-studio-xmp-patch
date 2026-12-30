param(
    [string]$TargetRoot = '',
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$PatchVersion = '1.5.0'
$BaseVersion = '1.5.2'
$payloadRoot = Join-Path $PSScriptRoot 'payload'
$expectedSha = [ordered]@{
    'app\xmp_metadata.py' = '07424756C67FF69967F901EAFEDFB83E4612DD6A7C72756E23F429D0109A15B3'
    'app\store.py' = '2B0FBE4D69B401EFD473B2152372DBAC2913263BCD7D7EB465219AE55D01EE74'
    'app\library.py' = 'AE745F53B28C8A467DD655CBF5DAEE8CB2128E11BA8800237EE0EC106E71FC6F'
    'app\ui\grid.py' = '54D869FA6D573D1D396FCB647C11A746A1DA984816232140DB0F5B63832F3F5A'
    'app\ui\dialogs.py' = '52CE1B13F7C6FE6E66A902E3EB0F5094347D4DAA1D853BE2F973E051C7837215'
    'app\ui\main_window.py' = '26696FBAF62875F58CB718B8ACB18C916AD687A6894B05DB55A720EFE8AC1F20'
    'app\ui\review.py' = 'E6587F59C5927CC533EBDE092860101EE7836E357A58C14E98F5897C08DA7348'
}

function Test-InstallRoot {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $false
    }
    try {
        $full = [System.IO.Path]::GetFullPath($Path)
        return (
            (Test-Path -LiteralPath (Join-Path $full 'app\library.py') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $full 'app\ui\main_window.py') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $full 'app\config.py') -PathType Leaf)
        )
    } catch {
        return $false
    }
}

function Select-InstallRoot {
    param([string]$InitialPath = '')
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Select the ImageTag Studio installation folder (the folder containing app\library.py)'
    $dialog.ShowNewFolderButton = $false
    if ($InitialPath -and (Test-Path -LiteralPath $InitialPath -PathType Container)) {
        $dialog.SelectedPath = $InitialPath
    }
    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        throw 'Installation cancelled.'
    }
    return [System.IO.Path]::GetFullPath($dialog.SelectedPath)
}

Write-Host "ImageTag Studio XMP patch v$PatchVersion"
Write-Host "Target application version: $BaseVersion"
Write-Host

# Verify the patch payload before touching an installation.
foreach ($rel in $expectedSha.Keys) {
    $source = Join-Path $payloadRoot $rel
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Patch payload is missing: $source"
    }
    $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    if ($hash -ne $expectedSha[$rel]) {
        throw "Patch payload hash mismatch: $rel"
    }
}

if ($TargetRoot) {
    if (-not (Test-InstallRoot $TargetRoot)) {
        throw "Target is not an ImageTag Studio installation: $TargetRoot"
    }
    $target = [System.IO.Path]::GetFullPath($TargetRoot)
} else {
    $candidates = New-Object 'System.Collections.Generic.List[string]'
    function Add-Candidate {
        param([string]$Path)
        if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-InstallRoot $Path)) {
            return
        }
        $full = [System.IO.Path]::GetFullPath($Path)
        if (-not $candidates.Contains($full)) {
            [void]$candidates.Add($full)
        }
    }

    $probeRoots = @($PSScriptRoot, (Split-Path -Parent $PSScriptRoot))
    foreach ($root in $probeRoots) {
        Add-Candidate $root
        if (Test-Path -LiteralPath $root -PathType Container) {
            Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue |
                ForEach-Object { Add-Candidate $_.FullName }
        }
    }

    if ($candidates.Count -eq 0) {
        Write-Host 'ImageTag Studio was not found automatically. Please select its installation folder.'
        $target = Select-InstallRoot
        if (-not (Test-InstallRoot $target)) {
            throw "Selected folder is not an ImageTag Studio installation: $target"
        }
    } elseif ($candidates.Count -eq 1) {
        $target = $candidates[0]
    } else {
        Write-Host 'Multiple ImageTag Studio installations were found:'
        $index = 1
        foreach ($candidate in $candidates) {
            Write-Host "  [$index] $candidate"
            $index++
        }
        Write-Host 'Please select the installation to patch.'
        $target = Select-InstallRoot $candidates[0]
        if (-not (Test-InstallRoot $target)) {
            throw "Selected folder is not an ImageTag Studio installation: $target"
        }
    }
}

$configPath = Join-Path $target 'app\config.py'
$configText = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
$versionMatch = [regex]::Match($configText, '(?m)^\s*VERSION\s*=\s*["'']([^"'']+)["'']')
$installedVersion = if ($versionMatch.Success) { $versionMatch.Groups[1].Value } else { 'unknown' }
Write-Host "Installation: $target"
Write-Host "Detected application version: $installedVersion"

if ($installedVersion -ne $BaseVersion -and -not $Force) {
    Write-Warning "This patch was built for ImageTag Studio $BaseVersion."
    $answer = Read-Host 'Continue anyway? Type y to continue'
    if ($answer -notmatch '^(y|yes)$') {
        throw 'Installation cancelled because the application version is different.'
    }
}

# Back up every existing file that will be replaced.
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupRoot = Join-Path $target ("xmp_patch_v${PatchVersion}_backup_$timestamp")
$backedUp = 0
foreach ($rel in $expectedSha.Keys) {
    $destination = Join-Path $target $rel
    if (Test-Path -LiteralPath $destination -PathType Leaf) {
        $backup = Join-Path $backupRoot $rel
        New-Item -ItemType Directory -Path (Split-Path -Parent $backup) -Force | Out-Null
        Copy-Item -LiteralPath $destination -Destination $backup
        $backedUp++
    }
}

# Install and verify each file after writing it.
foreach ($rel in $expectedSha.Keys) {
    $source = Join-Path $payloadRoot $rel
    $destination = Join-Path $target $rel
    Copy-Item -LiteralPath $source -Destination $destination -Force
    $actual = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    if ($actual -ne $expectedSha[$rel]) {
        throw "Post-install verification failed: $destination. Backup: $backupRoot"
    }
    Write-Host "Installed: $rel"
}

$running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object {
        $_.ExecutablePath -and
        $_.ExecutablePath.StartsWith($target, [System.StringComparison]::OrdinalIgnoreCase)
    }

Write-Host
Write-Host "Patch v$PatchVersion installed successfully."
Write-Host "Files backed up: $backedUp"
Write-Host "Backup directory: $backupRoot"
if ($running) {
    Write-Warning 'ImageTag Studio is running. Exit it completely, then start it again.'
} else {
    Write-Host 'Start ImageTag Studio now.'
}
