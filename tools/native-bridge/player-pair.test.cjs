'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const {createHash} = require('node:crypto');
const {validatePair} = require('./player-pair.cjs');
const hash = v => createHash('sha256').update(v).digest('hex').toUpperCase();
const id = n => 'run-'+String(n).repeat(32);
const header = 'Godot Engine v4.6.2.stable.official.71f334935 - https://godotengine.org\n';
const smoke = [
  'PASS retry preserved the draft and accepted one reply',
  'PASS packaged order and unit concealment',
  'PASS packaged battle, hidden formation, playback and single settlement',
  'PASS canceled starter discarded, retry advanced once to round 2',
  'PASS packaged desktop native session, both sandboxes and rival draft',
  'PASS packaged projection fault stopped input and released once',
  'PASS packaged native game 293 steps 8 battles 8 rounds 8-10'
];
function fixture(t) {
  const repo = fs.mkdtempSync(path.join(os.tmpdir(),'oasis-pair-'));
  t.after(()=>fs.rmSync(repo,{recursive:true,force:true}));
  const src = path.join(repo,'godot');
  const tools = path.join(repo,'tools','native-bridge');
  const bridge = path.join(repo,'.playtest','native-bridge',id(3));
  const bundle = path.join(bridge,'session','godot');
  const write = (file,data)=>{
    fs.mkdirSync(path.dirname(file),{recursive:true});
    const body = typeof data==='string' ? data : JSON.stringify(data);
    fs.writeFileSync(file,body);
    return hash(body);
  };
  const privateRun = n => path.join(repo,'.playtest','native-player',id(n));
  const config = 'config/name="Oasis - Map Playtest"\n';
  const project = {'project.godot':config,'export_presets.cfg':'preset','art/file.png':'art',
    'map_catalog.json':'{"cards":[{"name":"Test"}]}','catalog.json':'{}'};
  const patch = ['map_screen.gd','map_lab/sandbox_session.gd'].map(name=>{
    project[name]='old\n';
    return 'diff --git a/godot/'+name+' b/godot/'+name+'\n@@ -1,1 +1,1 @@\n-old\n+new\n';
  }).join('');
  for (const [name,body] of Object.entries(project)) write(path.join(src,name),body);
  const patchHash = write(path.join(tools,'player.patch'),patch);
  const catalog = '0x'+hash(['catalog.hpp','map_catalog.hpp'].map(name=>write(path.join(bridge,'bridge',name),name)).join('')).slice(0,15);
  const tests = ['view_test','host_test','client_test','manual_test','query_test','shift_test','rival_test'];
  const m = {engine:hash('engine'),catalog,checks:tests,native:{},dll:hash('dll'),
    reference:write(path.join(bundle,'tests','match.trace'),'trace'),sources:{
      'godot/catalog.json':hash('{}'),'godot/map_catalog.json':hash(project['map_catalog.json']),
      'tools/native-bridge/bridge.gdextension.in':write(path.join(tools,'bridge.gdextension.in'),'oasis_combat_init')
    }};
  const files = {'bridge.dll':'dll','identity.gd':'extends RefCounted\nconst FINGERPRINT := '+catalog+'\nconst TITLES := ["Test"]\n','bridge.gdextension':'oasis_map_init'};
  const runtime = {'bridge.dll':m.dll};
  for (const part of ['client','view','native_rules','rival','native_rules_test',...tests]) {
    const name = part+'.gd';
    const file = path.join(repo,'native','map',name);
    m.native[file]=write(file,name);
    if (part.endsWith('_test')) {
      write(path.join(bundle,'tests',name),name);
      write(path.join(bridge,part+'.log'),header+'PASS '+part);
    } else {
      runtime[name]=hash(name);
      files[name]=name;
    }
  }
  for (const file of ['ai/search.hpp','map/bridge.cpp','combat/resolver.hpp']) {
    const full = path.join(repo,'native',file);
    m.native[full]=write(full,file);
  }
  for (const [name,body] of Object.entries(files)) write(path.join(bundle,name),body);
  const session = path.join(bridge,'session.json');
  const manifest = write(session,m);
  const inputs = {'map_screen.gd':hash('new\n'),'map_lab/sandbox_session.gd':hash('new\n'),
    'project.godot':hash(config),'export_presets.cfg':hash('preset'),
    'identity.gd':hash(files['identity.gd']),'bridge.gdextension':hash(files['bridge.gdextension'])};
  for (const n of [1,2]) {
    const clean = n===1, root=privateRun(n), game=path.join(root,'godot'), out=path.join(root,'.playtest');
    const stage = write(path.join(root,'stage.json'),{root,project:game,session,manifest,catalog,runtime,
      screen:hash('old\n'),patch:patchHash,inputs});
    write(path.join(root,'editor','godot.exe'),'engine');
    write(path.join(root,'editor','editor_data','export_templates','4.6.2.stable','windows_release_x86_64.exe'),'template');
    const tree = {...project,...files,'map_screen.gd':'new\n','map_lab/sandbox_session.gd':'new\n',
      '.godot/extension_list.cfg':'res://bridge.gdextension\n'};
    let exported = header+'Storing File: res://bridge.gdextension\n';
    if (!clean) {
      tree['project.godot']=config.replace('Map Playtest','Native Diagnostic')+'\r\n[autoload]\r\nNativePackageCheck="*res://package_smoke.gd"\r\n';
      for (const file of ['package_smoke.gd','package_visibility.gd']) {
        write(path.join(tools,file+'.in'),file);
        tree[file]=file;
        exported+='Storing File: res://'+file+'c\n';
      }
      write(path.join(out,'automated-package_smoke.log'),header+smoke.join('\n'));
    } else {
      let startup = header;
      for (const scene of ['playtest/desktop','map_lab/map_lab']) {
        const file = 'res://.godot/exported/123/export-abc-'+path.basename(scene)+'.scn';
        exported+='Storing File: '+file+'\nStoring File: res://'+scene+'.tscn.remap\n';
        startup+='Loading resource: '+file+'\n';
      }
      write(path.join(out,'automated-desktop.log'),startup);
    }
    for (const [name,body] of Object.entries(tree)) write(path.join(game,name),body);
    write(path.join(out,'export.log'),exported+'[ DONE ] savepack\n');
    const exe = write(path.join(out,'Oasis-Native.exe'),'player'+n);
    write(path.join(out,'bridge.dll'),'dll');
    const exportLog=hash(fs.readFileSync(path.join(out,'export.log')));
    const testLog=hash(fs.readFileSync(path.join(out,clean?'automated-desktop.log':'automated-package_smoke.log')));
    write(path.join(root,'verified.json'),{clean,session:manifest,patch:patchHash,inputs,stage,exe,dll:m.dll,exportLog,testLog});
  }
  return {repo,clean:privateRun(1),diag:privateRun(2),bridge,check:()=>validatePair(repo,id(1),id(2))};
}

test('returns clean paths and digests only for the ordered pair',t=>{
  const {repo,clean,check}=fixture(t);
  const out = path.join(clean,'.playtest');
  assert.deepEqual(check(),{exe:path.join(out,'Oasis-Native.exe'),dll:path.join(out,'bridge.dll'),exeHash:hash('player1'),dllHash:hash('dll')});
  assert.throws(()=>validatePair(repo,id(2),id(1)));
  assert.throws(()=>validatePair(repo,id(1),id(1)));
  assert.throws(()=>validatePair(repo,'../'+id(1),id(2)));
});
test('rejects stale evidence, output changes, source drift and missing score retry',t=>{
  const {repo,clean,diag,bridge,check}=fixture(t);
  function corrupt(root,file,change = s=>s+' ') {
    const target = path.join(root,file);
    const original = fs.readFileSync(target,'utf8');
    fs.writeFileSync(target,change(original));
    assert.throws(check,file);
    fs.writeFileSync(target,original);
  }
  for (const root of [clean,diag]) {
    for (const file of ['stage.json','.playtest/bridge.dll','.playtest/Oasis-Native.exe','godot/identity.gd','godot/rival.gd','godot/map_screen.gd','godot/project.godot']) corrupt(root,file);
    corrupt(root,'verified.json',s=>s.replace(hash('dll'),hash('other')));
  }
  for (const file of ['tools/native-bridge/player.patch','godot/map_lab/sandbox_session.gd','godot/art/file.png','native/map/bridge.cpp','native/ai/search.hpp']) corrupt(repo,file);
  for (const file of ['session.json','session/godot/bridge.dll','session/godot/tests/match.trace','bridge/catalog.hpp']) corrupt(bridge,file);
  corrupt(diag,'.playtest/automated-package_smoke.log',s=>s.replace(smoke[3],''));
  corrupt(diag,'.playtest/automated-package_smoke.log',s=>s.replace(smoke[5],''));
  corrupt(diag,'.playtest/automated-package_smoke.log',s=>s+'\nEarlier passing log\n');
  corrupt(diag,'.playtest/automated-package_smoke.log',s=>s+'\nSCRIPT ERROR: failure');
  corrupt(clean,'.playtest/export.log',s=>s+'\npackage_smoke.gd');
  corrupt(clean,'.playtest/automated-desktop.log',s=>s.replace('desktop.scn','wrong.scn'));
  corrupt(clean,'godot/project.godot',s=>s+'\n[autoload]\nNativePackageCheck="*res://package_smoke.gd"\n');
  assert.doesNotThrow(check);
  fs.unlinkSync(path.join(bridge,'host_test.log'));
  assert.throws(check);
});
test('rejects linked directories and unexpected inputs',t=>{
  const {repo,clean,check}=fixture(t);
  const extra = path.join(repo,'native/ai/rogue.hpp');
  fs.writeFileSync(extra,'shadow');
  assert.throws(check,/Unverified header/);
  fs.unlinkSync(extra);
  const imported = path.join(clean,'godot','linked');
  fs.symlinkSync(path.join(repo,'godot'),imported,'junction');
  assert.throws(check,/Linked project entry/);
});
