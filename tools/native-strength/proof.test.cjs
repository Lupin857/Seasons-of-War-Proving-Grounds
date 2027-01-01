'use strict';
const {validate,costs}=require('./proof.cjs');
const test=require('node:test'),assert=require('node:assert/strict');
const first={us:[10,20],samples:4,probes:2,unresolved:0};
const second={us:[30,50],samples:5,probes:4,unresolved:1};
const row={matchup:"next-vs-promoted",seed:12345,goal:10,rounds:6,winner:1,candidateSeat:0,seconds:4,scores:[10,11],costs:[first,second]};
test('reject wrong seat, deal, unfinished match or missing timing',()=>{
  validate(row,12345,0);
  for(const diff of [{matchup:"promoted-vs-reference"},{seed:0},{candidateSeat:1},{goal:5},{seconds:0},{winner:0},{scores:[10,10]},
    {scores:[7,9]},{costs:[first,{...second,us:[]}]},{costs:[first,{...second,unresolved:6}]}])
    assert.throws(()=>validate({...row,...diff},12345,0));
});
test('charge each decision to its policy across seat swaps',()=>{
  const results=[row,{...row,candidateSeat:1,costs:[second,first]}];
  assert.deepEqual(costs(results,0),{decisions:4,meanUs:15,p95Us:20,samples:8,probes:4,unresolved:0});
  assert.equal(costs(results,1).meanUs,40);
});
