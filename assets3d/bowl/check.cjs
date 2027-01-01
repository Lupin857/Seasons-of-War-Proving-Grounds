// Offline fit test. Run node assets3d/bowl/check.cjs [path/to/study.glb].
const fs = require('node:fs');
const assert = require('node:assert/strict');
const plan = require('./parts.json');
const {shell, coin_constraints: coins} = plan;
const {lip, flare, contact_curve: contact, angular_segments: steps} = shell;
const near = (actual, goal, tolerance = 2e-6) =>
  assert(Math.abs(actual - goal) <= tolerance, `${actual} outside ${goal} +/- ${tolerance}`);

// Independent collision contract from water_pile.gd. The animated solver
// may separate coins after clamping, so still run the crowded shake test.
const support = r => .0675 + 14 * Math.max(0, r - .292) ** 2;
const [a, b, c, d] = flare.inner_bezier;
near(a[0], contact.r_start);
near(a[1], support(a[0]));
near((b[1]-a[1])/(b[0]-a[0]), 28*(a[0]-.292));
near(c[0], d[0]);
near(d[0], lip.center[0]-lip.radius);
near(d[1], lip.center[1]);
near(lip.center[1]+lip.radius, .402);
near(lip.center[0]+lip.radius, .5);
near(lip.radial_width, 2*lip.radius);
assert(lip.radial_width <= .014);
const reach = coins.nominal_center_limit + Math.hypot(coins.radius, coins.thickness/2);
assert(reach < a[0]);
console.log('Nominal tilted coin margin:', a[0]-reach);
if (process.argv.includes('--plan')) process.exit(0);

// Read indexed coordinates directly. This study exports a single
// untransformed mesh with float attributes and no compressed buffers.
const file = fs.readFileSync(process.argv[2] || '.playtest/bowl-study.glb');
assert.equal(file.toString('ascii',0,4),'glTF');
assert.equal(file.readUInt32LE(4),2);
assert.equal(file.readUInt32LE(8),file.length);
const end = 20 + file.readUInt32LE(12);
const doc = JSON.parse(file.toString('utf8',20,end));
assert.equal(file.readUInt32LE(end+4),0x004e4942);
const bin = file.subarray(end+8);
const [node] = doc.nodes;
assert.deepEqual(doc.scenes[doc.scene ?? 0].nodes,[0]);
assert.equal(doc.nodes.length,1);
assert.equal(node.name,shell.name);
assert.deepEqual(node.scale ?? [1,1,1],[1,1,1]);
assert.deepEqual(node.translation ?? [0,0,0],[0,0,0]);
assert.deepEqual(node.rotation ?? [0,0,0,1],[0,0,0,1]);
assert(!node.matrix);
const primitives = doc.meshes[node.mesh].primitives;
assert.equal(primitives.length,1);
const [mesh] = primitives;
assert.equal(mesh.mode ?? 4,4);
function read(id, type) {
  const entry = doc.accessors[id], view = doc.bufferViews[entry.bufferView];
  assert.equal(entry.type,type);
  assert(!entry.sparse && !entry.normalized && !view.buffer);
  const size = {SCALAR:1,VEC2:2,VEC3:3}[type];
  const width = size===1 ? {5121:1,5123:2,5125:4}[entry.componentType] : 4;
  if (size>1) assert.equal(entry.componentType,5126);
  const stride = view.byteStride || size*width;
  assert((entry.byteOffset||0)+(entry.count-1)*stride+size*width <= view.byteLength);
  return Array.from({length:entry.count}, (_,i) => {
    const off = (view.byteOffset||0)+(entry.byteOffset||0)+i*stride;
    if (size===1) return bin.readUIntLE(off,width);
    return Array.from({length:size},(_,k) => bin.readFloatLE(off+k*width));
  });
}
const P = read(mesh.attributes.POSITION,'VEC3'), N = read(mesh.attributes.NORMAL,'VEC3');
const uv = read(mesh.attributes.TEXCOORD_0,'VEC2'), grain = read(mesh.attributes.TEXCOORD_1,'VEC2');
const ids = read(mesh.indices,'SCALAR');
assert.equal(new Set(ids).size,P.length);
// The inner floor has one extra support ring at radius .25.
const rows = shell.outer_to_flare.length + 2*flare.segments + lip.segments + contact.segments + 1;
const welded = new Map();
const keys = P.map(([x,y,z],i) => {
  near(Math.hypot(...N[i]),1,.0001);
  near(uv[i][0],x);
  near(uv[i][1],z);
  assert(grain[i].every(v=>v>=-1e-6 && v<=1.000001));
  const key = P[i].join(',');
  if (!welded.has(key)) welded.set(key,i);
  else N[i].forEach((v,k)=>near(v,N[welded.get(key)][k],.0001));
  return welded.get(key);
});
assert.equal(welded.size,rows*steps+2);
assert.equal(ids.length,6*rows*steps);
for(let k=0;k<3;k++) {
  const col=P.map(p=>p[k]);
  near(Math.min(...col),plan.bounds.min[k]);
  near(Math.max(...col),plan.bounds.max[k]);
}
const edges = new Map();
for(let i=0;i<ids.length;i+=3) {
  for(let j=0;j<3;j++) {
    const s=ids[i+j],t=ids[i+(j+1)%3];
    const u=keys[s],v=keys[t];
    assert(u!==v && !edges.has(u+':'+v),'Collapsed or duplicate edge');
    edges.set(u+':'+v,v+':'+u);
    assert(Math.abs(grain[s][0]-grain[t][0]) <= 1/steps+.0001,'UV wrap interpolation');
  }
}
for(const reverse of edges.values()) assert(edges.has(reverse),'Open shell');
const rings = Array.from({length:contact.segments+1},()=>0);
let contactDisk=0, center=0;
for(const i of welded.values()) {
  const [x,y,z]=P[i], r=Math.hypot(x,z);
  assert(r<=.500002);
  if(y<.000001) contactDisk++;
  if(r<1e-6 && N[i][1]>0) {near(y,.0675);center++;}
  if(N[i][1]>0 && r>=.291999 && r<=.413001) {
    near(y,support(r));
    const ring = (r-.292)/(.413-.292)*contact.segments;
    near(ring,Math.round(ring),.0001);
    rings[Math.round(ring)]++;
  }
}
assert.equal(contactDisk,steps+1);
assert.equal(center,1);
assert(rings.every(n=>n===steps),'Missing coin contact ring');
// Group by profile arc, matching the same azimuth on either side of the lip.
const profile = new Map();
for (const i of welded.values()) {
  const [u,v] = grain[i];
  if (!profile.has(v)) profile.set(v,new Map());
  profile.get(v).set(Math.round(u*steps)%steps,i);
}
const ordered = [...profile.keys()].sort((x,y)=>x-y).map(k=>profile.get(k));
assert.equal(ordered.length,rows+2);
const outer = shell.outer_to_flare.length + flare.segments;
const inner = outer + lip.segments;
for(let j=0;j<steps;j++) {
  const left = ordered[outer].get(j), right = ordered[inner].get(j);
  near(N[left][1],0,.001);
  near(N[right][1],0,.001);
  near(P[left][1],P[right][1]);
  const radius = i => Math.hypot(P[i][0],P[i][2]);
  near(radius(left)-radius(right),lip.radial_width);
  for(let k=0;k<=flare.segments;k++) {
    const out = ordered[outer-k].get(j), inside = ordered[inner+k].get(j);
    near(P[out][1],P[inside][1]);
    assert(radius(out)-radius(inside) >= flare.start_width-2e-6,'Thin spot');
    assert(support(radius(inside))+2e-6 >= P[inside][1],'Intruding wall');
  }
}
console.log('PASS: bowl fit', {vertices:P.length, triangles:ids.length/3, rings:rings.length, contactDisk});
