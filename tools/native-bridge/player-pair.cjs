'use strict';
// Read-only consistency checks for a clean export and its matching diagnostic.
// The local records are evidence, not signatures. Recheck hashes when copying.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createHash} = require('node:crypto');
const runPattern = /^run-[a-f0-9]{32}$/;
const scripts = ['client.gd','view.gd','native_rules.gd','rival.gd'];
const patched = ['map_screen.gd','map_lab/sandbox_session.gd'];
const extras = ['package_smoke.gd','package_visibility.gd'];
const checks = ['view_test','host_test','client_test','manual_test','query_test','shift_test','rival_test'];
const passes = [
  'PASS retry preserved the draft and accepted one reply',
  'PASS packaged order and unit concealment',
  'PASS packaged battle, hidden formation, playback and single settlement',
  'PASS canceled starter discarded, retry advanced once to round 2',
  'PASS packaged desktop native session, both sandboxes and rival draft',
  'PASS packaged projection fault stopped input and released once',
  'PASS packaged native game 293 steps 8 battles 8 rounds 8-10'
];
const sha = data => createHash('sha256').update(data).digest('hex').toUpperCase();
const chunk = Buffer.alloc(1024 * 1024);
function plain(file, directory = false) {
  const stat = fs.lstatSync(file);
  assert(directory ? stat.isDirectory() : stat.isFile(), 'Unexpected file type or link: '+file);
  return file;
}
function dir(base, ...parts) {
  return parts.reduce((p, name) => plain(path.join(p,name),true),base);
}
function read(file) { return fs.readFileSync(plain(file),'utf8'); }
function digest(file) {
  const fd = fs.openSync(plain(file),'r');
  const h = createHash('sha256');
  try {
    for (let n; (n = fs.readSync(fd,chunk,0,chunk.length,null));) h.update(chunk.subarray(0,n));
    return h.digest('hex').toUpperCase();
  } finally { fs.closeSync(fd); }
}
function verify(file, expected) {
  assert.equal(digest(file),expected,'Changed file: '+file);
}
function log(file) {
  const text = read(file).replaceAll('\r\n','\n');
  assert.match(text,/^Godot Engine v4\.6\.2\.stable\.official\.71f334935 /);
  assert.doesNotMatch(text,/^\s*(?:FAIL|ERROR: (?!Failed to read the root certificate store\.$))|SCRIPT ERROR|SHADER ERROR|Program crashed|ObjectDB instances leaked|Leaked instance:/im,file);
  return text;
}

function verifySmoke(file) {
  assert.deepEqual(log(file).split('\n').filter(l=>l.startsWith('PASS ')),passes);
}

function session(repo, stage) {
  const id = path.basename(path.dirname(stage.session));
  assert.match(id,runPattern);
  const root = dir(repo,'.playtest','native-bridge',id);
  assert.equal(stage.session,path.join(root,'session.json'));
  verify(stage.session,stage.manifest);
  const m = JSON.parse(read(stage.session));
  assert.deepEqual(m.checks,checks);
  for (const check of checks) assert.match(log(path.join(root,check+'.log')),/^PASS /m);
  for (const [name,hash] of Object.entries(m.sources)) {
    assert.match(name,/^(?:godot|native|tools)\/(?:[\w-]+\/)*[\w-][\w.-]*$/);
    const parts = name.split('/');
    const file = parts.pop();
    verify(path.join(dir(repo,...parts),file),hash);
  }
  for (const key of ['godot/map_catalog.json','godot/catalog.json','tools/native-bridge/bridge.gdextension.in'])
    assert(Object.hasOwn(m.sources,key),'Missing source '+key);
  const native = dir(repo,'native');
  const roots = [native,...['ai','map','combat'].map(name=>dir(native,name))];
  for (const [file,hash] of Object.entries(m.native)) {
    assert(roots.includes(path.dirname(file)) && /^[\w-][\w.-]*\.(gd|hpp|cpp)$/.test(path.basename(file)));
    verify(file,hash);
  }
  for (const folder of roots) for (const file of fs.readdirSync(folder)) {
    if (/\.hpp$/i.test(file)) assert(Object.hasOwn(m.native,path.join(folder,file)),'Unverified header '+file);
  }
  assert(Object.hasOwn(m.native,path.join(native,'map','bridge.cpp')));
  const bundle = dir(root,'session','godot');
  const runtime = {'bridge.dll':m.dll};
  for (const file of scripts) runtime[file] = m.native[path.join(native,'map',file)];
  assert.deepEqual(stage.runtime,runtime);
  for (const [file,hash] of Object.entries(runtime)) verify(path.join(bundle,file),hash);
  const tests = dir(bundle,'tests');
  verify(path.join(tests,'match.trace'),m.reference);
  for (const check of [...checks,'native_rules_test']) {
    const file = check+'.gd';
    verify(path.join(tests,file),m.native[path.join(native,'map',file)]);
  }
  const generated = dir(root,'bridge');
  const catalog = '0x'+sha(['catalog.hpp','map_catalog.hpp'].map(f=>digest(path.join(generated,f))).join('')).slice(0,15);
  assert.equal(m.catalog,catalog);
  assert.equal(stage.catalog,catalog);
  const titles = JSON.parse(read(path.join(repo,'godot','map_catalog.json'))).cards.map(card=>card.name);
  const identity = 'extends RefCounted\nconst FINGERPRINT := '+catalog+'\nconst TITLES := '+JSON.stringify(titles)+'\n';
  const descriptor = read(path.join(repo,'tools/native-bridge/bridge.gdextension.in')).replaceAll('oasis_combat_init','oasis_map_init');
  for (const [file,text] of Object.entries({'identity.gd':identity,'bridge.gdextension':descriptor})) {
    assert.equal(read(path.join(bundle,file)),text);
    assert.equal(stage.inputs[file],sha(text));
  }
  return m.engine;
}

// Compare the copied source trees. Godot generates missing UID sidecars on
// import. Its editor databases and imported cache are not source inputs.
function project(root) {
  const files = new Map();
  function walk(folder, prefix) {
    for (const entry of fs.readdirSync(folder,{withFileTypes:true})) {
      if (['.playtest','.git','export_credentials.cfg'].includes(entry.name)) continue;
      if (!prefix && entry.name === '.godot') continue;
      const file = path.join(folder,entry.name);
      assert(!entry.isSymbolicLink(),'Linked project entry '+file);
      if (entry.isDirectory()) walk(file,prefix+entry.name+'/');
      else files.set(prefix+entry.name,digest(file));
    }
  }
  walk(root,'');
  return files;
}

// Reconstruct the two patched scripts in memory so a changed sandbox base
// cannot pass just because both old exports contain the same patched bytes.
function patchedText(source, patch, name) {
  const lines = source.split(/\r?\n/);
  const block = patch.split('diff --git a/godot/'+name+' b/godot/'+name+'\n')[1]?.split('\ndiff --git ')[0];
  assert(block,'Missing player patch for '+name);
  let count = 0;
  for (const match of block.matchAll(/^@@ -\d+,\d+ \+(\d+),\d+ @@[^\n]*\n((?:^[ +\-].*(?:\n|$))*)/gm)) {
    const start = Number(match[1])-1;
    const body = match[2].split('\n').filter(Boolean);
    const side = sign => body.filter(l=>l[0]!==sign).map(l=>l.slice(1));
    const old = side('+');
    assert.deepEqual(lines.splice(start,old.length,...side('-')),old,'Changed patch base '+name);
    count++;
  }
  assert(count > 0);
  return lines.join('\n');
}

function evidence(output,clean) {
  const exported = log(path.join(output,'export.log'));
  assert.match(exported,/^\[ DONE \] savepack\s*$/m);
  assert(exported.includes('Storing File: res://bridge.gdextension'));
  if (!clean) {
    for (const file of extras) assert(exported.includes('Storing File: res://'+file+'c'));
    verifySmoke(path.join(output,'automated-package_smoke.log'));
    return;
  }
  const startup = log(path.join(output,'automated-desktop.log'));
  assert.doesNotMatch(exported+'\n'+startup,/NativePackageCheck|package_smoke|package_visibility/i);
  for (const scene of ['playtest/desktop','map_lab/map_lab']) {
    const paths = [...exported.matchAll(/Storing File: (res:\/\/\.godot\/exported\/\d+\/export-[a-f0-9]+-(\w+)\.scn)$/gm)]
      .filter(m=>m[2]===path.basename(scene));
    assert.equal(paths.length,1,'Missing scene '+scene);
    assert(exported.includes('res://'+scene+'.tscn.remap') && startup.includes('Loading resource: '+paths[0][1]));
  }
}

function validatePair(repo,cleanRun,diagnosticRun) {
  repo = plain(path.resolve(repo),true);
  const players = dir(repo,'.playtest','native-player');
  const tools = dir(repo,'tools','native-bridge');
  const live = dir(repo,'godot');
  const patch = read(path.join(tools,'player.patch'));
  const config = read(path.join(live,'project.godot'));
  assert.doesNotMatch(config,/^\s*\[autoload\]|NativePackageCheck|package_smoke|package_visibility/im);
  const common = project(live);
  for (const file of common.keys()) assert(!/(^|\/)package_.*\.gd$|\.(dll|gdextension|pck)$/i.test(file));
  const expected = patched.map(name=>patchedText(read(path.join(live,name)),patch.replaceAll('\r\n','\n'),name));
  let original, result, engineHash, templateHash;
  for (const [id,clean] of [[cleanRun,true],[diagnosticRun,false]]) {
    assert.match(id,runPattern);
    const root = dir(players,id);
    const game = dir(root,'godot');
    const output = dir(root,'.playtest');
    const verified = JSON.parse(read(path.join(root,'verified.json')));
    assert.equal(verified.clean,clean);
    const record = path.join(root,'stage.json');
    verify(record,verified.stage);
    const stage = JSON.parse(read(record));
    assert.equal(stage.root,root);
    assert.equal(stage.project,game);
    const {root: ignored,project: ignoredGame,...inputs} = stage;
    if (clean) {
      original = inputs;
      assert.equal(stage.patch,sha(patch));
      assert.equal(stage.screen,common.get('map_screen.gd'));
      assert.deepEqual(Object.keys(stage.inputs).sort(),[...patched,'project.godot','export_presets.cfg','bridge.gdextension','identity.gd'].sort());
      for (const key of ['project.godot','export_presets.cfg']) assert.equal(stage.inputs[key],common.get(key));
      engineHash = session(repo,stage);
    } else assert.deepEqual(inputs,original,'Player inputs differ');
    const editor = dir(root,'editor');
    verify(path.join(editor,'godot.exe'),engineHash);
    const template = dir(editor,'editor_data','export_templates','4.6.2.stable');
    const templateFile = path.join(template,'windows_release_x86_64.exe');
    if (clean) templateHash = digest(templateFile);
    else verify(templateFile,templateHash);
    assert.equal(verified.session,stage.manifest);
    assert.equal(verified.patch,stage.patch);
    assert.deepEqual(verified.inputs,stage.inputs);
    assert.equal(verified.dll,stage.runtime['bridge.dll']);
    const wanted = new Map([...common,...Object.entries(stage.inputs),...Object.entries(stage.runtime)]);
    if (!clean) {
      const diagnostic = config.replaceAll('Oasis - The Bazaar','Oasis - Native Diagnostic')
        .replaceAll('Oasis - Map Playtest','Oasis - Native Diagnostic');
      wanted.set('project.godot',sha(diagnostic+'\r\n[autoload]\r\nNativePackageCheck="*res://package_smoke.gd"\r\n'));
      for (const file of extras) wanted.set(file,digest(path.join(tools,file+'.in')));
    }
    const actual = project(game);
    for (const [name,hash] of wanted) assert.equal(actual.get(name),hash,'Changed staged input '+name);
    for (const name of actual.keys()) assert(wanted.has(name) || (name.endsWith('.uid') && wanted.has(name.slice(0,-4))),'Unexpected staged file '+name);
    for (const [i,name] of patched.entries())
      assert.equal(read(path.join(game,name)).replaceAll('\r\n','\n'),expected[i],'Wrong patched source '+name);
    assert.equal(read(path.join(dir(game,'.godot'),'extension_list.cfg')),'res://bridge.gdextension\n');
    verify(path.join(output,'export.log'),verified.exportLog);
    verify(path.join(output,clean?'automated-desktop.log':'automated-package_smoke.log'),verified.testLog);
    evidence(output,clean);
    const exe = path.join(output,'Oasis-Native.exe'), dll = path.join(output,'bridge.dll');
    verify(exe,verified.exe);
    verify(dll,verified.dll);
    if (clean) result = {exe,dll,exeHash:verified.exe,dllHash:verified.dll};
    else assert.notEqual(result.exeHash,verified.exe,'Clean and diagnostic executables must differ');
  }
  return result;
}
if (require.main === module) {
  assert(process.argv.length === 4 && ['clean','diagnostic'].includes(process.argv[3]));
  evidence(process.argv[2],process.argv[3] === 'clean');
}
module.exports = {validatePair};
