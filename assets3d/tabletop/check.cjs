// node assets3d/tabletop/check.cjs [path/to/tabletop.glb]
// Independent of Blender. No argument checks the plan before modeling.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const plan = require('./parts.json');
const epsilon = 0.00001;

function near(actual, expected, what) {
  assert(Math.abs(actual - expected) <= epsilon, `${what}: expected ${expected}, got ${actual}`);
}

function validate(p) {
  assert.equal(p.width, 56);
  assert.equal(p.length, 34);
  assert.equal(p.planks.length, 12);
  for (const key of ['gap', 'bevel', 'thickness']) {
    assert(Number.isFinite(p[key]) && p[key] > 0, key);
  }
  // The visible join includes the rounded shoulders on both boards.
  assert(p.gap + 2 * p.bevel <= .022 + epsilon, 'Joint exceeds the narrow profile');
  assert(Number.isInteger(p.segments) && p.segments >= 2, 'Bevel segments');
  assert(p.backing.bottom < p.backing.top, 'Backing depth');
  near(p.backing.top, -p.thickness, 'Backing contact');
  let left = -p.width / 2;
  const bounds = new Map();
  for (const {id, xmin, xmax, top} of p.planks) {
    assert(typeof id === 'string' && id.length && !bounds.has(id) && id !== 'Backing', 'Invalid plank ID');
    assert([xmin, xmax, top].every(Number.isFinite), id);
    assert(xmax - xmin >= 4, `${id} must remain a broad board`);
    assert(top <= 0 && top >= -.01, `${id} paper clearance`);
    assert(Math.min(xmax - xmin, p.thickness + top) > 2 * p.bevel, `${id} bevel clearance`);
    near(xmin, left, `${id} left edge or gap`);
    left = xmax + p.gap;
    bounds.set(id, [[xmin, -p.thickness, -17], [xmax, top, 17]]);
  }
  near(left - p.gap, 28, 'Right edge');
  near(Math.max(...p.planks.map(x => x.top)), 0, 'Support plane');
  bounds.set('Backing', [[-28, p.backing.bottom, -17], [28, p.backing.top, 17]]);
  return bounds;
}

const expected = validate(plan);
console.log(`PASS plan: ${plan.planks.length} planks and backing, 56 x 34, gap ${plan.gap}, bevel ${plan.bevel}`);

// Read the indexed vertices themselves, avoiding stale accessor min/max metadata.
// Our exporter uses a flat glTF scene of translated, triangulated meshes.
function inspect(file) {
  const glb = fs.readFileSync(file);
  assert.equal(glb.toString('ascii', 0, 4), 'glTF');
  assert.equal(glb.readUInt32LE(4), 2);
  assert.equal(glb.readUInt32LE(8), glb.length);
  const end = 20 + glb.readUInt32LE(12);
  assert.equal(glb.toString('ascii', 16, 20), 'JSON');
  const doc = JSON.parse(glb.toString('utf8', 20, end));
  assert.equal(glb.readUInt32LE(end + 4), 0x004e4942);
  const data = glb.subarray(end + 8);
  function reader(id, position) {
    const a = doc.accessors[id], view = doc.bufferViews[a.bufferView];
    assert.equal(view.buffer, 0);
    assert(!a.sparse && !a.normalized);
    assert.equal(a.type, position ? 'VEC3' : 'SCALAR');
    const bytes = position ? 12 : ({5121: 1, 5123: 2, 5125: 4})[a.componentType];
    if (position) assert.equal(a.componentType, 5126);
    const stride = view.byteStride || bytes;
    const start = a.byteOffset || 0;
    assert(start + (a.count - 1) * stride + bytes <= view.byteLength);
    return i => {
      assert(i >= 0 && i < a.count);
      const offset = (view.byteOffset || 0) + start + i * stride;
      return position ? [0, 4, 8].map(k => data.readFloatLE(offset + k)) : data.readUIntLE(offset, bytes);
    };
  }
  let triangles = 0;
  const seen = new Set();
  for (const index of doc.scenes[doc.scene ?? 0].nodes) {
    const node = doc.nodes[index], name = node.name;
    assert(expected.has(name) && !seen.has(name), `Unexpected node ${name}`);
    seen.add(name);
    assert(!node.children?.length && !node.matrix, `${name} unexpected hierarchy`);
    assert.deepEqual(node.rotation ?? [0,0,0,1], [0,0,0,1]);
    assert.deepEqual(node.scale ?? [1,1,1], [1,1,1]);
    const origin = node.translation ?? [0,0,0];
    const [lo, hi] = expected.get(name);
    const points = [];
    for (const part of doc.meshes[node.mesh].primitives) {
      assert.equal(part.mode ?? 4, 4);
      const pos = reader(part.attributes.POSITION, true);
      const idx = reader(part.indices, false);
      const count = doc.accessors[part.indices].count;
      assert.equal(count % 3, 0);
      triangles += count / 3;
      for (let i = 0; i < count; i++) {
        points.push(pos(idx(i)).map((v, k) => v + origin[k]));
      }
    }
    for (const axis of [0, 1, 2]) {
      const values = points.map(p => p[axis]);
      near(Math.min(...values), lo[axis], `${name} min ${'xyz'[axis]}`);
      near(Math.max(...values), hi[axis], `${name} max ${'xyz'[axis]}`);
    }
    if (name !== 'Backing') {
      const top = points.filter(p => Math.abs(p[1] - hi[1]) < epsilon).map(p => p[0]);
      near(Math.min(...top), lo[0] + plan.bevel, `${name} left bevel`);
      near(Math.max(...top), hi[0] - plan.bevel, `${name} right bevel`);
    }
  }
  for (const name of expected.keys()) assert(seen.has(name), `Missing ${name}`);
  console.log(`PASS GLB: ${seen.size} meshes, ${triangles} triangles, Y up, all bounds and top edge setbacks verified`);
}

if (process.argv[2]) inspect(process.argv[2]);
