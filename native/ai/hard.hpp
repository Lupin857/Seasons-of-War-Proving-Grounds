#pragma once
#include "policy.hpp"
#include "position.hpp"
#include "variant.hpp"
#include "keys.hpp"
#include <numeric>
#include <cmath>

namespace oasis::ai {
using Lineup = std::vector<combat::Entry>;
struct Decision {
    Action action;
    Lineup lineup;
    std::uint32_t tie=0;
    int samples=0,wins=0,terminal=0,quick=0,loss=0,deep=0,deep_wins=0,deep_quick=0,deep_loss=0;
    int probes=0,hits=0,replies=0,adaptations=0,follow=0;
    int pass_probes=0,pass_wins=0,pass_unresolved=0,gear_probes=0,gear_worlds=0,gear_combats=0;
    int gear_wins=0,gear_unresolved=0,gear_decisive=0;
    int work=0;
    int tree_steps=0,tree_depth=0,tree_reserve=0;
    double estimate=0;
};
inline bool settle(map::Game& g,Lineup a,Lineup b) {
    return g.enter_battle({{std::move(a),std::move(b)}}) && g.finish_battle();
}
inline int decision_seat(const map::Game& g,int forming) {
    return g.phase==map::Formation?forming:g.phase==map::Score?g.first_chooser():g.active;
}
inline std::int64_t planning_tie(const map::Game& g,int viewer){
    if(g.phase!=map::Planning||g.scores[1-viewer]+std::accumulate(g.vp.begin(),g.vp.end(),0)<g.target)return 0;
    gd::ArrayHash visible;
    for(int i=0;i<5;++i)for(auto& o:g.stacks[i])
        visible.add(gd::array({i,o.seat,o.seat==viewer?gd::order_name(o.action):""}));
    return std::int64_t(visible.token().value)+1;
}
inline std::vector<Decision> menu(const map::Game& g,int viewer,int round,bool early){
    std::vector<Decision> v;
    if(g.phase==map::Formation){
        for(auto& line:formations(g,viewer)){
            Decision d{};
            d.action.kind="formation";
            d.tie=gd::hash_array({viewer,round,gd::formation_action(line)});
            d.lineup=std::move(line);
            v.push_back(std::move(d));
        }
    }else for(auto& a:choices(g,early)){
        Decision d{};
        d.tie=gd::hash_array({viewer,round,a});
        d.action=std::move(a);
        v.push_back(std::move(d));
    }
    return v;
}
inline Lineup opponent(const map::Game& g,int viewer,int round,int sample) {
    if(g.phase!=map::Formation)return {};
    auto lines=formations(g,1-viewer);
    return lines.at(sample?gd::hash_array({sample,viewer,round})%lines.size():0);
}
inline void begin(map::Game& g,const Decision& d,int viewer,const Lineup& answer) {
    bool valid=g.phase==map::Formation ? (viewer?settle(g,answer,d.lineup):settle(g,d.lineup,answer)) : apply(g,d.action);
    if(!valid)throw std::logic_error("invalid root "+d.action.kind);
}

// Incumbent search. Each reply sees a newly sampled position from the
// responder's own perspective, never the actual private rival lineup.
struct Hard {
    std::map<gd::Bytes,Action> answers;
    std::vector<Decision> rows;
    int selected=-1,viewer=-1,round=0;
    std::int64_t tie=0;
    Hard() = default;
    bool better(int i,int j) const {
        auto& a=rows[i];auto& b=rows[j];
        if(std::abs(a.estimate-b.estimate)>=1e-5)return a.estimate>b.estimate;
        auto rate=[](auto& d,bool loss){
            if(d.deep)return double(loss?d.deep_loss:d.deep_quick)/d.deep;
            return double(loss?d.loss:d.quick)/std::max(1,d.samples);
        };
        if(rate(a,false)!=rate(b,false))return rate(a,false)>rate(b,false);
        if(tie&&a.estimate==0&&b.estimate==0){
            if(rate(a,true)!=rate(b,true))return rate(a,true)<rate(b,true);
            return gd::hash_array({tie,a.tie})>gd::hash_array({tie,b.tie});
        }
        return a.tie>b.tie;
    }
    bool probe(map::Game& g,Decision& d,int sample,bool& answered,bool& adapted,bool& follow) {
        if(adapted||g.phase==map::Score||g.phase==map::Draft||g.phase==map::Formation)return false;
        if(g.phase==map::ShopVisit&&!g.ready()&&g.deployment<0)return false;
        const bool rival=g.active!=viewer;
        if(rival&&answered)return false;
        if(!rival&&!answered&&!(follow&&(g.phase==map::ShopVisit||g.phase==map::Move||g.phase==map::ProduceMove)))return false;
        auto options=choices(g,false);
        if(options.size()<2)return false;
        gd::detail::Writer key;
        key.array_size(4);
        key.put(sample);
        key.array_size(std::min<size_t>(6,options.size()));
        if(options.size()>6){
            for(int i=0;i<6;i++)key.option(options[(i*options.size()/6+sample)%options.size()]);
        }else for(auto& a:options)key.option(a);
        const auto position=observe(g,g.active);
        for(int i=0;i<2;++i){
            auto w=sample_game(position,104729LL+sample*3571LL+std::max(1,g.round_number)*173+g.active*31+i*7919);
            auto bytes=gd::world_key(w);
            key.bytes.insert(key.bytes.end(),bytes.begin(),bytes.end());
        }
        auto hit=answers.find(key.bytes);
        if(hit==answers.end()){
            Hard sub(g,-1,2,sample);
            for(auto& row:sub.rows)d.probes+=row.samples;
            hit=answers.emplace(std::move(key.bytes),sub.rows.at(sub.selected).action).first;
        }else ++d.hits;
        if(!apply(g,hit->second))throw std::logic_error("invalid probe");
        if(rival){answered=true;++d.replies;}
        else if(answered){adapted=true;++d.adaptations;}
        else ++d.follow;
        follow=false;
        return true;
    }
    void run(map::Game g,Decision& d,int sample,bool deep,const Lineup& answer) {
        Policy p;
        p.begin_rollout(gd::hash_array({viewer,round,sample}));
        begin(g,d,viewer,answer);
        bool answered=false,adapted=false;
        auto& k=d.action.kind;
        bool follow=k=="draw"||k=="reveal"||k=="buy"||k=="sell"||k=="sell_support";
        for(;;){
            for(int i=0;g.phase!=map::Score;i++){
                if(i>=120)throw std::logic_error("rollout step limit");
                // Godot returns from advance_round on each probe and resumes
                // with a fresh guard. A probe consumes a legal action.
                if(deep&&probe(g,d,sample,answered,adapted,follow)){i=-1;continue;}
                bool ok;
                if(g.phase==map::Formation)ok=settle(g,formation(g,0),formation(g,1));
                else if(g.phase==map::Draft)ok=g.pick_draft(g.active,p.draft_pick(g));
                else ok=p.resolve(g);
                if(!ok)throw std::logic_error("invalid rollout");
            }
            if(g.winner>=0||g.round_number>=round+17)break;
            if(!g.next_round(g.first_chooser(),p.projected_starter(g),recovery_choices(g)))throw std::logic_error("invalid initiative");
        }
        const bool win=g.winner==viewer,immediate=g.round_number==round,loss=g.winner==1-viewer&&immediate;
        ++d.samples;d.terminal+=g.winner>=0;d.wins+=win;d.quick+=win&&immediate;d.loss+=loss;
        if(deep){++d.deep;d.deep_wins+=win;d.deep_quick+=win&&immediate;d.deep_loss+=loss;}
        d.estimate=d.deep?double(d.deep_wins)/d.deep:double(d.wins)/d.samples;
    }
    explicit Hard(const map::Game& g,int forming=-1,int blocks=1,int probe_index=-1) {
        viewer=decision_seat(g,forming);
        if(viewer<0||viewer>1)throw std::invalid_argument("decision seat");
        round=std::max(1,g.round_number+int(g.phase==map::Score));
        bool probing=probe_index>=0;
        blocks=std::clamp(blocks,1,4);
        tie=probing?0:planning_tie(g,viewer);
        rows=menu(g,viewer,round,false);
        if(probing&&rows.size()>6){
            auto all=std::move(rows);rows.clear();
            for(int i=0;i<6;++i)rows.push_back(all.at((i*all.size()/6+probe_index)%all.size()));
        }
        if(rows.empty())return;
        selected=0;
        if(rows.size()==1)return;
        auto root=observe(g,viewer);
        std::vector<int> pool(rows.size());
        std::iota(pool.begin(),pool.end(),0);
        auto wave=[&](int sample,bool deep){
            std::int64_t seed=probing?104729LL+probe_index*3571LL:1009LL;
            auto w=sample_game(root,seed+round*173+viewer*31+sample*7919LL);
            auto answer=opponent(w,viewer,round,sample);
            for(auto i=pool.rbegin();i!=pool.rend();++i)run(w,rows[*i],sample,deep,answer);
        };
        int samples=probing?1:5;
        for(int i=samples*blocks-1;i>=0;--i)if(probing?i==0:i%5<3)wave(i,false);
        if(tie&&std::all_of(rows.begin(),rows.end(),[](auto& d){return !d.wins;})&&
           std::any_of(rows.begin(),rows.end(),[](auto& d){return d.loss>0;}))
            for(int i=blocks*3-1;i>=0;--i)wave(20000+i,false);
        std::stable_sort(pool.begin(),pool.end(),[&](int a,int b){return better(a,b);});
        pool.resize(std::min(pool.size(),size_t(probing?3:4)));
        for(int i=samples*blocks-1;i>=0;--i)if(probing?i>0:i%5>=3)wave(i,!probing);
        if(!probing){
            int top=0;
            for(int i:pool)top=std::max(top,rows[i].deep_wins);
            auto leaders=pool;
            leaders.erase(std::remove_if(leaders.begin(),leaders.end(),[&](int i){return rows[i].deep_wins<top-1;}),leaders.end());
            if(leaders.size()>1){
                pool=std::move(leaders);
                for(int i=blocks-1;i>=0;--i)wave(10000+i,true);
            }
        }
        selected=pool.front();
        for(int i:pool)if(better(i,selected))selected=i;
    }
};
}
