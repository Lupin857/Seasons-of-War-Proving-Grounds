const assert = require('node:assert/strict');
const test = require('node:test');
const {compare,main} = require('./ai-speed.cjs');

// Synthetic logs only. Never need a playtest directory or Godot for these.
const id = n => n.toString(16).padStart(64,'0');
const line = (label,row) => label+' '+JSON.stringify(row);
const pass = 'PASS development match cost and search coverage';
const header = 'Godot Engine v4.6.2.stable.official.71f334935 - https://godotengine.org\n\n'+
  'ERROR: Failed to read the root certificate store.\n   at: get_system_ca_certificates (platform/windows/os_windows.cpp:2570)';

function speed(us) {
  return [header,...[true,false].map(tree=>line('SPEED_ENGINE',{tree,calls:3,work:5,us,branches:id(+tree)})),
    line('SPEED_MATCH',{us:3*us,seed:538733,rounds:1,swap:false,scores:[11,10],trace:id(2)}),
    'PASS full match speed fixture'].join('\r\n');
}

test('original CLI output and strict path arguments',()=>{
  const result = compare('',speed(100),speed(50));
  assert.deepEqual(result.times.map(t=>t.label),['Hard','Tree','Match']);
  assert.equal(result.times[0].percentSaved,50);
  assert.equal(result.serialHoursAtThisLength,800*150/3.6e9);
  assert.throws(()=>compare('',speed(100),speed(50).replace(id(2),id(9))));
  assert.throws(()=>main(['--openings',__filename,__filename]));
  assert.throws(()=>main(['--bad',__filename,__filename]));
  assert.throws(()=>main(['--match',__filename]));
  assert.throws(()=>compare('--bad',speed(100),speed(50)));
});

function matches(us=100,labels=['tree','hard'],edit=()=>{}) {
  const seats = labels.map((policy,seat)=>({seat,policy,branches:id(seat+1),calls:11,
    work:policy==='tree'?720:60,us:11*us}));
  const policies = [...new Set(labels)].map(policy=>{
    const n = labels.filter(p=>p===policy).length;
    function stats(choices,forced=0) {
      const t = choices ? us : 0;
      const row = {choices:n*choices,forced:n*forced,us:n*choices*t,forced_us:n*forced*us,
        max_us:t,p95_us:t,mean_us:t};
      if(choices) Object.assign(row,{unresolved:0,tree_reserve:0,pass_probes:0,gear_combats:0},
        policy==='tree' ? {samples:72*n*choices,work:72*n*choices,tree_rounds:81*n*choices,probe_trials:0}
          : {samples:4*n*choices,work:6*n*choices,tree_rounds:0,probe_trials:2*n*choices});
      return row;
    }
    return {policy,total:stats(10,1),phases:{draft:stats(2),planning:stats(4),resolve:stats(4),formation:stats(0,1)}};
  });
  const game = {seats:labels,seed:538733,rounds:1,battles:1,goal:1,winner:0,scores:[1,0],trace:id(3),us:24*us};
  edit({seats,policies,game});
  return [header,...seats.map(s=>line('MATCH_SEAT',s)),...policies.map(p=>line('MATCH_POLICY',p)),
    line('MATCH_COST',game),pass].join('\n');
}

test('both seat layouts, forced-only phases and timing changes',()=>{
  for(const seats of [['tree','tree'],['tree','hard'],['hard','tree']]) {
    const result = compare('--match',matches(100,seats),matches(75,seats));
    assert.deepEqual(result.parity.game.seats,seats);
    assert.equal(result.times.at(-1).percentSaved,25);
  }
});

test('match must conserve per-seat work, phase counts, timings and outcome even for two equally bad logs',()=>{
  for(const edit of [
    ({seats})=>seats[0].seat=1,
    ({seats})=>seats[0].work++,
    ({seats})=>seats[0].calls++,
    ({seats})=>seats[0].us++,
    ({seats})=>seats[0].policy='hard',
    ({game})=>game.seats.reverse(),
    ({game})=>game.winner=1,
    ({game})=>game.battles++,
    ({game})=>game.rounds++,
    ({game})=>game.goal=10,
    ({game})=>game.seed=123,
    ({game})=>game.trace='missing',
    ({game})=>game.us=1,
    ({policies})=>policies.pop(),
    ({policies})=>delete policies[0].phases.formation,
    ({policies})=>policies[0].phases.draft.p95_us=102,
    ({policies})=>policies[0].phases.draft.p95_us=90,
    ({policies})=>policies[1].phases.planning.unresolved=-1,
    ({policies})=>policies[0].total.tree_rounds++,
    ({policies})=>policies[1].total.pass_probes++,
  ]) {
    const bad = matches(100,undefined,edit);
    assert.throws(()=>compare('--match',bad,bad),String(edit));
  }
});

test('well-formed but different match records fail comparison',()=>{
  for(const edit of [
    ({seats})=>seats[1].branches=id(8),
    ({game})=>game.trace=id(9),
    ({game})=>game.scores[0]=2,
    ({policies:[p]})=>{p.phases.draft.unresolved++;p.total.unresolved++;},
    ({policies:[p]})=>{p.phases.draft.tree_rounds++;p.phases.planning.tree_rounds--;},
  ]) assert.throws(()=>compare('--match',matches(),matches(100,undefined,edit)),/Different branches/);
});

function openings(workers=0,edit=()=>{},us=100) {
  const rows = Array.from({length:12},(_,i)=>{
    const j = i%3;
    const row = {seed:[261713,346607,508229,716789][Math.floor(i/3)],phase:['draft','planning','shop'][j],
      stamp:i+1,seat:Number(j===1),tree:true,action:[['draft',1],['plan','Shop',3],['pass']][j],
      branches:4,digest:id(i),us};
    if(workers) return {...row,workers,index:i,samples:72};
    row.stats = {samples:72,probe_trials:0,tree_reserve:0,unresolved:0,work:300,
      pass_probes:2,pass_wins:0,pass_unresolved:0,gear_probes:0,gear_worlds:0,gear_combats:0,
      gear_wins:0,gear_unresolved:0,gear_decisive:0};
    return row;
  });
  const batch = {workers,tree:true,jobs:12,us:12*us/(workers||1)+10,job_sum_us:12*us,job_max_us:us};
  edit(rows,batch);
  return [...rows.map(row=>line(workers?'PARALLEL_JOB':'TREE_COST',row)),
    ...(workers ? [line('PARALLEL_BATCH',batch),'PASS parallel opening decision workload'] :
      ['PASS opening decision workload'])].join('\n');
}

test('serial time uses summed choices, threaded time uses batch wall including joins',()=>{
  assert.equal(compare('--openings',openings(),openings(0,undefined,50)).times[0].percentSaved,50);
  for(const n of [1,2,4,6,12]) {
    const result = compare('--openings',openings(),openings(n));
    assert.equal(result.times[0].afterSeconds,(1200/n+10)/1e6);
  }
});

test('parallel benchmark must use exact ordered frequencies, fingerprints and timing accounting',()=>{
  for(const edit of [
    rows=>rows.pop(),
    rows=>rows.reverse(),
    rows=>rows[2].workers=4,
    rows=>rows[2].index=3,
    rows=>rows[2].tree=false,
    rows=>rows[2].phase='planning',
    rows=>rows[2].stamp++,
    rows=>rows[2].seat=1,
    rows=>rows[2].digest=id(13),
    rows=>rows[2].samples++,
    rows=>rows[2].action=['sell',1],
    rows=>rows[2].branches++,
    rows=>rows[2].seed=716789,
    (_,batch)=>batch.jobs=11,
    (_,batch)=>batch.job_max_us++,
    (_,batch)=>batch.job_sum_us++,
    (_,batch)=>batch.us=190,
    (_,batch)=>batch.tree=false,
  ]) assert.throws(()=>compare('--openings',openings(),openings(6,edit)),String(edit));
  assert.throws(()=>compare('--openings',openings(),openings(3)));
  assert.throws(()=>compare('--openings',openings(),openings(0,rows=>rows[2].stats.unresolved++)));
  assert.throws(()=>compare('--openings',openings(1),openings(2)));
  const malformed = openings(0,rows=>rows[1].action=['draft',1]);
  assert.throws(()=>compare('--openings',malformed,malformed));
});

test('duplicated, truncated, mixed or failed logs are rejected',()=>{
  for(const text of [matches().replace(pass,''),matches()+'\n'+pass,matches().replace('MATCH_COST','SPEED_MATCH'),
    'SCRIPT ERROR: invalid\n'+matches(),matches().replace(pass,'ERROR: Thread failed\n'+pass),
    matches().replace('Failed to read the root certificate store.','Other startup error'),
    matches()+'\nFAIL hidden drift',matches().replace('MATCH_SEAT {','MATCH_SEAT {bad')]) {
    assert.throws(()=>compare('--match',matches(),text));
  }
});
