'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const {spawnSync} = require('node:child_process');
const assert = require('node:assert/strict');
const {isDeepStrictEqual} = require('node:util');
const [mode, input, exe] = process.argv.slice(2);
assert(input && ['prepare','check'].includes(mode), 'Use prepare CORPUS or check CORPUS EXECUTABLE');
const dir = path.dirname(input);
const catalog = JSON.parse(fs.readFileSync(input+'.catalog.json','utf8'));
const names = Object.keys(catalog).sort();
const digest = data => crypto.createHash('sha256').update(data).digest('hex');
assert.equal(digest(JSON.stringify(names.map(k=>[k,catalog[k].gear]))),
  'b4d057d9f79f57d0e335ee42b77fa9c11a90d30ebe1ffba43f7a8083086cd7c7',
  'Map roster changed. Audit effects before accepting new names.');
function number(v,min=0,max=10000) {
  assert(Number.isSafeInteger(v) && v>=min && v<=max,'Invalid value '+v);
  return v;
}
assert.equal(catalog['Spineless Recruit'].value,1);
const header = [
  '#pragma once','namespace oasis::combat {',
  'struct Card { const char* name; int power, value, bonus; bool gear; };',
  'inline constexpr Card catalog[] = {',
  ...names.map(n=>{
    const c = catalog[n];
    return '{'+[JSON.stringify(n),number(c.power),number(c.value),number(c.bonus),c.gear].join(',')+'},';
  }), '};','}', ''
].join('\n');
const file = path.join(dir,'catalog.hpp');
if (mode==='prepare') {
  fs.writeFileSync(file,header);
  console.log('Prepared',names.length,'Map definitions');
  process.exit(0);
}
assert.equal(fs.readFileSync(file,'utf8'),header,'Regenerate catalog and recompile first');
const cases = fs.readFileSync(input,'utf8').trim().split(/\r?\n/).map(s=>JSON.parse(s));
const log = fs.readFileSync(input.replace(/\.jsonl$/,'.log'),'utf8');
assert(log.includes('PASS: Wrote ') && !/SCRIPT ERROR|^FAIL:|Program crashed/m.test(log));
const gd = JSON.parse(log.match(/^BENCHMARK (.+)$/m)[1]);
assert.equal(cases.length,gd.cases);
assert.equal(new Set(cases.map(c=>c.id)).size,cases.length);
const payload = [cases.length,gd.samples_usec.length];
for(const {formations} of cases) {
  assert.equal(formations.length,2);
  for(const side of formations) {
    payload.push(number(side.length,0,5));
    for(const u of side) {
      assert.equal(catalog[u.name]?.gear,false);
      const items = u.gear ? [u.gear,...u.extra_gear] : [];
      assert(u.gear || u.extra_gear.length===0);
      payload.push(number(u.map_id,-2147483648,2147483647),JSON.stringify(u.name),number(u.arm),number(u.sh),items.length);
      for(const item of items) {
        assert.equal(catalog[item]?.gear,true);
        payload.push(JSON.stringify(item));
      }
    }
  }
}
const run = spawnSync(path.resolve(exe),[],{
  input:payload.join(' ')+'\n',encoding:'utf8',maxBuffer:128*1024*1024,windowsHide:true,timeout:180000
});
if(run.error) throw run.error;
assert.equal(run.status,0,run.stderr);
const native = JSON.parse(run.stderr);
const actual = run.stdout.trim().split(/\r?\n/).map(s=>JSON.parse(s));
assert.equal(actual.length,cases.length);
const diffs = [];
for(const [index,{id,formations,expected}] of cases.entries()) {
  const {frames,...reference} = expected;
  assert.deepEqual(frames,[]);
  if(!isDeepStrictEqual(actual[index],reference))
    diffs.push({id,formations,expected:reference,actual:actual[index]});
}
fs.writeFileSync(input+'.diff.json',JSON.stringify(diffs,null,2));
const median = values => {
  const a=values.slice().sort((x,y)=>x-y);
  return (a[Math.floor(a.length/2)]+a[Math.floor((a.length-1)/2)])/2;
};
assert.equal(native.samples_usec.length,gd.samples_usec.length);
for(const t of [...native.samples_usec,...gd.samples_usec]) assert(Number.isFinite(t) && t>0);
assert.equal(median(gd.samples_usec),gd.median_usec);
// Cross-check the timed path against the untimed full result comparison.
const checksum = cases.reduce((sum,{expected:e})=>
  sum+1+e.winner+e.left[0]+e.left[1]+Buffer.byteLength(e.reason),0);
if (!diffs.length) assert.equal(native.checksum,checksum*gd.samples_usec.length);
const result = {gd,native,corpus:digest(fs.readFileSync(input)),binary:digest(fs.readFileSync(exe)),
  mismatches:diffs.length,ratio:diffs.length ? null : median(gd.samples_usec)/median(native.samples_usec)};
fs.writeFileSync(input+'.summary.json',JSON.stringify(result,null,2));
console.log(JSON.stringify(result));
if(diffs.length) {
  console.error('First mismatch',JSON.stringify(diffs[0]));
  process.exitCode=1;
}
