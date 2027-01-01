param([string]$Blue='#1d355e',[string]$Red='#8e1d2c',[string]$Gold='#e6bc75',
 [string]$Engine="$env:USERPROFILE\Downloads\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe")
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/../..").Path
$dir=(New-Item -Force -ItemType Directory "$root/.playtest/centered").FullName
$art="$root/godot/art/map"
foreach($id in '000','090','127'){Copy-Item "$art/dec22/$id.png" $dir}
Copy-Item "$art/table/brass.png" $dir
$extract=Start-Process -FilePath $Engine -WindowStyle Hidden -PassThru -Wait -ArgumentList "--headless --log-file `"$dir/render.log`" --path `"$root/godot`" --script `"$PSScriptRoot/extract.gd`" -- `"$dir`""
if($extract.ExitCode){throw "Could not decode source prints"}
Add-Type -AssemblyName System.Drawing
Add-Type -Path "$PSScriptRoot/Cards.cs","$PSScriptRoot/Stamp.cs" -ReferencedAssemblies System.Console,System.Drawing,System.Drawing.Common,System.Drawing.Primitives,System.Private.Windows.Core,System.Private.Windows.GdiPlus
$previous=[Environment]::CurrentDirectory
try {
 [Environment]::CurrentDirectory=$dir
 [Backs]::Render($Blue,$Red,$Gold)
} finally { [Environment]::CurrentDirectory=$previous }

