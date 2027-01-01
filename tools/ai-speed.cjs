// node tools/ai-speed.cjs [--match|--openings] before.log after.log
// --openings expects the serial baseline first and a serial or threaded run second.
// Prove equivalent work first. Timings never enter the parity comparison.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const hash = value => assert.match(value,/^[a-f0-9]{64}$/);
const sum = (rows,k) => rows.reduce((n,r)=>n+(r[k]??0),0);
const fields = (row,keys) => assert.deepEqual(Object.keys(row).sort(),keys.split(' ').sort());
function counts(row,keys,min=0) {
  for(const k of keys.split(' ')) assert(Number.isSafeInteger(row[k]) && row[k]>=min,`Invalid ${k}`);
}
const omitTime = ({us,...rest})=>rest;

// Accept only known records. Godot on Windows may report a missing CA store
// on startup even in headless offline tests. No other ERROR is expected.
function records(text) {
  const lines = text.split(/\r?\n/).map(line=>line.trim()).filter(Boolean);
  if(/^Godot Engine v[\w.\-]+ - https:\/\/godotengine\.org$/.test(lines[0])) lines.shift();
  if(lines[0]==='ERROR: Failed to read the root certificate store.') {
    lines.shift();
    assert.match(lines.shift(),/^at: get_system_ca_certificates \(platform\/windows\/os_windows\.cpp:\d+\)$/);
  }
  const pass = lines.pop();
  function take(label) {
    assert(lines[0]?.startsWith(label+' '),`Expected ${label}`);
    const row = JSON.parse(lines.shift().slice(label.length+1));
    assert(row && typeof row==='object' && !Array.isArray(row));
    return row;
  }
  return {
    take, parallel:lines[0]?.startsWith('PARALLEL_JOB '),
    progress() {
      while(/^SPEED_PROGRESS (true|false) [1-9]\d* [1-9]\d*$/.test(lines[0])) lines.shift();
    },
    end(marker) {
      assert.equal(pass,'PASS '+marker,'Missing completion marker');
      assert.equal(lines.length,0,'Unexpected extra records or errors');
    }
  };
}

function legacy(text) {
  const log = records(text);
  log.progress();
  const engines = [log.take('SPEED_ENGINE'),log.take('SPEED_ENGINE')].sort((a,b)=>Number(a.tree)-Number(b.tree));
  assert.deepEqual(engines.map(e=>e.tree),[false,true]);
  for(const e of engines) {
    counts(e,'calls work us',1);
    hash(e.branches);
  }
  const game = log.take('SPEED_MATCH');
  log.end('full match speed fixture');
  hash(game.trace);
  counts(game,'us',1);
  const rows = [...engines,game];
  return {parity:rows.map(omitTime), durations:{Hard:engines[0].us,Tree:engines[1].us,Match:game.us}};
}

const counters = 'samples probe_trials unresolved work tree_reserve tree_rounds pass_probes gear_combats';
function summary(row,tree) {
  fields(row,'choices forced us forced_us mean_us max_us p95_us'+(row.choices?' '+counters:''));
  counts(row,Object.keys(row).join(' '));
  const {us,choices,forced,forced_us,mean_us,max_us,p95_us}=row;
  assert(choices+forced>0 && (forced===0 ? forced_us===0 : forced_us>0));
  if(!choices) {
    assert.equal(us+mean_us+p95_us+max_us,0);
    return {choices,forced};
  }
  assert(us>=max_us && max_us>=p95_us && p95_us>0 && max_us>=mean_us && mean_us===Math.round(us/choices));
  if(choices<20) assert.equal(p95_us,max_us,'p95 nearest rank');
  assert(row.samples>=2*choices && row.unresolved<=row.samples && row.tree_reserve<=row.samples);
  assert.equal(row.work,row.samples+row.probe_trials);
  if(tree) assert(row.probe_trials===0 && row.tree_rounds>=row.samples);
  else assert.equal(row.tree_rounds+row.pass_probes+row.gear_combats+row.tree_reserve,0);
  return Object.fromEntries(['choices','forced',...counters.split(' ')].map(k=>[k,row[k]]));
}

function match(text) {
  const log = records(text);
  log.progress();
  const seats = [log.take('MATCH_SEAT'),log.take('MATCH_SEAT')];
  seats.forEach((s,i)=>{
    fields(s,'seat policy calls work us branches');
    assert.equal(s.seat,i);
    assert(['hard','tree'].includes(s.policy));
    counts(s,'calls work us',1);
    hash(s.branches);
  });
  const labels = seats.map(s=>s.policy);
  assert(labels.includes('tree'));
  const policies = {};
  const calls = {};
  for(const policy of new Set(labels)) {
    const record = log.take('MATCH_POLICY');
    fields(record,'policy phases total');
    assert.equal(record.policy,policy);
    const {phases,total}=record;
    const actors = seats.filter(s=>s.policy===policy);
    const rows = Object.values(phases);
    const metrics = summary(total,policy==='tree');
    const breakdown = {};
    for(const [phase,row] of Object.entries(phases)) {
      assert(['draft','planning','resolve','shop','move','produce_move','formation','starter'].includes(phase));
      breakdown[phase] = summary(row,policy==='tree');
      calls[phase] = (calls[phase]??0)+row.choices+row.forced;
    }
    for(const key of [...Object.keys(metrics),'us','forced_us']) assert.equal(sum(rows,key),total[key],key);
    assert.equal(total.max_us,Math.max(...rows.map(r=>r.max_us)));
    assert.equal(total.choices+total.forced,sum(actors,'calls'));
    assert.equal(total.work,sum(actors,'work'));
    assert.equal(total.us+total.forced_us,sum(actors,'us'));
    policies[policy]={total:metrics,phases:breakdown};
  }
  const game = log.take('MATCH_COST');
  log.end('development match cost and search coverage');
  fields(game,'seats seed goal rounds battles scores winner trace us');
  hash(game.trace);
  counts(game,'rounds us',1);
  counts(game,'battles');
  assert.deepEqual(game.seats,labels);
  assert(game.seed===538733 && [1,10].includes(game.goal) && [0,1].includes(game.winner));
  assert(Array.isArray(game.scores) && game.scores.length===2);
  counts(game.scores,'0 1');
  assert(game.scores[game.winner]>=game.goal && game.scores[game.winner]>game.scores[1-game.winner]);
  assert(game.us>=sum(seats,'us'));
  assert((calls.starter??0)<game.rounds);
  for(const [policy,{phases}] of Object.entries(policies)) {
    const n = labels.filter(p=>p===policy).length;
    for(const [phase,each] of Object.entries({draft:2,planning:4*game.rounds,resolve:4*game.rounds,formation:game.battles})) {
      const row = phases[phase];
      assert.equal(row ? row.choices+row.forced : 0,each*n,phase);
    }
  }
  return {parity:{seats:seats.map(omitTime),policies,game:omitTime(game)},
    durations:{Seat0:seats[0].us,Seat1:seats[1].us,Match:game.us}};
}

// The two development sets in map_ai_tree_openings_test.gd. Parallel jobs
// currently run the first set only, in contiguous slices of the same order.
const deals = [[261713,346607,508229,716789],[1357103,1796279,2162009,2644081]];
function checkAction(phase,action) {
  assert(Array.isArray(action));
  const [tag,a,b] = action;
  if(phase==='draft') {
    assert(tag==='draft' && action.length===2 && Number.isInteger(a) && a>=0 && a<4);
  } else if(phase==='planning') {
    assert(tag==='plan' && action.length===3 && ['Shop','Produce','Mobilize'].includes(a) && Number.isSafeInteger(b) && b>=0);
  } else {
    switch(tag) {
      case 'skip': case 'pass': assert.equal(action.length,1); break;
      case 'draw': case 'sell': case 'deploy': assert(action.length===2 && Number.isSafeInteger(a)); break;
      case 'sell_support': assert(action.length===3 && Number.isSafeInteger(a) && typeof b==='string' && b.length); break;
      case 'buy': assert(action.length===3 && Number.isSafeInteger(a) && Number.isSafeInteger(b)); break;
      default: assert.fail('Unexpected Shop command');
    }
  }
}

function openings(text) {
  const log = records(text);
  const jobs = Array.from({length:12},()=>log.take(log.parallel?'PARALLEL_JOB':'TREE_COST'));
  const seeds = deals.find(d=>d[0]===jobs[0].seed);
  assert(seeds && (!log.parallel || seeds===deals[0]));
  const {tree}=jobs[0];
  assert.equal(typeof tree,'boolean');
  const parity = jobs.map((job,i)=>{
    fields(job,'phase seed seat tree stamp digest branches action us '+(log.parallel?'index samples workers':'stats'));
    const {phase,seed,seat,stamp,digest,branches,action}=job;
    assert.equal(seed,seeds[Math.floor(i/3)]);
    assert.equal(phase,['draft','planning','shop'][i%3]);
    assert.equal(seat,Number(phase==='planning'));
    assert.equal(job.tree,tree);
    counts(job,'stamp');
    counts(job,'us',1);
    counts(job,'branches',2);
    hash(digest);
    checkAction(phase,action);
    const samples = log.parallel ? job.samples : job.stats.samples;
    counts({samples},'samples',branches);
    if(log.parallel) assert.equal(job.index,i);
    else {
      const s = job.stats;
      const keys = 'samples probe_trials tree_reserve unresolved work pass_probes pass_wins pass_unresolved gear_probes gear_worlds gear_combats gear_wins gear_unresolved gear_decisive';
      fields(s,keys);
      counts(s,keys);
      assert(s.unresolved<=samples && s.tree_reserve<=samples);
      assert(s.pass_wins+s.pass_unresolved<=s.pass_probes);
      assert(s.gear_worlds<=s.gear_probes*2 && s.gear_combats<=s.gear_probes*8);
      assert(s.gear_wins+s.gear_unresolved<=s.gear_combats && s.gear_decisive<=s.gear_probes);
      if(tree) assert(s.probe_trials===0 && s.work>=samples);
      else assert.equal(s.work+s.tree_reserve+s.pass_probes+s.gear_probes,0);
    }
    return {phase,seed,seat,tree,stamp,digest,branches,action,samples};
  });
  const serial = sum(jobs,'us');
  if(!log.parallel) {
    log.end('opening decision workload');
    return {parity,stats:jobs.map(j=>j.stats),durations:{Openings:serial},basis:'serial choice sum'};
  }
  const batch = log.take('PARALLEL_BATCH');
  log.end('parallel opening decision workload');
  fields(batch,'workers tree jobs us job_sum_us job_max_us');
  counts(batch,'us job_sum_us job_max_us',1);
  const {workers}=batch;
  assert([1,2,4,6,12].includes(workers) && jobs.every(j=>j.workers===workers));
  assert(batch.tree===tree && batch.jobs===jobs.length && batch.job_sum_us===serial);
  assert.equal(batch.job_max_us,Math.max(...jobs.map(j=>j.us)));
  const stride = jobs.length/workers;
  for(let i=0;i<jobs.length;i+=stride) assert(sum(jobs.slice(i,i+stride),'us')<=batch.us);
  return {parity,durations:{Openings:batch.us},basis:`batch wall, ${workers} workers`};
}

function compare(mode,before,after) {
  assert(['','--match','--openings'].includes(mode),'Unexpected comparison mode');
  const parse = mode==='--match'?match:mode==='--openings'?openings:legacy;
  const a = parse(before), b = parse(after);
  assert.deepEqual(a.parity,b.parity,'Different branches, work or game trace');
  if(mode==='--openings') {
    assert(a.stats,'First log must be serial');
    if(b.stats) assert.deepEqual(a.stats,b.stats,'Different opening diagnostics');
  }
  const times = Object.entries(b.durations).map(([label,us])=>({
    label,beforeSeconds:a.durations[label]/1e6,afterSeconds:us/1e6,percentSaved:100*(1-us/a.durations[label])
  }));
  const result = {parity:a.parity,times};
  if(mode==='--openings') result.timingBasis=[a.basis,b.basis];
  if(!mode) result.serialHoursAtThisLength=800*b.durations.Match/3.6e9;
  return result;
}

function main(args) {
  const mode = args[0]?.startsWith('--') ? args.shift() : '';
  assert(['','--match','--openings'].includes(mode) && args.length===2,'Expected [--match|--openings] before.log after.log');
  const [a,b] = args.map(file=>fs.statSync(file,{bigint:true}));
  assert(a.isFile() && b.isFile() && (a.dev!==b.dev || a.ino!==b.ino),'Expected two distinct log files');
  return compare(mode,...args.map(file=>fs.readFileSync(file,'utf8')));
}

if(require.main===module) console.log(JSON.stringify(main(process.argv.slice(2)),null,2));
module.exports = {compare,main};
