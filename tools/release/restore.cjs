'use strict';
// Rehydrate large PNGs from a clean checkout without network or write credentials.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname,'../..');
const images = [
  [
    "art/material-sources/cartography/oasis-parchment.png",
    "aff089855cb4c6975101f4049d0dd1e3945c25d3",
    12
  ],
  [
    "art/material-sources/cartography/oasis-wide-bare.png",
    "a03826ea58b9d19785c7bfd4fbba91a70b1f6f17",
    12
  ],
  [
    "art/material-sources/cartography/oasis-wide-rugs.png",
    "79ac8f87b85307ece2914a5a619ad6110af829d2",
    12
  ],
  [
    "art/material-sources/crimson-madder.png",
    "1f0cdec7a8dd9fb30bf484fd19cdf0a03df44f7b",
    11
  ],
  [
    "godot/art/map/table/parchment-warm.png",
    "b526adf2983e00620217c5fc6397b9482ac68751",
    6
  ],
  [
    "godot/art/map/table/parchment.png",
    "2ad571fb053ec9c5655d6821a661c61a41192f86",
    6
  ]
];
function hash(data) {
  return crypto.createHash('sha1').update('blob '+data.length+'\0').update(data).digest('hex');
}
function restore(project) {
  for (const [name, expected, count] of images) {
    if (project && !name.startsWith('godot/')) continue;
    const output = project ? path.join(project,name.slice(6)) : path.join(root,name);
    if (fs.existsSync(output)) {
      assert.equal(hash(fs.readFileSync(output)), expected, 'Preserving modified asset: '+name);
      continue;
    }
    const prefix = path.join(root,'art/packed',name+'.part');
    const data = Buffer.concat(Array.from({length:count},(_,i)=>fs.readFileSync(prefix+String(i).padStart(2,'0'))));
    assert.equal(hash(data),expected,'Texture hash mismatch: '+name);
    fs.mkdirSync(path.dirname(output),{recursive:true});
    fs.writeFileSync(output,data,{flag:'wx'});
    console.log('Restored',name);
  }
}
module.exports = restore;
if (require.main === module) restore();
