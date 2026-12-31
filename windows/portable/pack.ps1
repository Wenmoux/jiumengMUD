# [INPUT]: 已安装的 Windows x64 Release 目录、目标 EXE 路径。
# [OUTPUT]: 含游戏资源、引擎和运行库的便携 EXE。
# [POS]: 只封装 Release。不调用 Flutter、Ninja 或 MSVC。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
param(
    [Parameter(Mandatory)][string]$ReleaseDir,
    [Parameter(Mandatory)][string]$OutputExe
)
$ErrorActionPreference = 'Stop'
$release = (Get-Item -LiteralPath $ReleaseDir).FullName
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputExe)
if ([IO.Path]::GetExtension($output) -ine '.exe') { throw 'OutputExe must end in .exe' }
if (Test-Path -LiteralPath $output) { throw "Output already exists: $output" }
if (-not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($output))) { throw 'Output directory missing' }

foreach ($entry in @('jiumeng.exe', 'flutter_windows.dll', 'flutter_secure_storage_windows_plugin.dll',
    'vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll', 'data/app.so', 'data/icudtl.dat',
    'data/flutter_assets/AssetManifest.bin')) {
    if (-not (Test-Path -LiteralPath (Join-Path $release $entry) -PathType Leaf)) { throw "Missing: $entry" }
}
# 只收集运行时文件。遇到嵌套的旧 Release 直接拒绝，防止混装。
foreach ($dir in (Get-ChildItem -LiteralPath $release -Directory)) {
    if ($dir.Name -ne 'data') { throw "Unexpected runtime directory: $($dir.Name)" }
}
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$icon = Join-Path $PSScriptRoot '../runner/resources/app_icon.ico'
$launcher = Join-Path $PSScriptRoot 'Launcher.cs'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Path]::GetTempFileName()
$pending = Join-Path ([IO.Path]::GetDirectoryName($output)) (([guid]::NewGuid()).ToString('N') + '.tmp.exe')
try {
    $stream = [IO.File]::Open($zip, [IO.FileMode]::Create)
    try {
        $archive = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create)
        try {
            $files = @(Get-Item -LiteralPath (Join-Path $release 'jiumeng.exe'))
            $files += @(Get-ChildItem -LiteralPath $release -File -Filter '*.dll')
            $files += @(Get-ChildItem -LiteralPath (Join-Path $release 'data') -File -Recurse)
            foreach ($file in $files) {
                $name = $file.FullName.Substring($release.TrimEnd('\').Length + 1).Replace('\','/')
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $archive, $file.FullName, $name, [IO.Compression.CompressionLevel]::Fastest)
            }
        } finally { $archive.Dispose() }
    } finally { $stream.Dispose() }
    & $compiler /nologo /codepage:65001 /target:winexe /platform:x64 /optimize+ "/out:$pending" "/win32icon:$icon" `
        "/resource:$zip,release.zip" /r:System.Windows.Forms.dll /r:System.IO.Compression.dll `
        /r:System.IO.Compression.FileSystem.dll $launcher
    if ($LASTEXITCODE -ne 0) { throw 'Launcher compilation failed' }
    [IO.File]::Move($pending, $output)
    Get-FileHash -Algorithm SHA256 -LiteralPath $output
} finally {
    [IO.File]::Delete($zip)
    [IO.File]::Delete($pending)
}
