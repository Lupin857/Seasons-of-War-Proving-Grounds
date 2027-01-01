'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const {verify, nativeLog, validateGuards, workload} = require('./verify.cjs');

const header = 'Godot Engine v4.6.2.stable.official.71f334935 - https://godotengine.org\r\n';
const guard = header+'GUARDS 9 packets and 4 in-place catalog changes\nMATCHED ';
const abi = guard+'8\n';
const check = guard+'1168\nBRIDGE_COST '+JSON.stringify({cases:1160,calls:6968,
  gd:[12,18,16,14,10],native:[3,3,3,3,2]})+'\nPASS full outcomes including losses and discarded gear';
const tag = (n,shadow)=>'\nNATIVE_CALLS '+n+' SHADOW '+Number(shadow)+'\n';

function choices(us) {
  return header+[261713,346607,508229,716789].flatMap(seed=>
    ['draft','planning','shop'].map((phase,i)=>'TREE_COST '+JSON.stringify({
      seed,phase,us,seat:Number(i===1),tree:true,stamp:seed,digest:'a'.repeat(64),branches:2,
      action:[['draft',1],['plan','Shop',3],['pass']][i],
      stats:{samples:72,probe_trials:0,tree_reserve:0,unresolved:0,work:300,pass_probes:0,pass_wins:0,
        pass_unresolved:0,gear_probes:0,gear_worlds:0,gear_combats:0,gear_wins:0,gear_unresolved:0,gear_decisive:0}
    }))).join('\n')+'\nPASS opening decision workload';
}

test('the bridge call marker is unique, positive and in the requested mode',()=>{
  assert.equal(nativeLog(header+'body'+tag(1,true),true).calls,1);
  for (const end of ['',tag(0,false),tag(1,true),tag(2,false)+tag(2,false),tag(1,false)+'error',
    tag(1.3,false),tag('1e3',false),tag('9007199254740993',false)]) {
    assert.throws(()=>nativeLog(header+'body'+end,false));
  }
});

test('incomplete combat parity and timing evidence cannot pass',()=>{
  assert.equal(validateGuards(abi,check).medianGodotSeconds,14e-6);
  for (const bad of [check.replace('1168','1167'),check.replace('6968','6967'),check.replace('12,18','0,18'),
    check.replace('9 packets','8 packets'),check.replace('4.6.2','4.6.1'),check+'\nERROR: failure']) {
    assert.throws(()=>validateGuards(abi,bad));
  }
});

test('only timed treatment is compared for speed and all three runs must agree',()=>{
  const control=choices(200), treatment=choices(100)+tag(9,false), both=choices(800)+tag(9,true);
  const run=(n,s)=>workload(control,n,'tree',s);
  assert.equal(run(treatment,both).times[0].percentSaved,50);
  assert.throws(()=>run(both,treatment));
  assert.throws(()=>run(header+treatment,both));
  assert.throws(()=>run(treatment,header+both));
  assert.throws(()=>run(treatment,both.replace('CALLS 9','CALLS 7')));
  assert.throws(()=>run(treatment,both.replace('aaaa','baaa')));
  assert.throws(()=>run(treatment.replace('draft",1','draft",2'),both));
  assert.throws(()=>run(treatment.replace('PASS','ERROR: false completion\nPASS'),both));
  assert.throws(()=>workload(control,treatment,'hard'));
});

test('full evidence needs frame calls, fresh clocks and requested optional runs',t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'oasis-bridge-'));
  t.after(()=>fs.rmSync(dir,{force:true,recursive:true}));
  const logs={abi,check,frame:header+'PASS: projected and recorded combat parity, market slot parity'+tag(6,true),
    oracle:header+'BENCHMARK {"seed":813697,"random_cases":64,"unit_types":43,"gear_types":12,"cases":224}\n'+
      'PASS: Wrote 224 Godot Map combat references.',
    'before-first':choices(200),'after-first':choices(100)+tag(9,false),shadow:choices(800)+tag(9,true)};
  const put=(key,value)=>fs.writeFileSync(path.join(dir,key),value);
  for(const [key,log] of Object.entries(logs)) {
    put(key+'.log',log); put(key+'.wall','0.5'); put(key+'.cpu','null');
  }
  assert.equal(verify(dir,[]).processes.check.cpuSeconds,null);
  assert.throws(()=>verify(dir,['--match']));
  assert.throws(()=>verify(dir,['--hard']));
  put('after-first.wall','0.000001');
  assert.throws(()=>verify(dir,[]),/Clock mismatch/);
  put('after-first.wall','0.5');
  put('check.wall','NaN');
  assert.throws(()=>verify(dir,[]));
  put('check.wall','0.5'); put('frame.log',logs.frame.replace('CALLS 6','CALLS 5'));
  assert.throws(()=>verify(dir,[]));
});
