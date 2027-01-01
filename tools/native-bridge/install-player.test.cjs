'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {createHash} = require('node:crypto');
const {install,verifyInstalled} = require('./install-player.cjs');
const stamp = 'abcdef1-local 20261229-204300\r\n';
const idle = {isRunning:()=>false};
const hash = text => createHash('sha256').update(text).digest('hex');
const exe = 'Oasis-Playtest.exe', dll = 'bridge.dll', build = 'build.txt';
const receipt = 'native-playtest.json', lock = 'native-playtest.lock';
const read = file => fs.readFileSync(file,'utf8');

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(),'oasis-installer-'));
  t.after(()=>fs.rmSync(root,{recursive:true,force:true}));
  const output = path.join(root,'.playtest');
  fs.mkdirSync(output);
  const file = name => path.join(output,name);
  const stage = file('fixture');
  fs.mkdirSync(stage);
  function bundle(version) {
    const src = path.join(stage,version);
    fs.mkdirSync(src);
    const e = path.join(src,'Oasis-Native.exe'), d = path.join(src,dll);
    fs.writeFileSync(e,'exe '+version);
    fs.writeFileSync(d,'dll '+version);
    return {exe:e,dll:d,exeHash:hash(read(e)).toUpperCase(),dllHash:hash(read(d)),version};
  }
  const snapshot = (dir=output) => Object.fromEntries([exe,dll,build,receipt].map(name=>{
    const f = path.join(dir,name);
    return [name,fs.existsSync(f) ? read(f) : null];
  }));
  return {output,file,bundle,snapshot};
}

test('legacy and native backups retain exactly the previous set, exe appears last',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  fs.writeFileSync(file(exe),'legacy');
  fs.writeFileSync(file(build),stamp);
  fs.writeFileSync(file('playtest.log'),'untouched');
  const old = snapshot(), a = bundle('native-1');
  const first = install(output,a,{...idle,beforePublish(){
    assert.equal(fs.existsSync(file(exe)),false);
    assert.equal(read(file(dll)),'dll native-1');
    assert.throws(()=>install(output,a,idle),{code:'EEXIST'});
  }});
  assert.deepEqual(snapshot(first.backup),old);
  const {backup,...record} = first;
  assert.deepEqual(JSON.parse(read(file(receipt))),record);
  assert.deepEqual(verifyInstalled(output),record);
  assert.equal(read(file(exe)),read(a.exe));
  assert.equal(read(file(build)),'native-1\n');
  const prev = snapshot();
  const second = install(output,bundle('native-2'),idle);
  assert.deepEqual(snapshot(second.backup),prev);
  assert.equal(read(file('playtest.log')),'untouched');
  assert.equal(fs.existsSync(file(lock)),false);
});

test('running, unknown, and late startup all preserve the previous build',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  fs.writeFileSync(file(exe),'old');
  fs.writeFileSync(file(build),stamp);
  const old = snapshot(), a = bundle('a');
  assert.throws(()=>install(output,a),/isRunning/);
  assert.throws(()=>install(output,a,{isRunning:()=>undefined}),/unknown/);
  for (const when of [1,2,3,4]) {
    let calls = 0;
    assert.throws(()=>install(output,a,{isRunning(target){
      assert.equal(target,file(exe));
      return ++calls === when;
    }}),/running/);
    assert.equal(calls,when);
    assert.deepEqual(snapshot(),old);
  }
});

test('injected failure restores fresh, legacy and native sets without leftover lock',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  const a = bundle('a'), b = bundle('b');
  function fail() {
    const old = snapshot(), contents = fs.readdirSync(output);
    assert.throws(()=>install(output,b,{...idle,beforePublish(){throw Error('injected');}}),/injected/);
    assert.deepEqual(snapshot(),old);
    assert.deepEqual(fs.readdirSync(output),contents);
  }
  fail();
  fs.writeFileSync(file(exe),'legacy');
  fs.writeFileSync(file(build),stamp);
  fail();
  install(output,a,idle);
  fail();
});

test('refuses unrecognized DLL, modified pair, invalid hashes, version and lock',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  const a = bundle('a');
  for (const edit of [{dllHash:hash('bad')},{exeHash:'abc'},{version:'a\nb'}])
    assert.throws(()=>install(output,{...a,...edit},idle),/Hash mismatch|Invalid build/);
  fs.writeFileSync(file(dll),'unowned');
  assert.throws(()=>install(output,a,idle),/Unknown DLL/);
  assert.equal(read(file(dll)),'unowned');
  fs.unlinkSync(file(dll));
  assert.equal(install(output,a,idle).backup,null);
  for (const name of [dll,exe,build,receipt]) {
    const original = read(file(name));
    fs.writeFileSync(file(name),'modified');
    const old = snapshot();
    assert.throws(()=>verifyInstalled(output));
    assert.throws(()=>install(output,a,idle));
    assert.deepEqual(snapshot(),old);
    fs.writeFileSync(file(name),original);
  }
  fs.mkdirSync(file(lock));
  assert.throws(()=>verifyInstalled(output),/locked/);
  assert.throws(()=>install(output,a,idle),{code:'EEXIST'});
  assert.ok(fs.existsSync(file(lock)));
});

test('rejects linked parent, output and destination without touching target',t=>{
  const {output,file,bundle} = fixture(t);
  const a = bundle('a'), alias = file('alias');
  fs.symlinkSync(path.dirname(a.exe),alias,'junction');
  assert.throws(()=>install(alias,a,idle),/linked/);
  assert.throws(()=>install(output,{...a,dll:path.join(alias,dll)},idle),/linked/);
  fs.symlinkSync(path.dirname(a.exe),file(build),'junction');
  assert.throws(()=>install(output,a,idle),/linked/);
  assert.equal(read(a.dll),'dll a');
});

test('launcher rejects missing DLL and installation refuses incomplete or unidentified files',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  const a = bundle('a');
  fs.writeFileSync(file(build),stamp);
  assert.throws(()=>install(output,a,idle),/Incomplete legacy/);
  fs.unlinkSync(file(build));
  fs.writeFileSync(file(exe),'legacy');
  assert.throws(()=>install(output,a,idle),/Incomplete legacy/);
  fs.writeFileSync(file(build),'unidentified');
  assert.throws(()=>install(output,a,idle),/Unknown legacy/);
  fs.writeFileSync(file(build),'abcdef1 20261229-204300\n');
  install(output,a,idle);
  fs.unlinkSync(file(dll));
  const old = snapshot();
  assert.throws(()=>verifyInstalled(output),/bridge\.dll/);
  assert.throws(()=>install(output,a,idle),/incomplete native/);
  assert.deepEqual(snapshot(),old);
});

test('drift during publication rolls back and blocked recovery preserves backup and lock',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  install(output,bundle('initial'),idle);
  const old = snapshot(), b = bundle('b');
  assert.throws(()=>install(output,b,{...idle,beforePublish(){
    fs.writeFileSync(file(dll),'damaged');
  }}),/Hash mismatch/);
  assert.deepEqual(snapshot(),old);
  assert.throws(()=>install(output,b,{...idle,beforePublish(){
    fs.writeFileSync(file(exe),'unexpected');
  }}),/Rollback interrupted/);
  assert.equal(read(file(exe)),'unexpected');
  const backup = fs.readdirSync(output).find(n=>n.startsWith('native-backup-'));
  assert.deepEqual(snapshot(file(backup)),old);
  assert.throws(()=>verifyInstalled(output),/locked/);
});

test('unsupported link creation fails before withdrawing the launcher',t=>{
  const {output,file,bundle,snapshot} = fixture(t);
  fs.writeFileSync(file(exe),'legacy');
  fs.writeFileSync(file(build),stamp);
  const old = snapshot();
  t.mock.method(fs,'linkSync',()=>{ throw Error('unsupported'); });
  assert.throws(()=>install(output,bundle('a'),idle),/unsupported/);
  assert.deepEqual(snapshot(),old);
  assert.equal(fs.existsSync(file(lock)),false);
});
