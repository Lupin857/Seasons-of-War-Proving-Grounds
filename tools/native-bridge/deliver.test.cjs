'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');
const {createHash} = require('node:crypto');
const {install,verifyInstalled} = require('./install-player.cjs');
const {deliver} = require('./deliver.cjs');
const ids = ['run-'+'a'.repeat(32),'run-'+'b'.repeat(32)];
const pair = {exe:'clean', dll:'bridge', exeHash:'1'.repeat(64), dllHash:'2'.repeat(64)};

test('verification reads the pair without installing or checking a running match', () => {
  const result = deliver('repo',['verify',...ids],{
    validatePair(repo,...runs) {assert.equal(repo,'repo');assert.deepEqual(runs,ids);return pair;},
    running:assert.fail, install:assert.fail
  });
  assert.equal(result.installed,false);
});
test('bad modes, bad names, active matches and failed validation cannot install', () => {
  const deps = {running:()=>true,validatePair:assert.fail,install:assert.fail};
  for (const args of [['build',...ids],['install',ids[0],ids[0]],['verify','../bad',ids[1]]])
    assert.throws(()=>deliver('repo',args,deps),/two distinct/);
  assert.throws(()=>deliver('repo',['install',...ids],deps),/running/);
  assert.throws(()=>deliver('repo',['install',...ids],{...deps,running:()=>false,
    validatePair(){throw Error('stale DLL');}}),/stale DLL/);
});
test('delivery preserves report root and passes the process guard to the installer', () => {
  const running = ()=>false;
  const result = deliver('repo',['install',...ids],{running,validatePair:()=>pair,
    install(output, input, options) {
      assert.equal(output,path.join('repo','.playtest'));
      assert.equal(options.isRunning,running);
      assert.deepEqual(input,{...pair,version:'native-111111111111-222222222222'});
      return 'ok';
    }});
  assert.equal(result,'ok');
});

test('uppercase export fingerprints survive publication, preflight and interrupted replacement', t => {
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'oasis-delivery-'));
  t.after(()=>fs.rmSync(root,{recursive:true,force:true}));
  const output=path.join(root,'.playtest');
  fs.mkdirSync(output);
  const running=()=>false;
  function fixture(label) {
    const data={};
    for (const key of ['exe','dll']) {
      const bytes=Buffer.from(label+' '+key);
      data[key]=path.join(root,key+'.fake');
      fs.writeFileSync(data[key],bytes);
      data[key+'Hash']=createHash('sha256').update(bytes).digest('hex').toUpperCase();
    }
    return data;
  }
  const first=deliver(root,['install',...ids],{validatePair:()=>fixture('first'),running,install});
  assert.equal(verifyInstalled(output).version,first.version);
  assert.throws(()=>deliver(root,['install',...ids],{validatePair:()=>fixture('second'),running,
    install:(dest,files,opts)=>install(dest,files,{...opts,beforePublish(){throw Error('interrupted');}})
  }),/interrupted/);
  assert.equal(verifyInstalled(output).version,first.version);
});
