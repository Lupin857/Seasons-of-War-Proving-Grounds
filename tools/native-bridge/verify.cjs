'use strict';
// Verify a single fresh serial run. Keep the raw logs, including the shadow
// run. Only a native-only replay can supply the "after" timing.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createHash} = require('node:crypto');
const {compare} = require('../ai-speed.cjs');
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const version = 'Godot Engine v4.6.2.stable.official.71f334935 - https://godotengine.org';

function body(raw) {
  const lines = raw.trim().split(/\r?\n/).filter(Boolean);
  assert.equal(lines.shift(), version, 'Unexpected engine build');
  if (lines[0] === 'ERROR: Failed to read the root certificate store.') {
    lines.shift();
    assert.match(lines.shift(), /^\s+at: get_system_ca_certificates \(platform\/windows\/os_windows\.cpp:\d+\)$/);
  }
  assert(!lines.some(l=>/^\s*(Godot Engine|ERROR:|SCRIPT ERROR|Program crashed|FAIL)/.test(l)), 'Unexpected diagnostic');
  return lines;
}

function nativeLog(raw, shadow) {
  const lines = body(raw);
  const tag = /^NATIVE_CALLS ([1-9]\d*) SHADOW ([01])$/.exec(lines.pop());
  assert(tag && Number.isSafeInteger(+tag[1]), 'Missing or invalid bridge call count');
  assert.equal(+tag[2], Number(shadow), 'Wrong shadow mode');
  assert(!lines.some(s=>s.startsWith('NATIVE_CALLS')), 'Duplicate call count');
  return {calls:+tag[1], text:lines.join('\n')};
}

function validateGuards(abi, check) {
  const guard = 'GUARDS 9 packets and 4 in-place catalog changes';
  assert.deepEqual(body(abi), [guard,'MATCHED 8']);
  const lines = body(check);
  assert.equal(lines.length,4);
  assert.deepEqual(lines.slice(0,2), [guard,'MATCHED 1168']);
  assert.equal(lines[3],'PASS full outcomes including losses and discarded gear');
  assert.match(lines[2],/^BRIDGE_COST /);
  const cost = JSON.parse(lines[2].slice('BRIDGE_COST '.length));
  assert.deepEqual(Object.keys(cost).sort(),['calls','cases','gd','native']);
  assert.equal(cost.cases,1160);
  assert.equal(cost.calls,6968);
  function median(arr) {
    assert(Array.isArray(arr) && arr.length===5 && arr.every(t=>Number.isSafeInteger(t) && t>0));
    return [...arr].sort((a,b)=>a-b)[2]/1e6;
  }
  return {matched:1168, timed:cost.cases, medianGodotSeconds:median(cost.gd),
    medianNativeSeconds:median(cost.native),
    timedSeconds:[...cost.gd,...cost.native].reduce((sum,t)=>sum+t,0)/1e6};
}

function workload(control, treatment, kind, shadow) {
  const native = nativeLog(treatment,false);
  const match = kind==='match';
  body(control);
  const result = compare(match?'--match':'--openings',control,native.text);
  if (match) {
    assert.equal(result.parity.game.goal,10);
    assert.deepEqual(result.parity.game.seats,['tree','tree']);
  } else {
    assert.equal(result.parity[0].seed,261713);
    assert.equal(result.parity[0].tree,kind==='tree');
  }
  if (!match) assert.match(native.text,/^TREE_COST /);
  if (kind==='tree') {
    const both = nativeLog(shadow,true);
    assert.match(both.text,/^TREE_COST /);
    assert.equal(both.calls,native.calls,'Shadow missed projected fights');
    compare('--openings',control,both.text);
  }
  const metrics = text => {
    const records = text.split(/\r?\n/);
    if (match) {
      const {total} = JSON.parse(records.find(l=>l.startsWith('MATCH_POLICY ')).slice(13));
      return {decisions:total.choices,forced:total.forced,meanUs:total.mean_us,p95Us:total.p95_us,maxUs:total.max_us};
    }
    const us = records.filter(l=>l.startsWith('TREE_COST ')).map(l=>JSON.parse(l.slice(10)).us).sort((a,b)=>a-b);
    assert.equal(us.length,12);
    return {decisions:us.length,meanUs:Math.round(us.reduce((s,v)=>s+v,0)/us.length),
      p95Us:us[Math.ceil(.95*us.length)-1],maxUs:us.at(-1)};
  };
  return {kind,calls:native.calls,times:result.times,parityHash:hash(JSON.stringify(result.parity)),
    control:metrics(control),native:metrics(native.text)};
}

function verify(dir,flags) {
  assert(flags.every(f=>f==='--hard'||f==='--match') && new Set(flags).size===flags.length);
  const logs = {}, processes = {};
  const read = name=>fs.readFileSync(path.join(dir,name),'utf8');
  function time(label,ext) {
    const raw = read(label+'.'+ext).trim();
    if (raw==='null' && ext==='cpu') return null;
    assert(/^\d+(\.\d+)?$/.test(raw) && Number.isFinite(+raw) && +raw>0,'Invalid timing '+label+'.'+ext);
    return +raw;
  }
  function log(label) {
    const data = read(label+'.log');
    logs[label] = hash(data);
    processes[label] = {wallSeconds:time(label,'wall'),cpuSeconds:time(label,'cpu')};
    // The measured process includes startup. It cannot finish before its own
    // serial workload. Shadow duration is checked but never reported as speed.
    const rows = data.split(/\r?\n/).map(l=>l.trimStart()).filter(l=>/^(TREE_COST|MATCH_COST) /.test(l));
    const us = rows.reduce((sum,l)=>sum+JSON.parse(l.slice(l.indexOf(' ')+1)).us,0);
    assert(us<=processes[label].wallSeconds*1e6,'Clock mismatch '+label);
    return data;
  }
  const oracle = body(log('oracle'));
  assert.equal(oracle.length,2);
  assert.equal(oracle[1],'PASS: Wrote 224 Godot Map combat references.');
  assert.match(oracle[0],/^BENCHMARK /);
  const info = JSON.parse(oracle[0].slice(10));
  assert.deepEqual([info.seed,info.random_cases,info.unit_types,info.gear_types,info.cases],[813697,64,43,12,224]);
  const fights = validateGuards(log('abi'),log('check'));
  assert(fights.timedSeconds<=processes.check.wallSeconds,'Clock mismatch check');
  const frame = nativeLog(log('frame'),true);
  assert.equal(frame.calls,6);
  assert.equal(frame.text,'PASS: projected and recorded combat parity, market slot parity');
  const pairs = [workload(log('before-first'),log('after-first'),'tree',log('shadow'))];
  if (flags.includes('--hard')) pairs.push(workload(log('hard-first'),log('native-hard-first'),'hard'));
  if (flags.includes('--match')) pairs.push(workload(log('before-full'),log('native-full'),'match'));
  return {version,oracleSeed:info.seed,fights,pairs,processes,logs};
}

if(require.main===module) {
  const dir = fs.realpathSync(process.argv[2]);
  const root = fs.realpathSync(path.resolve(__dirname,'../../.playtest/native-bridge'));
  assert(path.dirname(dir)===root && /^run-[a-z0-9-]+$/i.test(path.basename(dir)), 'Use a dedicated run directory');
  const data = verify(dir,process.argv.slice(3));
  fs.writeFileSync(path.join(dir,'result.json'),JSON.stringify(data)+'\n',{flag:'wx'});
  console.log(JSON.stringify({fights:data.fights,workloads:data.pairs.map(p=>[p.kind,p.calls,p.times.at(-1)])}));
}
module.exports = {verify,nativeLog,validateGuards,workload};
