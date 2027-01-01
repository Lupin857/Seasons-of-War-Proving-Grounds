'use strict';
// Native Map release adapter. Run only against a disposable copy of godot/.
// Keep the ABI checks, reference fixtures and player integration shared with
// test-native-bridge.ps1 -Session and stage-native-player.ps1.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createHash, randomBytes} = require('node:crypto');
const {spawnSync} = require('node:child_process');
const {join} = path;
const repo = fs.realpathSync.native(join(__dirname, '../..'));
const [engine, project] = process.argv.slice(2);
assert(engine && project && path.isAbsolute(engine) && path.isAbsolute(project),
  'Use node tools/release/native.cjs ABSOLUTE_EDITOR ABSOLUTE_STAGE/godot');
const win = process.platform === 'win32';
assert(win ? process.arch === 'x64' : process.platform === 'darwin' && process.arch === 'arm64');
const stage = fs.realpathSync.native(project);
assert(path.basename(stage) === 'godot' && stage !== fs.realpathSync.native(join(repo, 'godot'))
  && !fs.existsSync(join(stage, '.godot')), 'Expected a clean, separate godot directory');
const run = join(repo, '.playtest', 'native-bridge', 'run-' + randomBytes(16).toString('hex'));
const bridge = join(run, 'bridge');
const abi = join(bridge, 'godot');
const fixture = join(run, 'session', 'godot');
const corpus = join(bridge, 'oracle.jsonl');
const source = file => join(repo, 'native', file);
const template = file => join(repo, 'tools/native-bridge', file);
const read = file => fs.readFileSync(file, 'utf8');
const write = (file, data) => fs.writeFileSync(file, data, {flag:'wx'});
const copy = (a,b) => fs.copyFileSync(a,b,fs.constants.COPYFILE_EXCL);
const hash = data => createHash('sha256').update(data).digest('hex').toUpperCase();
function command(exe, args, cwd = repo, env = process.env) {
  const result = spawnSync(exe, args, {cwd, env, windowsHide:true, encoding:'utf8',
    maxBuffer:8*1024*1024, timeout:600000});
  if (result.error) throw result.error;
  const log = result.stdout + result.stderr;
  process.stdout.write(log);
  assert.equal(result.status, 0, path.basename(exe) + ' failed');
  return log;
}
let call = 0;
function godot(cwd, ...args) {
  const log = command(engine, ['--headless','--audio-driver','Dummy',
    '--log-file',join(run, 'check-'+(++call)+'.log'), ...args], cwd);
  assert(!/SCRIPT ERROR|SHADER ERROR|Program crashed|^FAIL|Invalid search action|Illegal sampled response|^ERROR: (?!Failed to read the root certificate store\.\r?$)/m.test(log),
    'Godot diagnostic failure');
  return log;
}
function test(name, ...flags) {
  console.log('Checking', name);
  const log = godot(fixture, '--script', 'res://tests/'+name+'.gd', '--', ...flags);
  assert.match(log, /^PASS[: ]/m);
}

// No editor caches, user data, traces or diagnostic scripts enter the export.
for (const dir of [abi,fixture]) {
  for (const part of ['tests','map']) fs.mkdirSync(join(dir,part), {recursive:true});
  write(join(dir,'project.godot'), 'config_version=5\n[application]\nconfig/name="Oasis Native Diagnostics"\n');
  for (const folder of ['', 'map', 'tests']) {
    for (const file of fs.readdirSync(join(stage,folder))) {
      // The old shop has its own rival_test.gd. Only Map fixtures belong here.
      if (folder === 'tests' && !file.startsWith('map_')) continue;
      if (/\.(gd|json)$/.test(file)) copy(join(stage,folder,file),join(dir,folder,file));
    }
  }
}
test('map_native_combat_test', '--output='+corpus, '--seed=813697', '--count=64', '--repeats=1');
for (const flag of ['--dump-gdextension-interface','--dump-extension-api']) godot(run,flag);
for (const file of ['gdextension_interface.h','extension_api.json']) copy(join(run,file),join(abi,file));
command(process.execPath,[template('prepare.cjs'),bridge,corpus,'--session']);
command(process.execPath,[join(repo,'tools/native-map-catalog.cjs'),join(bridge,'map_catalog.hpp')]);
const combined = ['catalog.hpp','map_catalog.hpp'].map(f => hash(fs.readFileSync(join(bridge,f)))).join('');
const identity = '0x'+hash(combined).slice(0,15);
const titles = JSON.parse(read(join(stage,'map_catalog.json'))).cards.map(c => c.name);
write(join(fixture,'identity.gd'), 'extends RefCounted\nconst FINGERPRINT := '+identity+
  '\nconst TITLES := '+JSON.stringify(titles)+'\n');

// Use an isolated include tree so the Windows-only export attribute in older
// native snapshots can be adapted without touching the trusted source tree.
const tree = join(run,'native');
fs.cpSync(join(repo,'native'),tree,{recursive:true});
if (!win) {
  const header = join(tree,'packed_bridge.hpp');
  fs.writeFileSync(header,read(header).replace('extern "C" __declspec(dllexport)',
    'extern "C" __attribute__((visibility("default")))'));
}
const lib = win ? 'bridge.dll' : 'libbridge.dylib';
const out = join(fixture,lib);
const compiler = process.env.OASIS_ZIG;
command(compiler || 'clang++', [...(compiler ? ['c++'] : []), '-std=c++17','-O3','-DNDEBUG',
  ...(win ? ['-shared'] : ['-dynamiclib','-arch','arm64','-Wl,-install_name,@rpath/'+lib]),
  '-DOASIS_CATALOG_SHA60='+identity,'-I',bridge,join(tree,'map/bridge.cpp'),'-o',out],run);
const descriptor = read(template('bridge.gdextension.in')).replace('oasis_combat_init','oasis_map_init');
write(join(fixture,'bridge.gdextension'),win ? descriptor :
  descriptor.replace('windows.x86_64 = "res://bridge.dll"','macos = "res://libbridge.dylib"'));

// Generate the full differential trace before enabling the extension.
fs.mkdirSync(join(run,'session/.playtest/native-map'),{recursive:true});
copy(source('ai/match.gd'),join(fixture,'tests/match.gd'));
test('match');
copy(join(run,'session/.playtest/native-map/match.trace'),join(fixture,'tests/match.trace'));
const runtime = ['client.gd','view.gd','native_rules.gd','rival.gd'];
for (const file of runtime) copy(source('map/'+file),join(fixture,file));
const checks = ['view_test','host_test','client_test','manual_test','query_test','shift_test','rival_test'];
for (const name of ['native_rules_test',...checks])
  copy(source('map/'+name+'.gd'),join(fixture,'tests/'+name+'.gd'));
fs.mkdirSync(join(fixture,'.godot'),{recursive:true});
write(join(fixture,'.godot/extension_list.cfg'),'res://bridge.gdextension\n');
for (const name of checks) test(name);

for (const file of [...runtime, lib,'identity.gd','bridge.gdextension']) copy(join(fixture,file),join(stage,file));
const parent = path.dirname(stage);
for (const file of ['map_screen.gd','map_lab/sandbox_session.gd']) {
  const target = join(stage,file);
  fs.writeFileSync(target,read(target).replace(/\r\n/g,'\n'));
}
const patch = join(run,'player.patch');
write(patch,read(template('player.patch')).replace(/\r\n/g,'\n'));
command('git',['apply',patch],parent,
  {...process.env,GIT_CEILING_DIRECTORIES:path.dirname(parent)});
assert.match(read(join(stage,'map_screen.gd')), /NativeRules\.new\(/);
console.log('PASS native playtest staging', lib, identity);
