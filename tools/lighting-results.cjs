// Run after tools/test-map.ps1 -Rendered -Script res://tests/lighting_matrix.gd -TimeoutSeconds 360
const fs = require('node:fs');
const path = require('node:path');
const log = fs.readFileSync(process.argv[2] || path.join(__dirname,'../.playtest/automated-lighting_matrix.log'),'utf8');
if (!log.includes('PASS: lighting matrix') || /FAIL:|SCRIPT ERROR|SHADER ERROR/.test(log)) throw Error('Incomplete or failed lighting matrix');
const samples = new Map();
for (const line of log.split(/\r?\n/).filter(s=>s.startsWith('FX '))) {
  const r = JSON.parse(line.slice(3));
  if (!samples.has(r.label)) samples.set(r.label,[]);
  samples.get(r.label).push(r);
}
const expected = ['off','ssao','ssil','probe','soft','current','all','1k','2k','4k','8k','32bit'];
const rows = expected.map(label=>{
  const runs = samples.get(label);
  if (runs?.length!==2 || runs.some(r=>!r.focus || r.n!==126 || !(r.gpu>0))) throw Error('Check samples for '+label);
  const [a,b] = runs;
  return {
    label, fps:(2/(1/a.fps+1/b.fps)).toFixed(1),
    gpuMs:((a.gpu+b.gpu)/2).toFixed(2),
    gpuByPass:runs.map(r=>r.gpu.toFixed(2)).join(' / '),
    p95ByPass:runs.map(r=>r.p95.toFixed(1)).join(' / '),
    overBudget:a.late+b.late
  };
});
console.table(rows);
