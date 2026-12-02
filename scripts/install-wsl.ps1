<#
.SYNOPSIS
    Install NixOS-WSL on Windows and apply this repo's nixos-wsl configuration.

.DESCRIPTION
    1. Checks WSL (needs 2.4.4+ for `wsl --install --from-file`).
    2. Downloads nixos.wsl from the latest NixOS-WSL release (or uses -WslFile).
    3. Installs it as a new distro (-Name, default NixOS).
    4. As root, runs `nixos-rebuild boot --flake <flake>#nixos-wsl`.
    5. Restarts the distro the way NixOS-WSL documents for changing the default
       user (stock image user is `nixos`, ours is `sean`).
    6. Clones this repo to ~/nix-config (pull over https, push over ssh).

    Written in plain ASCII so it also runs under Windows PowerShell 5.1.

.EXAMPLE
    # From a checkout (double-click install-wsl.cmd does the same):
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install-wsl.ps1

.EXAMPLE
    # Use the local checkout (including uncommitted changes) instead of GitHub,
    # under another name so an existing NixOS distro is left alone:
    .\scripts\install-wsl.ps1 -Local -Name NixOS-Test

.EXAMPLE
    # Without a checkout:
    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Seanwanq/nix-config/main/scripts/install-wsl.ps1)))
#>
[CmdletBinding()]
param(
    # WSL distro name.
    [string]$Name = 'NixOS',
    # Folder for the distro's virtual disk. Default: %LOCALAPPDATA%\WSL\<Name>.
    [string]$Location,
    # Use this nixos.wsl instead of downloading the latest release
    # (for example one built with `just wsl-tarball`).
    [string]$WslFile,
    # Build from the checkout this script lives in instead of GitHub.
    [switch]$Local,
    # Flake to build when -Local is not given.
    [string]$Flake = 'github:Seanwanq/nix-config',
    # nixosConfigurations attribute to build.
    [string]$Config = 'nixos-wsl',
    # Default user defined by the configuration (wsl.defaultUser).
    [string]$User = 'sean',
    # Repo cloned to ~/nix-config; pushes go to -PushUrl (ssh via 1Password).
    [string]$RepoUrl = 'https://github.com/Seanwanq/nix-config.git',
    [string]$PushUrl = 'git@github.com:Seanwanq/nix-config.git',
    [switch]$SkipClone,
    # Make the new distro the default for plain `wsl`.
    [switch]$SetDefault
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is very slow with the progress bar
$env:WSL_UTF8 = '1'                         # wsl.exe prints UTF-16 otherwise

function Write-Step([string]$Message) {
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Invoke-Wsl {
    & wsl.exe @args
    if ($LASTEXITCODE -ne 0) { throw "wsl $($args -join ' ') failed (exit code $LASTEXITCODE)" }
}

# Runs a POSIX shell script inside the distro. The script travels base64-encoded
# so neither PowerShell nor wsl.exe can mangle quotes, `$` or line endings.
function Invoke-WslScript {
    param(
        [Parameter(Mandatory)][string]$Script,
        [string]$As = 'root',
        [string[]]$ScriptArgs = @()
    )
    $bytes = [Text.Encoding]::UTF8.GetBytes(($Script -replace "`r`n", "`n"))
    $b64 = [Convert]::ToBase64String($bytes)
    $quoted = ($ScriptArgs | ForEach-Object { "'" + ($_ -replace "'", "'\''") + "'" }) -join ' '
    Invoke-Wsl -d $Name -u $As --exec /bin/sh -lc "echo $b64 | base64 -d | sh -s -- $quoted"
}

function ConvertTo-WslPath([string]$WindowsPath) {
    $full = (Resolve-Path -LiteralPath $WindowsPath).ProviderPath
    if ($full -notmatch '^([A-Za-z]):\\(.*)$') { throw "Cannot map '$full' to /mnt/<drive>." }
    '/mnt/' + $Matches[1].ToLower() + '/' + ($Matches[2] -replace '\\', '/')
}

# --- 1. WSL ------------------------------------------------------------------
Write-Step 'Checking WSL'
$versionText = & wsl.exe --version 2>$null
if ($LASTEXITCODE -ne 0 -or -not $versionText) {
    throw 'WSL is not installed (or only the old inbox version is). In an elevated PowerShell run `wsl --install --no-distribution`, reboot, then run this script again.'
}
$wslVersion = [version](([regex]'\d+\.\d+\.\d+').Match(($versionText | Select-Object -First 1)).Value)
Write-Host "WSL $wslVersion"
if ($wslVersion -lt [version]'2.4.4') {
    Write-Step "WSL $wslVersion is older than 2.4.4, updating"
    Invoke-Wsl --update
}

$existing = @(& wsl.exe --list --quiet 2>$null | ForEach-Object { $_.Trim([char]0, ' ') } | Where-Object { $_ })
if ($existing -contains $Name) {
    throw "A WSL distro named '$Name' already exists. Pick another -Name, or remove it first with ``wsl --unregister $Name`` (this deletes everything inside it)."
}

if (-not $Location) { $Location = Join-Path $env:LOCALAPPDATA "WSL\$Name" }
if ((Test-Path -LiteralPath $Location) -and (Get-ChildItem -LiteralPath $Location -Force | Select-Object -First 1)) {
    throw "Install location '$Location' is not empty. Pass another -Location."
}

$flakeRef = if ($Local) {
    if (-not $PSScriptRoot) { throw '-Local needs the script to be run from a checkout of the repo.' }
    $repoRoot = Split-Path -Parent $PSScriptRoot
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot 'flake.nix'))) { throw "No flake.nix in '$repoRoot'." }
    # CRLF in a .nix file ends up inside generated shell scripts and breaks the build.
    $crlf = @(Get-ChildItem -LiteralPath $repoRoot -Recurse -File -Filter *.nix |
        Where-Object { $_.FullName -notmatch '\\\.git\\' -and [IO.File]::ReadAllText($_.FullName).Contains("`r`n") })
    if ($crlf.Count -gt 0) {
        throw "These files have CRLF line endings: $($crlf.Name -join ', '). In '$repoRoot' run: git add --renormalize . ; then re-checkout with LF (see .gitattributes)."
    }
    # path: copies the folder as-is, so uncommitted changes are included and git is not needed.
    'path:' + (ConvertTo-WslPath $repoRoot) + "#$Config"
} else {
    "$Flake#$Config"
}

# --- 2. nixos.wsl -------------------------------------------------------------
$tempDir = $null
if ($WslFile) {
    $wslImage = (Resolve-Path -LiteralPath $WslFile).ProviderPath
} else {
    $tempDir = Join-Path ([IO.Path]::GetTempPath()) ("nixos-wsl-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempDir | Out-Null
    $wslImage = Join-Path $tempDir 'nixos.wsl'
    $url = 'https://github.com/nix-community/NixOS-WSL/releases/latest/download/nixos.wsl'
    Write-Step "Downloading $url"
    Invoke-WebRequest -Uri $url -OutFile $wslImage -UseBasicParsing
    Write-Host ('{0:N0} MB' -f ((Get-Item -LiteralPath $wslImage).Length / 1MB))
}

try {
    # --- 3. Install -----------------------------------------------------------
    Write-Step "Installing '$Name' to $Location"
    Invoke-Wsl --install --from-file $wslImage --name $Name --location $Location --no-launch

    Write-Step 'First boot (the stock image activates itself once)'
    Invoke-Wsl -d $Name -u root --exec /bin/sh -lc 'true'

    # --- 4. Build the configuration --------------------------------------------
    Write-Step "nixos-rebuild boot --flake $flakeRef (this downloads a lot, it can take a while)"
    Invoke-WslScript -ScriptArgs @($flakeRef) -Script @'
set -eu
export NIX_CONFIG='experimental-features = nix-command flakes
accept-flake-config = true'
nixos-rebuild boot --flake "$1"
'@

    # --- 5. Restart into the new default user ----------------------------------
    # NixOS-WSL "change username": boot (not switch), terminate, run once as root, terminate.
    Write-Step "Restarting '$Name' so the configuration and user '$User' take effect"
    Invoke-Wsl --terminate $Name
    Invoke-Wsl -d $Name -u root --exec /bin/sh -lc 'true'
    Invoke-Wsl --terminate $Name

    $who = (& wsl.exe -d $Name --exec /bin/sh -lc 'id -un' | Select-Object -Last 1).Trim()
    if ($who -ne $User) { throw "Default user is '$who', expected '$User'." }
    Write-Host "Default user: $who"

    # --- 6. Clone the repo -----------------------------------------------------
    if (-not $SkipClone) {
        Write-Step "Cloning $RepoUrl to ~/nix-config"
        Invoke-WslScript -As $User -ScriptArgs @($RepoUrl, $PushUrl) -Script @'
set -eu
if [ -e "$HOME/nix-config" ]; then
  echo "~/nix-config already exists, leaving it alone"
  exit 0
fi
git clone "$1" "$HOME/nix-config"
git -C "$HOME/nix-config" remote set-url --push origin "$2"
'@
    }

    if ($SetDefault) {
        Write-Step "Setting '$Name' as the default distro"
        Invoke-Wsl --set-default $Name
    }
} finally {
    if ($tempDir) { Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Step 'Done'
Write-Host "Open it with:  wsl -d $Name"
Write-Host 'Later updates: cd ~/nix-config && just build-wsl'
