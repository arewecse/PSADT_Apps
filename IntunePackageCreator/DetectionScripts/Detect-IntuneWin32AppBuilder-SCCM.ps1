param(
    [string]$MinimumVersion = '2.0.1',
    [bool]$EnforceMinimumVersion = $true
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# SCCM (Configuration Manager) application detection clause:
#   STDOUT written -> detected (installed)
#   no STDOUT       -> not detected or below minimum version
# A non-zero exit code is reported by SCCM as a detection error, so this script always exits 0.
#
# Detects IntuneWin32AppBuilder (XCofinite Inc.) by its MSI uninstall entry, any version >= MinimumVersion,
# and confirms the main EXE is present. Newer versions count as compliant, so a later release deployed
# separately does not trigger a reinstall of this package.

function ConvertTo-ParsedVersion {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$VersionText
    )

    if ([string]::IsNullOrWhiteSpace($VersionText)) {
        return $null
    }

    if ($VersionText -match '^\s*(\d+)\.(\d+)\.(\d+)') {
        return [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])"
    }

    return $null
}

try {
    $minimumParsed = ConvertTo-ParsedVersion -VersionText $MinimumVersion
    if ($EnforceMinimumVersion -and !$minimumParsed) {
        exit 0
    }

    # 64-bit MSI: registered under the native Uninstall key.
    $entry = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object { [string]$_.DisplayName -eq 'IntuneWin32AppBuilder' -and [string]$_.Publisher -like 'XCofinite*' } |
        Sort-Object -Property { ConvertTo-ParsedVersion -VersionText ([string]$_.DisplayVersion) } -Descending |
        Select-Object -First 1

    $exePath = Join-Path -Path $env:ProgramFiles -ChildPath 'XCofinite Inc\IntuneWin32AppBuilder\IntuneWin32AppBuilder.exe'

    if ($entry -and (Test-Path -LiteralPath $exePath -PathType Leaf)) {
        $isDetected = $true
        if ($EnforceMinimumVersion) {
            $version = ConvertTo-ParsedVersion -VersionText ([string]$entry.DisplayVersion)
            if (!$version -or $version -lt $minimumParsed) {
                $isDetected = $false
            }
        }

        if ($isDetected) {
            Write-Output "Detected: $($entry.DisplayName) [$($entry.DisplayVersion)]"
        }
    }

    exit 0
}
catch {
    exit 0
}
