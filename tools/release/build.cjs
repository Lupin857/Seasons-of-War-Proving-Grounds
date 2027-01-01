'use strict';
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const root = path.resolve(__dirname, '../..');
const mac = process.platform === 'darwin';
assert(mac ? process.arch === 'arm64' : process.platform === 'win32' && process.arch === 'x64');
const engine = process.env.GODOT;
assert(engine && path.isAbsolute(engine));
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'oasis-release-'));
const project = path.join(work,'godot');
const output = path.join(work,'package');
const dist = path.join(root,'dist');
const native = fs.existsSync(path.join(root,'native/map'));
const mode = native ? 'Native' : 'Reference';
const label = 'Oasis-' + (mac ? 'macOS-arm64-' : 'Windows-x64-') + mode;
const archive = path.join(dist,label+'.zip');
const app = path.join(output,'Oasis.app');
const windowsExe = path.join(output,'Oasis.exe');
function run(bin,args,cwd=work) {
  execFileSync(bin,args,{cwd,stdio:'inherit',windowsHide:true,timeout:1200000});
}
function godot(binary,args,name) {
  const log = path.join(work,name+'.log');
  run(binary,['--headless','--log-file',log,...args],binary===engine ? project : output);
  const data = fs.readFileSync(log,'utf8');
  assert.match(data,/Godot Engine v4\.6\.2/);
  assert.doesNotMatch(data,/SCRIPT ERROR:|^ERROR:|Failed to load extension/im);
}
console.log('Building '+label);
fs.mkdirSync(output);
fs.mkdirSync(dist,{recursive:true});
assert(!fs.existsSync(archive),'Use a fresh output directory');
fs.cpSync(path.join(root,'godot'),project,{recursive:true,filter:file=>{
  if (['.godot','.git','.playtest','export_credentials.cfg'].includes(path.basename(file))) return false;
  assert(!fs.lstatSync(file).isSymbolicLink(),file);
  return true;
}});
if (native) run(process.execPath,[path.join(__dirname,'native.cjs'),engine,project],root);
else assert(!fs.existsSync(path.join(root,'tools/native-bridge/player.patch')), 'Incomplete native sources');
// A standalone playtest has no adjacent Studio checkout. Keep feedback out
// of the signed app bundle and out of any neighbouring source directory.
const reports = path.join(project,'playtest/reports.gd');
const source = fs.readFileSync(reports,'utf8');
const location = 'repo = OS.get_executable_path().get_base_dir().get_base_dir()';
assert(source.includes(location),'Review standalone feedback storage');
fs.writeFileSync(reports,source.replace(location,'repo = OS.get_user_data_dir()'));
const presetFile = path.join(project,'export_presets.cfg');
const preset = fs.readFileSync(presetFile,'utf8').replace(/\r\n/g,'\n')
  .split(/(?=^\[preset\.\d+\]$)/m).find(p=>p.includes('name="Map Playtest"'));
assert(preset && preset.includes('custom_features="oasis_playtest"'));
if (mac) {
  const common = preset.split(/^\[preset\.\d+\.options\]/m)[0]
    .replace(/^\[preset\.\d+\]/,'[preset.0]').replace('platform="Windows Desktop"','platform="macOS"')
    .replace(/^export_path=.*$/m,'export_path=""').replace(',rival/*.exe','');
  // Official Godot templates supply the universal Mach-O. Thin it before signing.
  fs.writeFileSync(presetFile,common+'[preset.0.options]\napplication/bundle_identifier="com.lupin857.oasis.playtest"\nbinary_format/architecture="universal"\ncodesign/codesign=0\n');
}
// Godot loads the custom theme before importing its font on a clean checkout.
const config = path.join(project,'project.godot');
let settings = fs.readFileSync(config,'utf8');
if (mac) {
  const key = 'textures/vram_compression/import_etc2_astc';
  settings = settings.replace(/^textures\/vram_compression\/import_etc2_astc=.*$/m,'')
    + '\n[rendering]\n'+key+'=true\n';
}
fs.writeFileSync(config,settings.replace(/^theme\/custom=.*$/m,''));
try { godot(engine,['--import'],'import'); }
finally { fs.writeFileSync(config,settings); }
godot(engine,['--export-release','Map Playtest',mac ? app : windowsExe],'export');
const exe = mac ? path.join(app,'Contents/MacOS',execFileSync('plutil',
  ['-extract','CFBundleExecutable','raw','-o','-',path.join(app,'Contents/Info.plist')],
  {encoding:'utf8'}).trim()) : windowsExe;
assert(fs.statSync(exe).size>0);
if (native) assert(fs.existsSync(mac ? path.join(app,'Contents/Frameworks/libbridge.dylib') : path.join(output,'bridge.dll')));
if (mac) {
  run('lipo',[exe,'-thin','arm64','-output',exe]);
  run('chmod',['+x',exe]);
  if (native) run('codesign',['--force','--sign','-',path.join(app,'Contents/Frameworks/libbridge.dylib')]);
  run('codesign',['--force','--sign','-',app]);
  run('codesign',['--verify','--deep','--strict',app]);
}
godot(exe,['--quit-after','12'],'launch');
if (mac) run('ditto',['-c','-k','--keepParent',app,archive]);
else run('7z',['a','-tzip',archive,'*'],output);
assert(fs.statSync(archive).size>0);
console.log('Packaged '+archive);
