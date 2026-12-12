# Package the PrintBot portable zip (x64).
#   package_win.ps1 -Src <source dir> -Build <app build dir> -Out <output dir>
# Bundles the exe/dlls (no .pdb/.lib), the MSVC runtime (app-local), resources and license.
# Third-party *prebuilt* DLLs we do not compile (FFmpeg from bambulab/ffmpeg_prebuilts) carry
# their builder's absolute source paths; those are neutralised in place with scrub_paths.py.
param([Parameter(Mandatory)][string]$Src, [Parameter(Mandatory)][string]$Build, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$ver = (Select-String -Path (Join-Path $Src 'version.inc') -Pattern 'set\(PRINTBOT_VERSION "(.*)"\)').Matches[0].Groups[1].Value
$name = "PrintBot-$ver-windows-x64"
New-Item -ItemType Directory -Force $Out | Out-Null
$stageRoot = Join-Path $Out 'stage'; $stage = Join-Path $stageRoot $name; $zip = Join-Path $Out "$name.zip"
if (Test-Path $stageRoot) { Remove-Item -Recurse -Force $stageRoot }
if (Test-Path $zip) { Remove-Item -Force $zip }
New-Item -ItemType Directory -Force $stage | Out-Null
$bin = Join-Path $Build 'src\Release'
Get-ChildItem $bin -File | Where-Object { $_.Extension -in '.exe', '.dll' } | Copy-Item -Destination $stage
$crt = Get-Item 'C:\Program Files (x86)\Microsoft Visual Studio\2022\*\VC\Redist\MSVC\*\x64\Microsoft.VC143.CRT' | Sort-Object FullName | Select-Object -Last 1
"CRT: $($crt.Parent.Parent.Name)"
Copy-Item (Join-Path $crt.FullName '*.dll') $stage
Copy-Item -Recurse (Join-Path $Src 'resources') (Join-Path $stage 'resources')
Copy-Item (Join-Path $Src 'LICENSE') (Join-Path $stage 'LICENSE.txt')
# prebuilt FFmpeg: neutralise "<drive>:/Users/<name>/.../FFmpeg-n7.0.2/" source prefixes
$ff = Get-ChildItem $stage -Filter '*.dll' | Where-Object { $_.Name -match '^(avcodec|avutil|avformat|swscale|swresample)-' } | ForEach-Object FullName
if ($ff) { & python (Join-Path $Src 'tools\release\scrub_paths.py') --prefix '[A-Za-z]:[/\\]Users[/\\][^/\\\x00]+[/\\](?:[^/\\\x00]+[/\\])*?FFmpeg-n[0-9.]+[/\\](?:FFmpeg-n[0-9.]+[/\\])?' @ff
  if ($LASTEXITCODE -ne 0) { throw 'scrub failed' } }
@"
PrintBot $ver for Windows x64 (portable)

Run bambu-studio.exe to start PrintBot.
MCP relay: print_bot-mcp.exe (see the project README for MCP client setup).

This build is not code-signed; Windows SmartScreen may warn on first launch
(More info > Run anyway).
"@ | Set-Content -Encoding ascii (Join-Path $stage 'README.txt')
Push-Location $stageRoot
tar -a -c -f $zip $name
Pop-Location
Get-Item $zip | Select-Object Name, Length
(Get-FileHash -Algorithm SHA256 $zip).Hash.ToLower()
