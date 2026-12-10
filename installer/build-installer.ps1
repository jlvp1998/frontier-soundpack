# Builds installer\build\MUSHclient-Setup.exe and installer\build\mushclient-version.txt
# from what is COMMITTED in this repo (git HEAD), without the sounds.
# Usage (from anywhere):  powershell -NoProfile -ExecutionPolicy Bypass -File installer\build-installer.ps1
#
# Before a new release:
#   1. Build MUSHclient.exe (C:\mushclient, MSBuild Release/Win32 -> WinRel\MUSHclient.exe), copy it here, commit.
#   2. Raise the number in installer\version.txt and write what's new in installer\whatsnew.txt (one line each).
#   3. Commit + push, run this script, then installer\publish.sh (in Git Bash).
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Split-Path $here -Parent
$build = Join-Path $here 'build'
$stage = Join-Path $build 'stage'

$version = (Get-Content -LiteralPath (Join-Path $here 'version.txt') -TotalCount 1).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "installer\version.txt must hold a version like 1.1.0 (it has '$version')" }

# warn if the exe here isn't the committed one (the installer is built from HEAD)
$dirty = git -C $root status --porcelain -- MUSHclient.exe
if ($dirty) { Write-Warning "MUSHclient.exe here differs from the committed one (normal if it is running and the new one was committed with git hash-object). The installer uses the COMMITTED one." }

if (Test-Path -LiteralPath $build) { Remove-Item -LiteralPath $build -Recurse -Force }
[void](New-Item -ItemType Directory -Path $stage -Force)

# everything in git except the sounds, the Mudlet package and this installer folder
$tar = Join-Path $build 'stage.tar'
git -C $root archive --format=tar -o $tar HEAD -- . ':(exclude)worlds/frontier/sounds' ':(exclude)mudlet' ':(exclude)installer' ':(exclude).gitattributes' ':(exclude).gitignore'
if ($LASTEXITCODE -ne 0) { throw 'git archive failed' }
& (Join-Path $env:SystemRoot "System32\tar.exe") -xf $tar -C $stage   # Windows tar (Git Bash tar reads C: as a host)
if ($LASTEXITCODE -ne 0) { throw 'tar failed' }
Remove-Item -LiteralPath $tar -Force

# the version MUSHclient.exe reads to see if it is up to date
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $stage 'client-version.txt'), "$version`r`n", $utf8)

# the file the updater downloads: version on line 1, what's new after it
$news = @()
$wn = Join-Path $here 'whatsnew.txt'
if (Test-Path -LiteralPath $wn) { $news = @(Get-Content -LiteralPath $wn | Where-Object { $_.Trim() }) }
[IO.File]::WriteAllLines((Join-Path $build 'mushclient-version.txt'), [string[]](@($version) + $news), $utf8)

$iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 not found. Install it from https://jrsoftware.org/isdl.php' }

& $iscc /Q "/DAppVersion=$version" "/DStagingDir=$stage" "/DOutDir=$build" (Join-Path $here 'MUSHclient.iss')
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup compile failed' }

$exe = Join-Path $build 'MUSHclient-Setup.exe'
Write-Host ("Installer: {0} ({1:N1} MB), version {2}" -f $exe, ((Get-Item $exe).Length / 1MB), $version)
