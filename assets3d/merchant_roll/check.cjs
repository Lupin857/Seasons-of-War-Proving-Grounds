'use strict';
// Decode exported vertices in Godot coordinates without relying on Blender.
const fs = require('node:fs'), path = require('node:path'), assert = require('node:assert/strict');
const spec = JSON.parse(fs.readFileSync(path.join(__dirname,'parts.json'),'utf8').replace(/^\uFEFF/,''));
const file = fs.readFileSync(path.join(__dirname,'../../.playtest/roll.glb'));
assert.equal(file.toString('ascii',0,4),'glTF');
const size = file.readUInt32LE(12);
const doc = JSON.parse(file.subarray(20,20+size)), base=28+size;
const near=(a,b)=>assert.ok(Math.abs(a-b)<.00001,a+' ≠ '+b);
const cards=Object.entries(spec.anchors).filter(([k])=>!k.startsWith('Pull'));
assert.equal(cards.length,9);
let tally=0, pullGap=Infinity, sideGap=Infinity, edgeGap=Infinity;
const anchors=new Set(), parts=new Map();
function visit(index,offset){
  const n=doc.nodes[index];
  assert(!n.rotation && !n.matrix && !n.scale);
  const world=offset.map((v,k)=>v+(n.translation?.[k]||0));
  if(n.name in spec.anchors){
    spec.anchors[n.name].forEach((v,k)=>near(world[k],v));
    anchors.add(n.name);
  }
  if(n.mesh!=null){
    const lo=[Infinity,Infinity,Infinity], hi=lo.map(v=>-v);
    for(const p of doc.meshes[n.mesh].primitives){
      const a=doc.accessors[p.attributes.POSITION], b=doc.bufferViews[a.bufferView];
      assert.equal(a.componentType,5126);
      assert.equal(doc.accessors[p.attributes.TEXCOORD_0].count,a.count);
      assert.equal(doc.accessors[p.attributes.NORMAL].count,a.count);
      const start=base+(a.byteOffset||0)+(b.byteOffset||0);
      tally+=doc.accessors[p.indices].count/3;
      for(let i=0;i<a.count;i++)for(let k=0;k<3;k++){
        const v=world[k]+file.readFloatLE(start+i*(b.byteStride||12)+k*4);
        lo[k]=Math.min(lo[k],v);hi[k]=Math.max(hi[k],v);
      }
    }
    if(n.name.startsWith('Cap'))near(lo[1],spec.clearances.table_contact_y);
    if(n.name==='Velvet')near(lo[1],spec.clearances.table_contact_y);
    for(const [id,at] of cards){
      const dx=Math.max(lo[0]-at[0],at[0]-hi[0])-spec.card[0]/2;
      const dz=Math.max(lo[2]-at[2],at[2]-hi[2])-spec.card[1]/2;
      if(n.name.startsWith('Binding'))edgeGap=Math.min(edgeGap,dz);
      if(n.name.startsWith('Wrap'))sideGap=Math.min(sideGap,dx);
      if(n.name.startsWith('Cap'))pullGap=Math.min(pullGap,dx);
      if(n.name!=='Velvet')assert(Math.max(dx,dz)>0,id+' overlaps '+n.name);
    }
    parts.set(n.name,{lo,hi});
  }
  for(const child of n.children||[])visit(child,world);
}
for(const node of doc.scenes[doc.scene].nodes)visit(node,[0,0,0]);
assert.equal(anchors.size,Object.keys(spec.anchors).length);
assert.equal(parts.size,9);
for(let k=0;k<3;k++){
  near(Math.min(...Array.from(parts.values(),v=>v.lo[k])),spec.bounds.min[k]);
  near(Math.max(...Array.from(parts.values(),v=>v.hi[k])),spec.bounds.max[k]);
}
assert(pullGap>=spec.clearances.min_card_to_roller && sideGap>=spec.clearances.min_card_to_roller);
assert(edgeGap>=spec.clearances.min_card_to_binding);
assert(Number.isInteger(tally) && tally<25000);
console.log({triangles:tally,meshes:parts.size,anchors:anchors.size,pullGap,sideGap,edgeGap});
