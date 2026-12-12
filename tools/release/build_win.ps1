# Release build of PrintBot for Windows x64 (deps + app + portable zip) from a neutral path.
#
#   powershell -ExecutionPolicy Bypass -File tools\release\build_win.ps1 [-Root C:\b\pb] [-Jobs 6] [-EnvScript env.cmd] [-SkipDeps]
#
# The tree is copied to a neutral root (no user profile path), and deps + app are built with
# /d1trimfile (strips the root from __FILE__) and /PDBALTPATH:%_PDB% (no PDB directory).
# -EnvScript: optional .cmd that sets up the VS 2022 x64 environment, perl and pkg-config;
# by default vcvars64.bat of VS 2022 Build Tools is used. -Jobs caps parallelism.
param(
  [string]$Root = 'C:\b\pb',
  [int]$Jobs = 6,
  [string]$EnvScript = '',
  [switch]$SkipDeps
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ($Root -like "$env:USERPROFILE*" -or $Root -match [regex]::Escape($env:USERNAME)) { throw 'Root must not contain the user profile or user name' }
$src = Join-Path $Root 'src'; $deps = Join-Path $Root 'deps-build'; $app = Join-Path $Root 'app-build'; $out = Join-Path $Root 'out'
$destdir = Join-Path $deps 'out'
New-Item -ItemType Directory -Force $Root, $src, $out | Out-Null
function Log($m) { $l = "$(Get-Date -Format HH:mm) $m"; $l; Add-Content (Join-Path $Root 'PROGRESS.txt') $l }
if ($EnvScript) { $envcmd = "call `"$EnvScript`"" } else { $envcmd = 'call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul' }
function RunCmd($cmdline, $logfile) {
  cmd /c "$envcmd && $cmdline > `"$logfile`" 2>&1"
  if ($LASTEXITCODE -ne 0) { Log "FAILED ($LASTEXITCODE): see $logfile"; throw "step failed: $logfile" }
}

Log "sync source -> $src"
Push-Location $repo
$files = git ls-files -co --exclude-standard
foreach ($f in $files) {
  $s = Join-Path $repo $f; if (-not (Test-Path -LiteralPath $s -PathType Leaf)) { continue }
  $d = Join-Path $src $f; $dd = Split-Path $d
  if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Force $dd | Out-Null }
  Copy-Item -LiteralPath $s -Destination $d -Force
}
Pop-Location

$env:CMAKE_BUILD_PARALLEL_LEVEL = "$Jobs"
if (-not $SkipDeps) {
  New-Item -ItemType Directory -Force $deps | Out-Null
  Push-Location $Root   # outside any git work tree: dependency patches apply relative to their own source dir
  Log 'deps: configure'
  RunCmd "cmake -S `"$src\deps`" -B `"$deps`" -G `"Visual Studio 17 2022`" -A x64 -DDESTDIR=`"$destdir`" -DDEP_DEBUG=OFF -DCMAKE_BUILD_TYPE=Release -DDEP_REPRODUCIBLE_PATHS=ON" (Join-Path $Root 'deps_configure.log')
  Log 'deps: build'
  RunCmd "cmake --build `"$deps`" --config Release --target deps -- /m:1 /v:m" (Join-Path $Root 'deps_build.log')
  Pop-Location
  Log 'deps: done'
}

Log 'app: configure'
RunCmd "cmake -S `"$src`" -B `"$app`" -G `"Visual Studio 17 2022`" -A x64 -DCMAKE_PREFIX_PATH=`"$destdir\usr\local`" -DCMAKE_CONFIGURATION_TYPES=Release -DCMAKE_BUILD_TYPE=Release -DSLIC3R_MSVC_COMPILE_PARALLEL=OFF `"-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /GR /EHsc /MP$Jobs`" `"-DCMAKE_C_FLAGS=/DWIN32 /D_WINDOWS /MP$Jobs`" -DBBL_RELEASE_TO_PUBLIC=1 -DBBL_INTERNAL_TESTING=0 -DPRINTBOT_REPRODUCIBLE_PATHS=ON" (Join-Path $Root 'app_configure.log')
Log 'app: build'
RunCmd "cmake --build `"$app`" --config Release -- /m:2 /v:m" (Join-Path $Root 'app_build.log')
Log 'app: package'
& powershell -ExecutionPolicy Bypass -File (Join-Path $src 'tools\release\package_win.ps1') -Src $src -Build $app -Out $out
if ($LASTEXITCODE -ne 0) { throw 'packaging failed' }
Log 'done'
