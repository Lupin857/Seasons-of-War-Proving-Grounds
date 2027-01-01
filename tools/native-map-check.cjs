// Deliberately change expected observations. Neither replay may consume
// the expected values to decide what action to take or what state to install.
const fs = require('node:fs');
const path = require('node:path');
const {spawnSync} = require('node:child_process');
const assert = require('node:assert/strict');
const run = path.resolve(__dirname,'../.playtest/native-map');
assert(process.argv.length===2 || (process.argv.length===3 && process.argv[2]==='--full-match'),
  'Expected no flags or --full-match');
const load = file => fs.readFileSync(path.join(run,file),'utf8').replace(/\r/g,'');
const ai = load('../ai-tree.trace');
const map = load('games.txt');
const pairs = ai.trim().replace(/\nEND$/,'').split(/^R /m).slice(1).map(x=>x.trim());
assert.equal(pairs.length,24);
for(let i=0;i<pairs.length;i+=2){
  assert(pairs[i]===pairs[i+1], 'Hidden twin traces diverged at pair '+i/2);
}
function reject(area, original, altered, message){
  assert(altered!==original);
  const file = path.join(run,area+'.negative');
  fs.writeFileSync(file,altered);
  const proc = spawnSync(path.join(run,area+'.exe'),[file],{encoding:'utf8',windowsHide:true,timeout:15000});
  assert.equal(proc.status,1);
  assert.match(proc.stderr,message);
}
reject('map',map,map.replace(/^(S 0 0 \d+ 0 1 \d+ )0 /m,(_,prefix)=>prefix+'99 '),/Mismatch seed/);
reject('ai',ai,ai.replace(/^E \d+ /m,'E -1 '),/final decision/);
const steps = map.split('\n').filter(x=>x.startsWith('S ')).map(x=>x.split(' ').slice(1,6).map(Number));
for(let op=0;op<=6;op++)assert(steps.some(x=>x[0]===op && x[4]===1));
assert(steps.some(x=>x[0]===6 && !x[4]));
console.log('PASS 12 hidden twins, all replay operations exercised, both corrupted traces rejected');

if (process.argv.includes('--full-match')) {
  const match = path.join(run,'match.trace');
  const reference = path.join(run,'checkpoints.trace');
  const binary = path.join(run,'checkpoints.exe');
  const headers = load('match.trace').split('\n').filter(line=>line.startsWith('R '));
  const lines = load('checkpoints.trace').split('\n');
  // Change only the last byte of the final lineup, which was not selected.
  const n = headers.findIndex(line=>{
    const [,seat,,phase,pick,count]=line.split(' ');
    return phase==='formation' && seat==='1' && Number(pick)+1 < Number(count);
  });
  assert(n>=0,'Need a formation with an unselected final option');
  const menus=lines.flatMap((line,i)=>line.startsWith('M ')?[i]:[]);
  assert.equal(menus.length,headers.length);
  const index=menus[n], row=lines[index];
  assert.match(row,/^M 1 \d+ [a-f0-9]+$/);
  const audit=file=>spawnSync(binary,[match,file],{encoding:'utf8',windowsHide:true,timeout:90000});
  function changedLine(i,replacement,expected) {
    assert.notEqual(lines[i],replacement);
    const changed=path.join(run,'checkpoint-'+i+'.negative');
    const copy=lines.slice();
    copy[i]=replacement;
    fs.writeFileSync(changed,copy.join('\n'));
    const bad=audit(changed);
    assert.equal(bad.status,1,bad.stderr);
    assert.match(bad.stderr,expected);
  }
  // Change the first selected slot, then independently the next active seat.
  changedLine(menus[0],lines[menus[0]].replace(/^M 0 0 /,'M 0 1 '),/FAIL after 0 decisions, 1 states: choice/);
  const after=menus[0]+1;
  const fields=lines[after].split(' ');
  assert.equal(fields[0],'S');
  assert.equal(fields[5],'1');
  fields[5]='0';
  changedLine(after,fields.join(' '),/FAIL after 1 decisions, 1 states: state field 2/);
  changedLine(index,row.slice(0,-1)+(row.endsWith('0')?'1':'0'),
    new RegExp('FAIL after '+n+' decisions, [0-9]+ states: ordered menu bytes'));
  const good=audit(reference);
  assert.equal(good.status,0,good.stderr);
  assert.match(good.stdout,/^PASS 222 decisions, 1212 menu entries, 224 states, 6 battles/);
  console.log('PASS changed choice, active seat and unused formation bytes rejected, unchanged match accepted');
}
