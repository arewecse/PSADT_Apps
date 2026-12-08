<#

.SYNOPSIS
PSAppDeployToolkit - Install, uninstall or repair IntuneWin32AppBuilder (Intune Package Creator) by XCofinite Inc.

.DESCRIPTION
- Installs IntuneWin32AppBuilder 2.0.1 (x64, self-contained .NET 8 WPF) from Files\IntuneWin32AppBuilder_2.0.1_x64.msi.
- The MSI is WiX-built with MajorUpgrade, so older versions are upgraded in place (same UpgradeCode).
- If a NEWER version is already installed the install is skipped (no downgrade).
- The script either performs an "Install", "Uninstall", or "Repair" deployment type.

The script imports the PSAppDeployToolkit module which contains the logic and functions required to install or uninstall an application.

.PARAMETER DeploymentType
The type of deployment to perform.

.PARAMETER DeployMode
Specifies whether the installation should be run in Interactive (shows dialogs), Silent (no dialogs), NonInteractive (dialogs without prompts) mode, or Auto (shows dialogs if a user is logged on, device is not in the OOBE, and there's no running apps to close).

Silent mode is automatically set if it is detected that the process is not user interactive, no users are logged on, the device is in Autopilot mode, or there's specified processes to close that are currently running.

.PARAMETER SuppressRebootPassThru
Suppresses the 3010 return code (requires restart) from being passed back to the parent process (e.g. SCCM) if detected from an installation. If 3010 is passed back to SCCM, a reboot prompt will be triggered.

.PARAMETER TerminalServerMode
Changes to "user install mode" and back to "user execute mode" for installing/uninstalling applications for Remote Desktop Session Hosts/Citrix servers.

.PARAMETER DisableLogging
Disables logging to file for the script.

.EXAMPLE
Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent

.EXAMPLE
Invoke-AppDeployToolkit.exe -DeploymentType Uninstall -DeployMode Silent

.NOTES
Toolkit Exit Code Ranges:
- 60000 - 68999: Reserved for built-in exit codes in Invoke-AppDeployToolkit.ps1, and Invoke-AppDeployToolkit.exe
- 69000 - 69999: Recommended for user customized exit codes in Invoke-AppDeployToolkit.ps1
- 70000 - 79999: Recommended for user customized exit codes in PSAppDeployToolkit.Extensions module.

MSI reference (IntuneWin32AppBuilder_2.0.1_x64.msi):
- ProductCode : {356F0265-FCF7-491B-8611-9F5C98E78C4B}
- UpgradeCode : {A4D92F61-8E15-4B73-9C40-2F6E1D8B3A50}
- Install dir : C:\Program Files\XCofinite Inc\IntuneWin32AppBuilder\
- Main EXE    : IntuneWin32AppBuilder.exe (bundles Tools\IntuneWinAppUtil.exe)

.LINK
https://psappdeploytoolkit.com

#>

[CmdletBinding()]
param
(
    # Default is 'Install'.
    [Parameter(Mandatory = $false)]
    [ValidateSet('Install', 'Uninstall', 'Repair')]
    [System.String]$DeploymentType,

    # Default is 'Auto'. Don't hard-code this unless required.
    [Parameter(Mandatory = $false)]
    [ValidateSet('Auto', 'Interactive', 'NonInteractive', 'Silent')]
    [System.String]$DeployMode,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$SuppressRebootPassThru,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$TerminalServerMode,

    [Parameter(Mandatory = $false)]
    [System.Management.Automation.SwitchParameter]$DisableLogging
)


##================================================
## MARK: Variables
##================================================

# Zero-Config MSI support is provided when "AppName" is null or empty.
# By setting the "AppName" property, Zero-Config MSI will be disabled.
$adtSession = @{
    # App variables.
    AppVendor = 'XCofinite Inc.'
    AppName = 'IntuneWin32AppBuilder'
    AppVersion = '2.0.1'
    AppArch = 'x64'
    AppLang = 'EN'
    AppRevision = '01'
    AppSuccessExitCodes = @(0)
    AppRebootExitCodes = @(1641, 3010)
    AppProcessesToClose = @(
        @{ Name = 'IntuneWin32AppBuilder'; Description = 'Intune Win32 App Builder' }
        @{ Name = 'IntuneWinAppUtil'; Description = 'Microsoft Win32 Content Prep Tool' }
    )
    AppScriptVersion = '1.0.0'
    AppScriptDate = '2026-11-26'
    AppScriptAuthor = 'EUC Team'
    RequireAdmin = $true

    # Install Titles (Only set here to override defaults set by the toolkit).
    InstallName = 'Intune Win32 App Builder'
    InstallTitle = 'Intune Win32 App Builder Installation'

    # Script variables.
    DeployAppScriptFriendlyName = $MyInvocation.MyCommand.Name
    DeployAppScriptParameters = $PSBoundParameters
    DeployAppScriptVersion = '4.1.8'
}

$appFiles = @{
    Setup = Join-Path -Path $PSScriptRoot -ChildPath 'Files\IntuneWin32AppBuilder_2.0.1_x64.msi'
}

## MSI identity for this release.
$appProductCode = '{356F0265-FCF7-491B-8611-9F5C98E78C4B}'
$appDisplayName = 'IntuneWin32AppBuilder'
$appInstallDir = Join-Path -Path $env:ProgramFiles -ChildPath 'XCofinite Inc\IntuneWin32AppBuilder'
$appMainExe = Join-Path -Path $appInstallDir -ChildPath 'IntuneWin32AppBuilder.exe'

## MSI public property: 1 = create the all-users desktop shortcut (MSI default), 0 = Start menu shortcut only.
$installDesktopShortcut = 1

function Test-RequiredInstallerFiles
{
    [CmdletBinding()]
    param()

    foreach ($requiredFile in @('Setup'))
    {
        if (!(Test-Path -LiteralPath $appFiles[$requiredFile] -PathType Leaf))
        {
            throw "Required installer file is missing: $($appFiles[$requiredFile])"
        }
    }
}

function Get-IntuneWin32AppBuilder
{
    [CmdletBinding()]
    param()

    ## All registered installs of the app (any version). Exact name match avoids picking up unrelated tools.
    return Get-ADTApplication -Name $appDisplayName -NameMatch 'Exact' | Where-Object { [string]$_.Publisher -like 'XCofinite*' }
}

function Install-IntuneWin32AppBuilder
{
    [CmdletBinding()]
    param()

    $targetVersion = [version]$adtSession.AppVersion
    $installedApps = @(Get-IntuneWin32AppBuilder)

    ## Do not downgrade: the WiX MajorUpgrade rule blocks it and the MSI would fail with 1603.
    $newerApp = $installedApps | Where-Object { [version]$_.DisplayVersion -gt $targetVersion } | Select-Object -First 1
    if ($newerApp)
    {
        Write-ADTLogEntry -Message "A newer version [$($newerApp.DisplayVersion)] of [$appDisplayName] is already installed. Skipping install of [$($adtSession.AppVersion)]." -Severity 2
        return
    }

    foreach ($installedApp in $installedApps)
    {
        Write-ADTLogEntry -Message "Found [$($installedApp.DisplayName)] version [$($installedApp.DisplayVersion)] ($($installedApp.ProductCode)). It will be upgraded in place by the MSI."
    }

    Write-ADTLogEntry -Message "Installing $appDisplayName $($adtSession.AppVersion) from [$($appFiles.Setup)]."
    Start-ADTMsiProcess -Action Install -FilePath $appFiles.Setup -AdditionalArgumentList "INSTALLDESKTOPSHORTCUT=$installDesktopShortcut"

    ## Confirm the new product is registered and the main EXE is on disk, otherwise fail so Intune reports it.
    if (!(Get-ADTApplication -ProductCode $appProductCode))
    {
        throw "$appDisplayName $($adtSession.AppVersion) ($appProductCode) is not registered after install."
    }
    if (!(Test-Path -LiteralPath $appMainExe -PathType Leaf))
    {
        throw "$appDisplayName main executable was not found at [$appMainExe] after install."
    }
    Write-ADTLogEntry -Message "$appDisplayName $($adtSession.AppVersion) is installed at [$appInstallDir]."
}

function Remove-IntuneWin32AppBuilder
{
    [CmdletBinding()]
    param()

    $installedApps = @(Get-IntuneWin32AppBuilder)
    if (!$installedApps)
    {
        Write-ADTLogEntry -Message "No $appDisplayName installation found to remove."
        return
    }

    foreach ($installedApp in $installedApps)
    {
        Write-ADTLogEntry -Message "Removing [$($installedApp.DisplayName)] version [$($installedApp.DisplayVersion)] ($($installedApp.ProductCode))."
        Uninstall-ADTApplication -InstalledApplication $installedApp -IgnoreExitCodes 1605
    }
}

function Show-AppWelcome
{
    [CmdletBinding()]
    param
    (
        [Parameter(Mandatory = $true)]
        [System.String]$Title,

        [Parameter(Mandatory = $true)]
        [System.String]$Subtitle
    )

    ## Ask the user to close the app (and any running IntuneWinAppUtil build) and only force closure after 5 minutes.
    $saiwParams = @{
        CheckDiskSpace = $true
        PersistPrompt = $true
        Title = $Title
        Subtitle = $Subtitle
    }
    if ($adtSession.AppProcessesToClose.Count -gt 0)
    {
        $saiwParams.Add('CloseProcesses', $adtSession.AppProcessesToClose)
        $saiwParams.Add('ForceCloseProcessesCountdown', 300)
    }
    Show-ADTInstallationWelcome @saiwParams
}

function Install-ADTDeployment
{
    [CmdletBinding()]
    param
    (
    )

    ##================================================
    ## MARK: Pre-Install
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    Show-AppWelcome -Title 'Intune Win32 App Builder Update' -Subtitle 'Intune Win32 App Builder is being installed or updated. Any package build in progress will be stopped. Please save your work within 5 minutes, or the app will be closed automatically.'

    ## Show Progress Message (with the default message).
    Show-ADTInstallationProgress

    ## <Perform Pre-Installation tasks here>

    Test-RequiredInstallerFiles


    ##================================================
    ## MARK: Install
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    Show-ADTInstallationProgress -StatusMessage "Installing Intune Win32 App Builder $($adtSession.AppVersion)..."
    Install-IntuneWin32AppBuilder

    ## <Perform Installation tasks here>


    ##================================================
    ## MARK: Post-Install
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    ## <Perform Post-Installation tasks here>

    ## No post-install prompt for managed deployment scenarios (SCCM/Intune).
}

function Uninstall-ADTDeployment
{
    [CmdletBinding()]
    param
    (
    )

    ##================================================
    ## MARK: Pre-Uninstall
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    Show-AppWelcome -Title 'Intune Win32 App Builder Uninstall' -Subtitle 'Intune Win32 App Builder is being removed. Any package build in progress will be stopped. Please save your work within 5 minutes, or the app will be closed automatically.'

    ## Show Progress Message (with the default message).
    Show-ADTInstallationProgress

    ## <Perform Pre-Uninstallation tasks here>


    ##================================================
    ## MARK: Uninstall
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    ## Remove every registered version of the app (MSI).
    Remove-IntuneWin32AppBuilder

    ## <Perform Uninstallation tasks here>


    ##================================================
    ## MARK: Post-Uninstallation
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    ## Per-user settings/logs under %LOCALAPPDATA%\XCofinite\IntuneWin32AppBuilder and built packages are left in place.

    ## <Perform Post-Uninstallation tasks here>

    if (Get-IntuneWin32AppBuilder)
    {
        Write-ADTLogEntry -Message "$appDisplayName is still registered as installed. Manual cleanup may be required." -Severity 2
    }
}

function Repair-ADTDeployment
{
    [CmdletBinding()]
    param
    (
    )

    ##================================================
    ## MARK: Pre-Repair
    ##================================================
    $adtSession.InstallPhase = "Pre-$($adtSession.DeploymentType)"

    Show-AppWelcome -Title 'Intune Win32 App Builder Repair' -Subtitle 'Intune Win32 App Builder is being repaired. Any package build in progress will be stopped. Please save your work within 5 minutes, or the app will be closed automatically.'

    ## Show Progress Message (with the default message).
    Show-ADTInstallationProgress

    ## <Perform Pre-Repair tasks here>

    Test-RequiredInstallerFiles


    ##================================================
    ## MARK: Repair
    ##================================================
    $adtSession.InstallPhase = $adtSession.DeploymentType

    if (Get-ADTApplication -ProductCode $appProductCode)
    {
        ## Same version present: MSI repair from the packaged source (reinstalls all files and registry).
        Write-ADTLogEntry -Message "Repairing $appDisplayName $($adtSession.AppVersion) from [$($appFiles.Setup)]."
        Start-ADTMsiProcess -Action Repair -FilePath $appFiles.Setup -RepairFromSource
    }
    else
    {
        ## Not installed (or a different version): perform a normal install/upgrade.
        Install-IntuneWin32AppBuilder
    }

    ## <Perform Repair tasks here>


    ##================================================
    ## MARK: Post-Repair
    ##================================================
    $adtSession.InstallPhase = "Post-$($adtSession.DeploymentType)"

    ## <Perform Post-Repair tasks here>
}


##================================================
## MARK: Initialization
##================================================

# Set strict error handling across entire operation.
$ErrorActionPreference = [System.Management.Automation.ActionPreference]::Stop
$ProgressPreference = [System.Management.Automation.ActionPreference]::SilentlyContinue
Set-StrictMode -Version 1

# Import the module and instantiate a new session.
try
{
    # Import the module locally if available, otherwise try to find it from PSModulePath.
    if (Test-Path -LiteralPath "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1" -PathType Leaf)
    {
        Get-ChildItem -LiteralPath "$PSScriptRoot\PSAppDeployToolkit" -Recurse -File | Unblock-File -ErrorAction Ignore
        Import-Module -FullyQualifiedName @{ ModuleName = "$PSScriptRoot\PSAppDeployToolkit\PSAppDeployToolkit.psd1"; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.8' } -Force
    }
    else
    {
        Import-Module -FullyQualifiedName @{ ModuleName = 'PSAppDeployToolkit'; Guid = '8c3c366b-8606-4576-9f2d-4051144f7ca2'; ModuleVersion = '4.1.8' } -Force
    }

    # Open a new deployment session, replacing $adtSession with a DeploymentSession.
    $iadtParams = Get-ADTBoundParametersAndDefaultValues -Invocation $MyInvocation
    $adtSession = Remove-ADTHashtableNullOrEmptyValues -Hashtable $adtSession
    $adtSession = Open-ADTSession @adtSession @iadtParams -PassThru
}
catch
{
    $Host.UI.WriteErrorLine((Out-String -InputObject $_ -Width ([System.Int32]::MaxValue)))
    exit 60008
}


##================================================
## MARK: Invocation
##================================================

# Commence the actual deployment operation.
try
{
    # Import any found extensions before proceeding with the deployment.
    Get-ChildItem -LiteralPath $PSScriptRoot -Directory | & {
        process
        {
            if ($_.Name -match 'PSAppDeployToolkit\..+$')
            {
                Get-ChildItem -LiteralPath $_.FullName -Recurse -File | Unblock-File -ErrorAction Ignore
                Import-Module -Name $_.FullName -Force
            }
        }
    }

    # Invoke the deployment and close out the session.
    & "$($adtSession.DeploymentType)-ADTDeployment"
    Close-ADTSession
}
catch
{
    # An unhandled error has been caught.
    $mainErrorMessage = "An unhandled error within [$($MyInvocation.MyCommand.Name)] has occurred.`n$(Resolve-ADTErrorRecord -ErrorRecord $_)"
    Write-ADTLogEntry -Message $mainErrorMessage -Severity 3

    Close-ADTSession -ExitCode 60001
}
