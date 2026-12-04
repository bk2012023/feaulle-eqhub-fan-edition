# Run before the clean installation smoke test, in an unused Windows runner profile.
param([Parameter(Mandatory)][string]$Installer)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$installerFile = (Get-Item -LiteralPath $Installer).FullName
$package = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../package.json') -Raw | ConvertFrom-Json
$product = $package.productName
$releases = @(
    @{ Version='1.0.5'; Name='Feaulle EQ Inform'; File='Feaulle-EQ-Inform-1.0.5-Windows-x64-Setup.exe';
       SHA256='0a1c426a44f09730bac772db84eaab2864a3c13ff7f023148cd5b0192e9c217b' },
    @{ Version='1.0.6'; Name='Feaulle EQhub inform'; File='Feaulle-EQhub-inform-1.0.6-Windows-x64-Setup.exe';
       SHA256='bff99eb59d5e4bb5c67b44f9b756e4b2b3f03917a266c55847c11915e9f224f2' }
)
$downloadBase = 'https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download'
$oldInstallKey = 'HKCU:\Software\Feaulle EQ Inform'
$uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\FeaulleEQInform'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$approvedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$appId = 'Feaulle.EQInform'
$legacyProfile = Join-Path $env:APPDATA 'Feaulle EQ Inform'
$menu = [Environment]::GetFolderPath('Programs')
$names = @($releases | ForEach-Object { $_.Name }) + @($product)
$wsh = New-Object -ComObject WScript.Shell
function Require($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function RegistryValue($Key,$Name) {
    if (Test-Path $Key) { return (Get-Item $Key).GetValue($Name) }
    return $null
}
function CheckProfile($Mode,$Exe,$Version) {
    & node (Join-Path $PSScriptRoot 'upgrade-profile.cjs') $Mode $Exe $legacyProfile $Version
    if ($LASTEXITCODE -ne 0) { throw "$Mode profile check for $Version failed" }
}
function RunInstaller($Path,$Arguments) {
    $process = Start-Process -FilePath $Path -ArgumentList $Arguments -PassThru -Wait
    Require ($process.ExitCode -eq 0) "$Path exited with $($process.ExitCode)"
}
function RequireCleanUser {
    foreach ($item in @($oldInstallKey,$uninstallKey,$legacyProfile)) { Require (-not (Test-Path $item)) "Existing profile/install at $item" }
    foreach ($name in $names) {
        Require (-not (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA "Programs/$name"))) "Existing installation for $name"
        Require (-not (Test-Path -LiteralPath (Join-Path $menu "$name.lnk"))) "Existing shortcut for $name"
    }
    Require ($null -eq (RegistryValue $runKey $appId)) 'An existing startup item is present.'
    Require ($null -eq (RegistryValue $approvedKey $appId)) 'An existing startup preference is present.'
}

Require ($IsWindows -and [Environment]::Is64BitProcess) 'Use a clean 64-bit Windows PowerShell 7 runner.'
RequireCleanUser
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('feaulle-upgrade-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    foreach ($release in $releases) {
        RequireCleanUser
        $oldName = $release.Name
        $oldVersion = $release.Version
        $oldSetup = Join-Path $scratch $release.File
        $url = "$downloadBase/v$oldVersion/$($release.File)"
        & curl.exe --fail --location --retry 3 --silent --show-error --output $oldSetup $url
        Require ($LASTEXITCODE -eq 0) "Download failed for $url"
        Require ((Get-FileHash -LiteralPath $oldSetup -Algorithm SHA256).Hash -eq $release.SHA256) "Checksum mismatch for $oldSetup"

        RunInstaller $oldSetup '/S'
        $installDir = RegistryValue $oldInstallKey 'InstallDir'
        Require ($installDir -eq (Join-Path $env:LOCALAPPDATA "Programs\$oldName")) "Unexpected install directory for $oldVersion"
        $oldExe = Join-Path $installDir "$oldName.exe"
        $newExe = Join-Path $installDir "$product.exe"
        $oldLink = Join-Path $menu "$oldName.lnk"
        $newLink = Join-Path $menu "$product.lnk"
        Require ((RegistryValue $uninstallKey 'DisplayName') -eq $oldName) 'Old product registration missing'
        Require ((RegistryValue $uninstallKey 'DisplayVersion') -eq $oldVersion) 'Old release version differs'
        Require ((Test-Path -LiteralPath $oldExe) -and (Test-Path -LiteralPath $oldLink)) 'Old release installation incomplete'
        Require ($wsh.CreateShortcut($oldLink).TargetPath -eq $oldExe) 'Old Start menu shortcut target differs'
        CheckProfile seed $oldExe $oldVersion
        Require ((RegistryValue $runKey $appId) -eq ('"' + $oldExe + '"')) 'Historical executable did not register startup'
        # Simulate disabling the existing Run entry in Windows Task Manager for one case.
        if ($oldVersion -eq '1.0.6') {
            if (-not (Test-Path $approvedKey)) { New-Item -Path $approvedKey -Force | Out-Null }
            New-ItemProperty -Path $approvedKey -Name $appId -PropertyType Binary -Value ([byte[]](3,0,0,0,0,0,0,0,0,0,0,0)) -Force | Out-Null
        }

        RunInstaller $installerFile '/S'
        Require ((Test-Path -LiteralPath $newExe) -and -not (Test-Path -LiteralPath $oldExe)) 'Executable migration failed'
        Require ((Test-Path -LiteralPath $newLink) -and -not (Test-Path -LiteralPath $oldLink)) 'Start menu migration failed'
        Require ($wsh.CreateShortcut($newLink).TargetPath -eq $newExe) 'Wrong shortcut target'
        Require ((RegistryValue $oldInstallKey 'InstallDir') -eq $installDir) 'Upgrade changed the installation directory'
        Require ((RegistryValue $uninstallKey 'DisplayName') -eq $product) 'Wrong installed-app name'
        Require ((RegistryValue $uninstallKey 'DisplayVersion') -eq $package.version) 'Wrong installed version'
        Require ((RegistryValue $runKey $appId) -eq ('"' + $newExe + '"')) 'Wrong startup command'
        CheckProfile verify $newExe $oldVersion
        if ($oldVersion -eq '1.0.6') {
            Require ((RegistryValue $approvedKey $appId)[0] -eq 3) 'Windows startup approval was reset'
        } else {
            $approval = RegistryValue $approvedKey $appId
            Require ($null -eq $approval -or $approval[0] -in 0,2) 'Windows disabled startup unexpectedly'
        }

        # _?= waits for synchronous uninstall; Windows locks the uninstaller itself until it exits.
        $uninstaller = Join-Path $installDir 'Uninstall.exe'
        RunInstaller $uninstaller "/S _?=$installDir"
        Require (-not (Test-Path -LiteralPath $newLink)) 'Uninstall left a shortcut'
        Require (-not (Test-Path -LiteralPath $newExe)) 'Uninstall left the application'
        Require ($null -eq (RegistryValue $runKey $appId)) 'Uninstall left a startup item'
        Require (Test-Path -LiteralPath $legacyProfile) 'Uninstall removed saved data'
        if (Test-Path -LiteralPath $uninstaller) { Remove-Item -LiteralPath $uninstaller -Force }
        if (Test-Path -LiteralPath $installDir) { [IO.Directory]::Delete($installDir) }
        Remove-Item -LiteralPath $legacyProfile -Recurse -Force
        Remove-ItemProperty -LiteralPath $approvedKey -Name $appId -ErrorAction SilentlyContinue
        RequireCleanUser
        Write-Output "Verified upgrade from published v$oldVersion, including draft, favorite, theme, account cookie and startup."
    }
} finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
