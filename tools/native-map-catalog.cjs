// Build from the live catalog. Join order is part of deterministic deck shuffling.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const {cards,fields} = JSON.parse(fs.readFileSync(path.join(__dirname,'../godot/map_catalog.json'),'utf8'));
const names = cards.map(c=>c.name);
assert.equal(names.length,new Set(names).size);
const str=s=>{assert(typeof s==='string' && s.length && !/[\x00-\x1f|]/.test(s));return JSON.stringify(s)};
const integer=n=>{assert(Number.isInteger(n)&&n>=0&&n<2147483648);return n};
const list=(arr,fn)=>'{'+arr.map(fn).join(',')+'}';
function ability(a){
  assert.deepEqual(Object.keys(a).sort(),['effects','trigger']);
  return '{'+str(a.trigger)+','+list(a.effects,e=>{
    assert.deepEqual(Object.keys(e).sort(),['amount','type']);
    return '{'+str(e.type)+','+integer(e.amount)+'}';
  })+'}';
}
const output = [
  '#pragma once','#include <map>','#include <string>','#include <vector>',
  'namespace oasis::map {',
  'struct Effect { std::string type; int amount; };',
  'struct Ability { std::string trigger; std::vector<Effect> effects; };',
  'struct Card { std::string kind; int cost,power,copies; std::vector<Ability> abilities; };',
  'inline const std::vector<std::string> card_order='+list(names,str)+';',
  'inline const std::vector<std::pair<std::string,int>> field_order='+list(fields,f=>'{'+str(f.name)+','+integer(f.vp)+'}')+';',
  ...['art','effect'].map(key=>'inline const std::vector<std::string> field_'+key+'='+list(fields,f=>JSON.stringify(f[key]))+';'),
  'inline const std::map<std::string,Card> cards={',
  ...cards.map(c=>'{'+str(c.name)+',{'+[str(c.kind),integer(c.cost),integer(c.power),integer(c.copies),list(c.abilities||[],ability)].join(',')+'}},'),
  '};','}',''
];
fs.writeFileSync(process.argv[2],output.join('\n'));
