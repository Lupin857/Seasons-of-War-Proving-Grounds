'use strict';
// Rebuild with Node 24: node tools/bake-wear-marks.cjs
// Linear mask, seamless in both axes. Keep sRGB conversion off when sampling.
// R = scratch pressure, G = indentation depth, B = local finish polish, A = brown dirt specks.
const { deflateSync, crc32 } = require('node:zlib');
const { writeFileSync } = require('node:fs');
const { join } = require('node:path');

const size = 2048;
const stride = size * 4 + 1;
const image = Buffer.alloc(stride * size); // RGBA scanlines with PNG filter 0
let seed = 0x4a319c5d;
function random() {
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
  return seed / 4294967296;
}
const between = (lo, hi) => lo + (hi - lo) * random();
const centered = () => random() + random() - 1;
const clamp = n => Math.min(1, Math.max(0, n));
function paint(x, y, channel, value) {
  const i = (y & (size - 1)) * stride + (x & (size - 1)) * 4 + 1 + channel;
  image[i] = Math.max(image[i], Math.round(255 * clamp(value)));
}

// A smooth contact patch, skewed and interrupted along the contact direction.
function imprint(x, y, angle, length, width, channel, pressure) {
  const c = Math.cos(angle), s = Math.sin(angle);
  const span = Math.ceil(length * 1.25);
  const phase = between(0, 6.28);
  for (let j = Math.floor(y) - span; j <= y + span; j++) {
    for (let i = Math.floor(x) - span; i <= x + span; i++) {
      const u = ((i - x) * c + (j - y) * s) / length;
      const v = ((j - y) * c - (i - x) * s) / width + .17 * u * u;
      const d = u*u + v*v;
      if (d > 1.3) continue;
      const patch = .10 * Math.sin(7*u + phase) * Math.sin(12*v - 3*u)
                  + .055 * Math.sin(24*v + phase) + .03 * centered();
      const t = clamp(1 - d + patch);
      paint(i, j, channel, pressure * t * t * (3 - 2*t));
    }
  }
}

const counts = [0,0,0];
function scratch(x, y, a, length, kind) {
  counts[kind]++;
  const c = Math.cos(a), s = Math.sin(a);
  const peak = [between(.28,.46), between(.61,.77), 1][kind];
  const radius = [.55, 1.05, 1.60][kind] * between(.82, 1.25);
  const bend = centered() * length * (random() < .1 ? .12 : .022);
  const phase = between(0, 6.28);
  const gap = random() < .37 ? between(.17, .76) : -1;
  for (let n = 0; n < length; n += .38) {
    const t = n/length;
    const along = n - length*.5;
    const sideways = 4*bend*t*(1-t) + .16*Math.sin(n*.22 + phase);
    const px = x + c*along - s*sideways, py = y + s*along + c*sideways;
    const taper = clamp(Math.min(t*7, (1-t)*3.6));
    const load = taper * clamp(Math.abs(t-gap)*24-.48)
               * clamp(.90 + .13*Math.sin(phase+10*t) + .10*centered());
    const width = radius * (.56 + .44*load);
    for (let j = Math.floor(py)-2; j <= py+3; j++) {
      for (let i = Math.floor(px)-2; i <= px+3; i++) {
        const distance = Math.hypot(i-px, j-py);
        paint(i, j, 0, peak*load*clamp(width+.50-distance));
      }
    }
  }
  if (random() < [.06, .29, .8][kind]) {
    imprint(x - c*length*.5, y - s*length*.5, a, between(3,8), between(1.4,3), 1, between(.4,.92));
  }
}

// Each contact has an independent position and bearing. Multiple grains in
// one sliding event can score nearby tracks of different lengths and depths.
for (let event = 0; event < 64; event++) {
  const x = size*random(), y = size*random(), a = Math.PI*2*random();
  const count = random() < .43 ? 1 : Math.floor(between(2,7));
  const reach = between(36,119);
  if (random() < .27) imprint(x,y,a,reach*1.16,reach*.46,2,between(.13,.55));
  for (let grain = 0; grain < count; grain++) {
    const force = random();
    const length = random() < .045 ? between(134,310) : reach*between(.18,1.12);
    scratch(x+centered()*54, y+centered()*54, a+centered()*.15,
            length, force < .016 ? 2 : force < .18 ? 1 : 0);
  }
}
for (let i = 0; i < 42; i++) {
  imprint(size*random(),size*random(),Math.PI*random(),between(2,7),between(1.3,2),1,between(.25,.9));
}
for (let i = 0; i < 15; i++) {
  const x = size*random(), y = size*random(), a = Math.PI*random();
  for (let j = 0; j < 4; j++) {
    imprint(x+centered()*105,y+centered()*105,a+centered()*.38,between(85,202),between(32,83),2,between(.17,.74));
  }
}

// Append independent events after the existing passes to keep old seeds stable.
// A broad, rounded bowl gives indentations a readable slope after mip filtering.
for (let n = 0; n < 58; n++) {
  const r = between(4,9);
  imprint(size*random(),size*random(),Math.PI*random(),r,r*between(.72,1),1,between(.62,1));
}
for (let n = 0; n < 92; n++) {
  const x = size*random(), y = size*random();
  const count = random() < .24 ? Math.floor(between(2,5)) : 1;
  for (let j = 0; j < count; j++) {
    const r = between(2.4,5.9)*(j ? .66 : 1);
    imprint(x+centered()*28,y+centered()*30,Math.PI*random(),r,r*between(.78,1),3,between(.6,1));
  }
}

// No runtime dependency and no colour profile for linear data.
function chunk(type, data) {
  const bytes = Buffer.alloc(data.length+12);
  bytes.writeUInt32BE(data.length);
  bytes.write(type, 4);
  data.copy(bytes, 8);
  bytes.writeUInt32BE(crc32(bytes.subarray(4, -4)), bytes.length-4);
  return bytes;
}
const header = Buffer.alloc(13);
header.writeUInt32BE(size);
header.writeUInt32BE(size,4);
header[8] = 8;
header[9] = 6;
writeFileSync(join(__dirname,'../godot/map/wear_marks.png'),Buffer.concat([
  Buffer.from('89504e470d0a1a0a','hex'), chunk('IHDR',header),
  chunk('IDAT',deflateSync(image,{level:9})), chunk('IEND',Buffer.alloc(0))
]));
console.log({hairline:counts[0], medium:counts[1], deep:counts[2]});
