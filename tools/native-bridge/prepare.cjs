'use strict';
// Only the offline runner creates this tree. Never patch the project in place.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createHash} = require('node:crypto');
const {execFileSync} = require('node:child_process');
const repo = path.resolve(__dirname, '../..');
const [snapshot, corpus] = process.argv.slice(2);
const session = process.argv[4] === '--session';
assert.equal(process.argv.length, session ? 5 : 4, 'Use prepare.cjs SNAPSHOT CORPUS [--session]');
const run = path.basename(path.dirname(snapshot));
assert.match(run, /^run-[a-f0-9]{32}$/);
assert.equal(snapshot, path.join(repo, '.playtest', 'native-bridge', run, 'bridge'));
assert.equal(corpus, path.join(snapshot, 'oracle.jsonl'));
const project = path.join(snapshot, 'godot');
const digest = data => createHash('sha256').update(data).digest('hex');
const read = file => fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n');
const template = name => read(path.join(__dirname, name));

// Refuse junctions on any component and hard-linked source files. A second
// invocation, partial run or stale loader needs a fresh staging directory.
for (const dir of [path.join(repo, '.playtest'), path.join(repo, '.playtest', 'native-bridge'),
  path.dirname(snapshot), snapshot, project, path.join(project, 'map'), path.join(project, 'tests')]) {
  assert(fs.lstatSync(dir).isDirectory() && fs.realpathSync.native(dir) === dir, 'Unsafe staging path: '+dir);
}
function regular(file) {
  const stat = fs.lstatSync(file);
  assert(stat.isFile() && stat.size > 0 && stat.nlink === 1, 'Expected private regular file: '+file);
}
function absent(file) {
  assert(!fs.lstatSync(file, {throwIfNoEntry:false}), 'Already exists: '+file);
}
regular(corpus);
regular(corpus+'.catalog.json');
regular(path.join(project, 'project.godot'));
const header = path.join(snapshot, 'catalog.hpp');
absent(header);
// These local files would shadow the generated headers in Zig's include path.
for (const src of ['catalog.hpp','godot/gdextension_interface.h']) absent(path.join(repo,'native/combat',src));
for (const file of ['bridge.dll', 'bridge.gdextension', '.godot', 'map/native_projection.gd',
  'tests/map_ai_bridge_test.gd']) absent(path.join(project, file));

// bridge.cpp uses opaque storage and method hashes from this specific ABI.
const apiFile = path.join(project, 'extension_api.json');
const abiFile = path.join(project, 'gdextension_interface.h');
regular(apiFile);
regular(abiFile);
assert.equal(digest(fs.readFileSync(abiFile)), '6228db9a0be9bb154a89911a69ee7ec767f2d40004b3ed5b1d08eebf90bcd16b',
  'Unexpected GDExtension header. Recheck the native ABI.');
const api = JSON.parse(read(apiFile));
assert.equal(api.header.version_full_name, 'Godot Engine v4.6.2.stable.official');
assert.equal(api.header.precision, 'single');
const sizes = api.builtin_class_sizes.find(b => b.build_configuration === 'float_64').sizes;
for (const [name, bytes] of Object.entries({String:8, StringName:8, PackedInt32Array:16}))
  assert.equal(sizes.find(type => type.name === name).size, bytes, name);
const methods = api.builtin_classes.find(c => c.name === 'PackedInt32Array').methods;
for (const [name, hash] of Object.entries({size:3173160232, resize:848867239}))
  assert.equal(methods.find(m => m.name === name).hash, hash, name);

function pristine(name) {
  const file = path.join(project, name);
  regular(file);
  const data = read(file);
  assert(data === read(path.join(repo, 'godot', name)), 'Staged source drift: '+name);
  return data;
}
for (const name of ['battle_rules.gd', 'map_catalog.json', 'catalog.json', 'shop_rules.gd',
  'map/battle_effects.gd', 'map/catalog.gd', 'map/config.gd', 'map/equipment.gd',
  'tests/map_native_combat_test.gd']) pristine(name);

// The full session runs the original scripts beside a separate native match.
// Do not inject the legacy simulated-combat shim in this mode.
if (session) {
  for (const src of ['map/catalog.hpp','map/map_catalog.hpp','ai/map_catalog.hpp','godot/gdextension_interface.h'])
    absent(path.join(repo,'native',src));
  execFileSync(process.execPath, [path.join(repo,'tools/native-combat.cjs'), 'prepare', corpus],
    {windowsHide:true, stdio:'pipe'});
  console.log(JSON.stringify({catalogSha60:'0x'+digest(fs.readFileSync(header)).slice(0,15)}));
  process.exitCode = 0;
  return;
}

// Require a single exact integration site. Do not silently consume new rules.
function replaceOnce(source, original, replacement) {
  const parts = source.split(original);
  assert.equal(parts.length, 2, 'Missing or ambiguous anchor: '+original);
  return parts.join(replacement);
}
const oldResolver = [
  '\tvar resolver := Battle.new()',
  '\tresolver.capture_frames = capture_frames',
  '\tplayback.battle = resolver.resolve(playback, formations, state.combat)',
  '\tplayback.battle.defeated_gear = resolver.defeated_gear',
  '\tplayback.battle.discarded = resolver.lost_equipment',
  '\tplayback.battle.water = resolver.water',
  '\tfor seat in 2:',
  '\t\tresolver.water[seat] += resolver.losses[seat] * state.players[seat].support.count("Altar of Sublimation")',
].join('\n');
const adapter = 'preload("res://map/native_projection.gd")';
const battle = 'const Battle = preload("res://map/battle_effects.gd")';
const source = replaceOnce(pristine('map/combat_rules.gd'), battle, battle+'\nconst NativeProjection = '+adapter);
const edits = new Map([['map/combat_rules.gd', replaceOnce(source, oldResolver,
  template('projected_combat.gd.in').trimEnd())]]);
const metric = '\tprint("NATIVE_CALLS ",'+adapter+'.calls," SHADOW ",int('+adapter+'.shadow_check))';
for (const test of ['tree_openings','match_cost','frame_parity']) {
  const name = 'tests/map_ai_'+test+'_test.gd';
  const exit = test === 'frame_parity' ? '\tquit(int(failures != 0))' : '\tquit(0)';
  const data = pristine(name);
  assert(data.trimEnd().endsWith('\n'+exit) && !data.includes('NATIVE_CALLS'), name);
  edits.set(name, replaceOnce(data, '\n'+exit, '\n'+metric+'\n'+exit));
}
const test = template('map_ai_bridge_test.gd');
const config = template('bridge.gdextension.in');

// Reuse the standalone benchmark's roster audit and header generator.
execFileSync(process.execPath, [path.join(repo,'tools/native-combat.cjs'), 'prepare', corpus],
  {windowsHide:true, stdio:'pipe'});
const catalogSha60 = '0x'+digest(fs.readFileSync(header)).slice(0,15);
const catalog = JSON.parse(read(corpus+'.catalog.json'));
const names = Object.keys(catalog).sort();
const spec = names.map((name, index) => {
  const {gear, power, bonus, value} = catalog[name];
  return '\t'+JSON.stringify(name)+': '+JSON.stringify([index, gear, gear ? bonus : power, value])+',';
});
const declarations = [
  'const CATALOG_SHA_PREFIX := '+catalogSha60,
  'const NAMES := '+JSON.stringify(names),
  '# Zero-based native id, equipment flag, power or equipment bonus, value.',
  'const SPEC := {', ...spec, '}',
].join('\n');
const generated = replaceOnce(template('native_projection.gd.in'), '@CATALOG@', declarations);
function create(name, data) {
  fs.writeFileSync(path.join(project, name), data, {flag:'wx'});
}
create('map/native_projection.gd', generated);
create('tests/map_ai_bridge_test.gd', test);
create('bridge.gdextension', config);
fs.mkdirSync(path.join(project,'.godot'));
create('.godot/extension_list.cfg', 'res://bridge.gdextension\n');
for (const [name, data] of edits) fs.writeFileSync(path.join(project, name), data);
console.log(JSON.stringify({catalogSha60}));
