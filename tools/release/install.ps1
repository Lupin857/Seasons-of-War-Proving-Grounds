$ErrorActionPreference = 'Stop'
$version = '4.6.2-stable'
$base = "https://github.com/godotengine/godot-builds/releases/download/$version"
$dir = Join-Path $env:RUNNER_TEMP 'oasis-editor'
New-Item -ItemType Directory -Path $dir | Out-Null
$hashes = (Invoke-RestMethod "$base/SHA512-SUMS.txt") -split "\r?\n"
function Get-GodotArchive([string]$Suffix) {
    $name = "Godot_v$version$Suffix"
    $target = Join-Path $dir $name
    $line = @($hashes | Where-Object { $_ -match ('^[a-fA-F0-9]{128}\s+\*?' + [regex]::Escape($name) + '$') })
    if ($line.Count -ne 1) { throw "Missing checksum for $name" }
    Invoke-WebRequest "$base/$name" -OutFile $target -MaximumRetryCount 2
    if ((Get-FileHash $target -Algorithm SHA512).Hash -ne $line[0].Substring(0,128)) { throw "Checksum mismatch for $name" }
    return $target
}
if ($IsWindows) {
    $editor = Get-GodotArchive '_win64.exe.zip'
    Expand-Archive $editor $dir
    $exe = "$dir/Godot_v$($version)_win64_console.exe"
    $data = $env:APPDATA
    $template = 'windows_release_x86_64.exe'
} elseif ($IsMacOS) {
    $editor = Get-GodotArchive '_macos.universal.zip'
    & ditto -x -k $editor $dir
    if ($LASTEXITCODE) { throw 'Editor extraction failed' }
    $exe = "$dir/Godot.app/Contents/MacOS/Godot"
    $data = "$HOME/Library/Application Support"
    $template = 'macos.zip'
} else { throw 'Unsupported runner' }
$archive = Get-GodotArchive '_export_templates.tpz'
$templates = Join-Path $data "Godot/export_templates/$($version.Replace('-','.'))"
New-Item -ItemType Directory -Force -Path $templates | Out-Null
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
try {
    [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry("templates/$template"), "$templates/$template", $true)
} finally { $zip.Dispose() }
if (!(Test-Path -LiteralPath $exe)) { throw "Missing $exe" }
"GODOT=$exe" | Out-File -Append -Encoding utf8 $env:GITHUB_ENV
