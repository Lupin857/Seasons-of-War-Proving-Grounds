'use strict';
// Generate fresh independent deals outside either paired strength study.
// Commit the winning policy and binary before running. Save private rows only.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {createHash,randomInt}=require('node:crypto'),z=require('node:zlib');
const exec=require('node:util').promisify(require('node:child_process').execFile);
const dir='.playtest/selfplay-native500',bin=path.resolve(dir,'balance.exe'),manifest=dir+'/plan.json';
const hash=b=>createHash('sha256').update(b).digest('hex');
const digest=f=>hash(fs.readFileSync(f));
const save=(f,x)=>fs.writeFileSync(f,JSON.stringify(x)+'\n',{flag:'wx'});
const read=f=>JSON.parse(fs.readFileSync(f));
function files(){
  const list=fs.readdirSync('native',{recursive:true}).filter(f=>f.endsWith('.hpp')).map(f=>'native/'+f.replaceAll('\\','/'));
  list.push('.playtest/native-map/catalog.hpp','.playtest/native-map/map_catalog.hpp',
            'godot/map_catalog.json','tools/native-strength/balance.cpp','tools/native-strength/selfplay.cjs');
  return Object.fromEntries(list.sort().map(f=>[f,digest(f)]));
}
function validate(r,seed,policy){
  assert(['promoted','next'].includes(policy)&&r.policy===policy);
  assert.equal(r.seed,seed);assert.equal(r.goal,10);assert.equal(r.error,'');
  assert.deepEqual(r.seats,['hard','hard']);assert.deepEqual(r.budgets,[1,1]);
  assert([0,1].includes(r.winner)&&r.scores[r.winner]>=10&&r.margin>0);
  assert.equal(r.margin,r.scores[r.winner]-r.scores[1-r.winner]);
  assert.equal(r.rounds,r.scoring.length);
  const points=[0,0];
  for(const [i,row] of r.scoring.entries()){
    assert.equal(row.round,i+1);assert.equal(row.fields.length,3);
    for(const {points:p,seat} of row.fields){
      assert(Number.isInteger(p)&&p>=0&&[-1,0,1].includes(seat));
      if(seat===-1)assert.equal(p,0);else points[seat]+=p;
    }
    assert.deepEqual(row.scores,points);
  }
  assert.deepEqual(points,r.scores);
  const buys=[],picks=[];
  for(const c of r.choices){
    const [type,i]=c.action;
    assert.equal(c.legal.length,c.offers.length);
    if(type!=='buy'&&type!=='draft')continue;
    assert.equal(c.legal[i],true);
    const a={seat:c.seat,card:c.offers[i]};
    if(type==='draft')picks.push(a);
    else buys.push({...a,round:c.round,price:c.prices[i]});
  }
  assert.deepEqual(picks,r.draft);
  assert.deepEqual(buys,r.purchases.map(({seat,card,round,price})=>({seat,card,round,price})));
  assert.equal(r.battles.length,r.actions.filter(a=>a[1]==='formation').length);
  assert.equal(r.costs.length,2);assert.equal(r.costs[0].decisions+r.costs[1].decisions,r.decisions);
  for(const c of r.costs)assert(c.us.length===c.decisions&&c.decisions>0);
}
function freeze(exe,policy){
  assert(['promoted','next'].includes(policy));
  assert.equal(require('node:child_process').execFileSync(exe,['--policy'],{encoding:'utf8',windowsHide:true}).trim(),policy);
  const sources=files(),seeds=new Set();
  fs.mkdirSync(dir);fs.copyFileSync(exe,bin,fs.constants.COPYFILE_EXCL);
  while(seeds.size<500)seeds.add(randomInt(0x10000000,0x20000000));
  save(manifest,{policy,sources,binary:digest(bin),seeds:[...seeds],target:10,workers:4,created:new Date().toISOString()});
  console.log(digest(manifest));
}
async function play(pin){
  const p=read(manifest);
  function check(){
    assert.equal(digest(manifest),pin);assert.deepEqual(files(),p.sources);
    assert.equal(digest(bin),p.binary);assert.equal(p.seeds.length,500);assert.equal(new Set(p.seeds).size,500);
    assert(p.seeds.every(seed=>Number.isSafeInteger(seed)&&seed>=0x10000000&&seed<0x20000000));
  }
  check();
  const lock=dir+'/active.lock',start=dir+'/start.json';
  save(lock,process.pid);
  try{
    if(!fs.existsSync(start))save(start,{pin,ms:Date.now()});
    assert.equal(read(start).pin,pin);
    const records=p.seeds.map((seed,i)=>({seed,file:dir+'/'+i+'.gz'}));
    function restore({file,seed}){
      const obj=JSON.parse(z.gunzipSync(fs.readFileSync(file)));
      assert.equal(pin,obj.pin);validate(obj.row,seed,p.policy);return obj.row;
    }
    const todo=records.filter(j=>{if(!fs.existsSync(j.file))return true;restore(j);return false});
    let failure,done=500-todo.length;
    async function worker(){
      while(!failure&&todo.length){
        const {seed,file}=todo.shift();
        try{
          assert.equal(digest(bin),p.binary);
          const {stdout,stderr}=await exec(bin,[String(seed)],{timeout:240000,windowsHide:true,maxBuffer:4194304});
          assert.equal(stderr,'');const row=JSON.parse(stdout);validate(row,seed,p.policy);
          const tmp=file+'.'+process.pid;
          fs.writeFileSync(tmp,z.gzipSync(JSON.stringify({pin,row})),{flag:'wx'});
          fs.renameSync(tmp,file);
          if(++done%50===0)console.log(done,'games complete');
        }catch(e){failure=e;}
      }
    }
    await Promise.all(Array.from({length:p.workers},worker));
    if(failure)throw failure;
    check();
    const data=records.map(j=>JSON.stringify(restore(j))).join('\n')+'\n';
    const target=dir+'/matches.jsonl';
    if(fs.existsSync(target))assert.equal(digest(target),hash(data));else fs.writeFileSync(target,data,{flag:'wx'});
    if(!fs.existsSync(dir+'/receipt.json'))save(dir+'/receipt.json',{pin,sha256:hash(data),seconds:(Date.now()-read(start).ms)/1000});
    console.log(read(dir+'/receipt.json'));
  }finally{fs.unlinkSync(lock)}
}
if(require.main===module){
  const [,,op,arg,policy]=process.argv;
  if(op==='freeze')freeze(arg,policy);
  else if(op==='run')play(arg).catch(e=>{console.error(e);process.exitCode=1});
  else throw Error('freeze or run');
}
module.exports={validate};
