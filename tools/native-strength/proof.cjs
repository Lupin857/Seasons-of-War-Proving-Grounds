'use strict';
// One holdout. Run from repository root. Never inspect outcomes mid-run.
const fs=require('node:fs'), path=require('node:path'), assert=require('node:assert/strict');
const {randomInt,createHash}=require('node:crypto');
const run=require('node:util').promisify(require('node:child_process').execFile);
const dir='.playtest/strength-proof-next', bin=path.resolve(dir,'duel.exe'), manifest=dir+'/plan.json';
const digest=x=>createHash('sha256').update(x).digest('hex');
const hash=f=>digest(fs.readFileSync(f));
const load=f=>JSON.parse(fs.readFileSync(f,'utf8'));
const save=(f,x)=>fs.writeFileSync(f,JSON.stringify(x)+'\n',{flag:'wx'});
const rules={matchup:"next-vs-promoted",goal:10,pairs:250,workers:4,alpha:0.01,design:0.60,
  primary:'candidate win fraction > 0.5 and two-sided conditional paired sign p < 0.01, single final analysis',
  speed:'Comparable cost requires mean decision time at most 110% of promoted Hard on identical positions and scored matches. Report p95 separately.',
  compiler:'Zig 0.15.2 c++ -std=c++17 -O3 -DNDEBUG -DOASIS_NEXT -Wall -Wextra -I .playtest/native-map tools/native-strength/duel.cpp'};
function files(){
  const list=fs.readdirSync('native',{recursive:true}).filter(f=>f.endsWith('.hpp')).map(f=>'native/'+f.replaceAll('\\','/'));
  list.push('.playtest/native-map/catalog.hpp','.playtest/native-map/map_catalog.hpp',
    ...['duel.cpp','stats.cjs','proof.cjs','fixed.cpp','tactics.cpp','economy.cpp'].map(f=>'tools/native-strength/'+f));
  return Object.fromEntries(list.sort().map(f=>[f,hash(f)]));
}
function validate(r,seed,seat){
  assert.equal(r.matchup,rules.matchup);
  assert(r.seed===seed && r.candidateSeat===seat && r.goal===10 && [0,1].includes(r.winner));
  assert(Number.isFinite(r.seconds)&&r.seconds>0&&Number.isInteger(r.rounds)&&r.rounds>0);
  assert.equal(r.scores.length,2);assert(r.scores.every(Number.isInteger));
  assert(r.scores[r.winner]>=10&&r.scores[r.winner]>r.scores[1-r.winner]);
  assert.equal(r.costs.length,2);
  for(const c of r.costs){
    assert(Array.isArray(c.us)&&c.us.length>0&&c.us.every(t=>Number.isSafeInteger(t)&&t>=0));
    assert([c.samples,c.probes,c.unresolved].every(t=>Number.isSafeInteger(t)&&t>=0));
    assert(c.unresolved<=c.samples);
  }
}
function freeze(exe){
  assert.equal(require("node:child_process").execFileSync(exe,["--matchup"],{encoding:"utf8",windowsHide:true}).trim(),rules.matchup);
  const sources=files(),seeds=new Set();
  fs.mkdirSync(dir);
  while(seeds.size<rules.pairs)seeds.add(randomInt(0x20000000,0x40000000));
  fs.copyFileSync(exe,bin,fs.constants.COPYFILE_EXCL);
  save(manifest,{rules,sources,binary:hash(bin),seeds:[...seeds],created:new Date().toISOString()});
  console.log('Pin before launching:',hash(manifest));
}
function costs(rows,which){
  const c=rows.map(r=>r.costs[r.candidateSeat^which]);
  const us=c.flatMap(x=>x.us).sort((a,b)=>a-b);
  const total=k=>c.reduce((n,x)=>n+x[k],0);
  return {decisions:us.length,meanUs:us.reduce((a,b)=>a+b,0)/us.length,p95Us:us[Math.ceil(.95*us.length)-1],
          samples:total('samples'),probes:total('probes'),unresolved:total('unresolved')};
}
async function execute(pin){
  const plan=load(manifest);
  function check(){
    assert.equal(hash(manifest),pin);assert.equal(hash(bin),plan.binary);
    assert.deepEqual(files(),plan.sources);assert.deepEqual(plan.rules,rules);
  }
  check();
  assert.equal(plan.seeds.length,250);assert.equal(new Set(plan.seeds).size,250);
  const jobs=plan.seeds.flatMap((seed,i)=>{
    assert(Number.isSafeInteger(seed)&&seed>=0x20000000&&seed<0x40000000);
    return [i%2,1-i%2].map(seat=>({seed,seat,file:dir+'/'+i+'-'+seat+'.json'}));
  });
  const lock=dir+'/active.lock',start=dir+'/start.json';
  save(lock,process.pid);
  try{
    assert(!fs.existsSync(dir+'/summary.json'));
    if(!fs.existsSync(start))save(start,{ms:Date.now(),pin});
    assert.equal(load(start).pin,pin);
    function completed({file,seed,seat}){
      const x=load(file);assert.equal(x.pin,pin);assert.equal(x.checksum,digest(JSON.stringify(x.r)));
      validate(x.r,seed,seat);return x.r;
    }
    const todo=jobs.filter(j=>{
      if(!fs.existsSync(j.file))return true;
      completed(j);
      return false;
    });
    let failure,done=jobs.length-todo.length;
    async function worker(){
      while(!failure&&todo.length){
        const {seed,seat,file}=todo.shift();
        try{
          assert.equal(hash(bin),plan.binary);
          const {stdout,stderr}=await run(bin,[String(seed),String(seat)],{windowsHide:true,timeout:240000});
          assert.equal(stderr,'');
          const r=JSON.parse(stdout);validate(r,seed,seat);
          const temp=file+'.'+process.pid+'.tmp';
          save(temp,{pin,r,checksum:digest(JSON.stringify(r))});
          fs.renameSync(temp,file);
          if(++done%50===0)console.log(done,'completed');
        }catch(e){failure=e;}
      }
    }
    await Promise.all(Array.from({length:rules.workers},worker));
    if(failure)throw failure;
    check();
    const all=jobs.map(completed);
    const wall=(Date.now()-load(start).ms)/1000;
    const result={pin,...require('./stats.cjs').summarize(all,wall),candidate:costs(all,0),hard:costs(all,1)};
    save(dir+'/summary.json',result);console.log(JSON.stringify(result));
  }finally{fs.unlinkSync(lock);}
}
if(require.main===module){
  const [, ,mode,arg]=process.argv;
  if(mode==='freeze')freeze(arg);
  else if(mode==='run')execute(arg).catch(e=>{console.error(e);process.exitCode=1});
  else throw Error('Expected freeze or run');
}
module.exports={validate,costs};
