'use strict';
// Instrument a disposable copy. The ordinary match binary stays timing-free
// inside search. Compare only runs that pass the full search transcript.
const fs=require('node:fs'), path=require('node:path');
const root=path.resolve(__dirname,'..');
const stage=fs.mkdtempSync(path.join(root,'.playtest','hard-profile-'));
for(const dir of ['ai','map','combat']) {
  fs.mkdirSync(path.join(stage,dir));
  for(const name of fs.readdirSync(path.join(root,'native',dir))) {
    if(name.endsWith('.hpp') || name==='match.cpp')
      fs.copyFileSync(path.join(root,'native',dir,name),path.join(stage,dir,name));
  }
}
const timer=`
#include <chrono>
#include <iostream>
namespace profile {
using Clock=std::chrono::steady_clock;
enum Part {Search,Rollout,Probe,Setup,Round,Combat,World,Enter,Finish,Prepare,Resolve,End};
struct Counters { long long ns[End+9]{}, calls[End+9]{}; };
Counters current,total;
struct Scope {
    int part;
    Scope *parent;
    static inline Scope *top=nullptr;
    Clock::time_point start;
    long long children=0;
    Scope(int i):part(i),parent(top),start(Clock::now()){top=this;}
    ~Scope(){
        auto elapsed=std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now()-start).count();
        current.ns[part]+=elapsed-children;
        ++current.calls[part];
        if(parent)parent->children+=elapsed;
        top=parent;
    }
};
void collect(int seat) {
    if(seat==1) for(int i=0;i<End+9;i++){
        total.calls[i]+=current.calls[i]; total.ns[i]+=current.ns[i];
    }
    current={};
}
void print() {
    const char* names[]={"search","rollout","probe","setup","next_round","formation_build","world","battle_enter","battle_finish","combat_prepare","combat_resolve","draft","planning","resolve","shop","move","score","produce_move","formation","battle"};
    for(int i=0;i<End+9;i++)if(total.calls[i])
        std::cout<<"PROFILE "<<names[i]<<" "<<total.calls[i]<<" "<<total.ns[i]/1000000.<<" ms\\n";
}
}
`;
function edit(file,edits) {
  const target=path.join(stage,'ai',file);
  let s=fs.readFileSync(target,'utf8');
  for(const [key,value] of edits) {
    if(s.split(key).length!==2)throw Error('Instrumentation site changed: '+key);
    s=s.replace(key,()=>value);
  }
  fs.writeFileSync(target,s);
}
function scope(key,label){return [key,key+' profile::Scope measure'+label+'(profile::'+label+');'];}
edit('../map/battle.hpp',[
  scope('inline bool Game::enter_battle(const combat::Input& input, combat::Playback* frames) {','Enter'),
  scope('inline bool Game::finish_battle() {','Finish')
]);
edit('../combat/resolver.hpp',[
  scope('inline Result resolve(const Input& input) {','Prepare'),
  scope('inline Result resolve(const Prepared& input) {','Resolve')
]);
edit('hard.hpp',[
  scope('int probe_index=-1) {','Setup'),
  scope('bool& adapted,bool& follow) {','Probe'),
  scope('bool deep,const Lineup& answer) {','Rollout'),
  scope('auto wave=[&](int sample,bool deep){','World'),
  ['if(g.phase==map::Formation)ok=settle','profile::Scope phaseTime(g.phase==map::Formation?int(profile::Combat):int(profile::End)+g.phase); if(g.phase==map::Formation)ok=settle'],
  ['if(!g.next_round','profile::Scope roundTimer(profile::Round); if(!g.next_round']
]);
edit('match.cpp',[
  ['#include "../map/session.hpp"',timer+'\n#include "../map/session.hpp"'],
  ['if(!game.step(&report))throw std::runtime_error("session rejected action");','{profile::Scope timer(profile::Search); if(!game.step(&report))throw std::runtime_error("session rejected action");} profile::collect(report.seat);'],
  ['if(!compare)return 0;', 'if(!compare)return 2;'],
  ['std::cout<<"PASS autonomous match "', 'profile::print(); std::cout<<"PASS autonomous match "']
]);
console.log(stage);
