'use strict';
// Development only. Never allocate from the proof seed space.
const {promisify}=require('node:util'), run=promisify(require('node:child_process').execFile);
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
async function main(){
  const [exe,folder,count='16',offset='0',workers='4']=process.argv.slice(2);
  for(const n of [count,offset,workers])assert(Number.isInteger(+n));
  assert(+count>0&&+count<=100&&+offset>=0&&+offset+ +count<=1000&&+workers>=1&&+workers<=6);
  const tasks=[];
  for(let i=+offset;i<+offset+ +count;i++){
    const seed=[538733,531407][i]??(700000+i);
    for(const seat of [i%2,1-i%2])tasks.push([seed,seat]);
  }
  fs.mkdirSync(folder);
  fs.copyFileSync(exe,path.join(folder,'duel.exe'),fs.constants.COPYFILE_EXCL);
  const binary=path.resolve(folder,'duel.exe'),start=Date.now();
  async function worker(){
    while(tasks.length){
      const [seed,seat]=tasks.shift();
      const {stdout}=await run(binary,[String(seed),String(seat)],{windowsHide:true,timeout:240000});
      const r=JSON.parse(stdout);
      assert(r.seed===seed&&r.candidateSeat===seat&&r.goal===10&&[0,1].includes(r.winner));
      fs.appendFileSync(path.join(folder,'dev.jsonl'),stdout.trim()+'\n');
    }
  }
  await Promise.all(Array.from({length:+workers},worker));
  console.log('Development elapsed seconds',(Date.now()-start)/1000);
}
main().catch(e=>{console.error(e);process.exitCode=1});
