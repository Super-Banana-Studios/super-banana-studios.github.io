#
# The Windows entry point of the setup line and of every banana update and banana get run.
#
#   & ([scriptblock]::Create((irm https://super-banana-studios.github.io/setup.ps1))) -Repo <owner>/<repo>
#
# This file installs what the starter needs - Git for Windows (which brings bash, git-lfs and
# curl) and the GitHub CLI - and then hands over to setup.sh, which is the one implementation of
# the starter on every system.
#
param(
    [Parameter(Position = 0)] [string] $Repo,
    [Parameter(Position = 1)] [string] $Branch,
    [Parameter(Position = 2)] [string] $Path
)

$contact = 'Ask Ivan Murashka (@imurashka) or Nikolay (@nternovoy).'
$starterUrl = 'https://super-banana-studios.github.io/setup.sh'
$minimumBuild = 19043
$minimumWinget = [version] '1.6'
$appInstallerPage = 'https://apps.microsoft.com/detail/9nblggh4nns1'

function Write-Step([string] $text) {
    Write-Host ''
    Write-Host "==> $text" -ForegroundColor Cyan
}

function Get-MachineArchitecture {
    if ($env:PROCESSOR_ARCHITEW6432) { return $env:PROCESSOR_ARCHITEW6432 }
    return $env:PROCESSOR_ARCHITECTURE
}

function Update-PathFromRegistry {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

# The window this runs in is Windows PowerShell 5.1's, and three of its defaults hurt a person
# watching an install, all measured on a clean Windows 11 machine on 2026-09-14:
#  - QuickEdit: one click in the window selects text and freezes every program writing to the
#    console until Esc, which looks exactly like a hang. Off for the run, restored at the end.
#  - No virtual terminal processing: the colours and progress bars gh, git and Unity draw arrive
#    as literal text such as "[2m". On, and left on - it only helps.
#  - OEM output encoding: a tick mark prints as "?". UTF-8, and left as well.
$consoleSignature = @'
using System;
using System.Runtime.InteropServices;
public static class StarterConsole {
    [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int handle);
    [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr handle, out uint mode);
    [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr handle, uint mode);
}
'@
$originalInputMode = $null

function Set-ConsoleForTheRun {
    try {
        Add-Type -TypeDefinition $consoleSignature -ErrorAction Stop
        $mode = 0
        $stdin = [StarterConsole]::GetStdHandle(-10)
        if ([StarterConsole]::GetConsoleMode($stdin, [ref] $mode)) {
            $script:originalInputMode = $mode
            [void] [StarterConsole]::SetConsoleMode($stdin, ($mode -bor 0x80) -band (-bnot 0x40))
        }
        $stdout = [StarterConsole]::GetStdHandle(-11)
        if ([StarterConsole]::GetConsoleMode($stdout, [ref] $mode)) {
            [void] [StarterConsole]::SetConsoleMode($stdout, $mode -bor 0x4)
        }
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    } catch { }
}

function Restore-Console {
    if ($null -ne $script:originalInputMode) {
        try { [void] [StarterConsole]::SetConsoleMode([StarterConsole]::GetStdHandle(-10), $script:originalInputMode) } catch { }
    }
}

function Install-WingetPackage([string] $id, [string] $label) {
    Write-Step "Installing $label"
    winget install --id $id -e --source winget --scope machine --silent --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) {
        throw "$label did not install (winget exit code $LASTEXITCODE). Approve the Windows prompt if one is waiting, then run the line again."
    }
}

# "v1.9.25200" -> 1.9.25200; $null when winget gives no version this can read.
function Get-WingetVersion {
    try {
        $text = (winget --version 2>$null | Select-Object -First 1) -replace '^v', '' -replace '[-+].*$', ''
        return [version] $text
    } catch {
        return $null
    }
}

function Find-GitBash {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Git\bin\bash.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Git\bin\bash.exe')
    )
    if (${env:ProgramFiles(x86)}) {
        $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Git\bin\bash.exe')
    }
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        $root = Split-Path (Split-Path $git.Source -Parent) -Parent
        $candidates += (Join-Path $root 'bin\bash.exe')
    }
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

try {
    Set-ConsoleForTheRun

    if (-not $Repo) {
        Write-Host 'This line needs to know which project to set up, and it was pasted without that part.'
        Write-Host ''
        Write-Host 'Usage:'
        Write-Host '  & ([scriptblock]::Create((irm <this url>))) -Repo <owner>/<repo> [-Branch <branch>] [-Path <directory>]'
        throw 'Ask the person who onboarded you for the full line - theirs already carries the project.'
    }
    if ($Repo -notmatch '^[^/\s]+/[^/\s]+$') {
        throw "`"$Repo`" is not a repository name. It looks like owner/repository, for example my-org/my-project."
    }

    # Build 19043 is Windows 10 21H1: Unity Hub, the Unity editor and the Unity CLI need it or newer.
    # Every other tool of the line asks for less (winget, Claude Code and Codex 1809, Git for
    # Windows, gh and Node.js any Windows 10). Windows 11 starts at build 22000.
    $architecture = Get-MachineArchitecture
    $version = [Environment]::OSVersion.Version
    if ($architecture -ne 'AMD64' -or $version.Build -lt $minimumBuild) {
        $reason = "This line supports Windows 10 version 21H1 or newer and Windows 11 (x64), Macs with Apple Silicon and Linux (x64). Your machine is Windows $($version.Major).$($version.Minor) build $($version.Build) ($architecture)."
        if ($architecture -eq 'AMD64' -and $version.Major -eq 10) {
            $reason += ' Update Windows in Settings, Windows Update, to Windows 10 22H2, then run the line again.'
        }
        throw $reason
    }

    # A window opened before an earlier run installed Git or the GitHub CLI still has the old
    # PATH, and so does super-banana.cmd started from it: gh looked missing, winget refused to
    # install it again and the line stopped (Windows Sandbox, 2026-10-02). The registry has the
    # current PATH.
    Update-PathFromRegistry
    $needsGit = -not (Find-GitBash)
    $needsGh = -not (Get-Command gh -ErrorAction SilentlyContinue)

    if ($needsGit -or $needsGh) {
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            throw @"
Windows cannot find winget, the installer this line uses. On a machine that has just been set up it can take a few minutes to appear after the first sign-in - wait, open a new PowerShell window and run the line again. If it is still missing, run this once and then run the line again:
  Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe
If that fails too, install App Installer from the Microsoft Store: $appInstallerPage
"@
        }
        # Windows 10 can carry an App Installer from 2021 or 2022 that the Store never updated. A winget
        # before 1.6 reads a retired source or lacks the flags this line passes, and its install
        # fails with a message about neither (winget-cli doc/troubleshooting/README.md).
        $wingetVersion = Get-WingetVersion
        if ($wingetVersion -and $wingetVersion -lt $minimumWinget) {
            try { Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' } catch { }
            throw "winget on this machine is version $wingetVersion, and this line needs $minimumWinget or newer. Update App Installer in the Microsoft Store (the page is opening, or go to $appInstallerPage), then open a new PowerShell window and run the line again."
        }
        Write-Host ''
        Write-Host 'Some of this installs software, which needs administrator rights on this machine.'
        Write-Host 'Windows will ask you to approve a prompt. That is expected.'
        if ($needsGit) { Install-WingetPackage 'Git.Git' 'Git for Windows' }
        if ($needsGh) { Install-WingetPackage 'GitHub.cli' 'the GitHub CLI' }
        Update-PathFromRegistry
    }

    # Git for Windows ships two bash.exe and only bin\bash.exe sets up a PATH where the
    # starter's coreutils exist; usr\bin\bash.exe fails on the first one it calls.
    $bash = Find-GitBash
    if (-not $bash) {
        throw 'Git for Windows is installed but bash.exe is not where it is expected. Open a new PowerShell window and run the line again.'
    }
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw 'The GitHub CLI is installed but Windows does not see it yet. Open a new PowerShell window and run the line again.'
    }
    $starterPath = Join-Path $env:TEMP 'setup-git.sh'
    Invoke-RestMethod -Uri $starterUrl -OutFile $starterPath -ErrorAction Stop
    if (-not (Test-Path $starterPath) -or (Get-Item $starterPath).Length -eq 0) {
        throw "The starter script could not be downloaded from $starterUrl."
    }

    $arguments = @($starterPath, $Repo)
    if ($Branch) { $arguments += @('--branch', $Branch) }
    if ($Path) { $arguments += @('--path', $Path) }

    & $bash $arguments
    if ($LASTEXITCODE -ne 0) {
        Write-Host ''
        Write-Host "Setup stopped (exit code $LASTEXITCODE). The message above says what to do." -ForegroundColor Red
    }
    # The run wrote banana and maybe claude into a folder it put on the user PATH. This window is
    # the person's own, so it picks up that PATH and both commands work here at once, also after a
    # stop whose note says to run banana update: tools/setup.sh sends nobody on Windows to a new
    # terminal.
    $paths = (@([Environment]::GetEnvironmentVariable('Path', 'User'), [Environment]::GetEnvironmentVariable('Path', 'Machine'), $env:Path) -join ';').Split(';')
    $env:Path = ($paths | Where-Object { $_ } | Select-Object -Unique) -join ';'
}
catch {
    # No `exit` anywhere in this file: it runs inside the person's own PowerShell window,
    # and `exit` closes that window rather than this script (measured on 5.1.26100.9444).
    Write-Host ''
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host $contact -ForegroundColor Red
}
finally {
    Restore-Console
}
