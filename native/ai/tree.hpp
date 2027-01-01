#pragma once
#include "search.hpp"
#include "continuation.hpp"
#include <ostream>

namespace oasis::ai {
struct Tree {
    std::vector<Decision> rows;
    int selected=-1;
    explicit Tree(const map::Game& source,int forming=-1,int blocks=1,std::ostream* trace=nullptr){
        int viewer=decision_seat(source,forming);
        if(viewer<0||viewer>1)throw std::invalid_argument("decision seat");
        int round=std::max(1,source.round_number+int(source.phase==map::Score));
        rows=menu(source,viewer,round,true);
        if(rows.size()<2){
            if(!rows.empty())selected=0;
            return;
        }
        auto tie=planning_tie(source,viewer);
        std::vector<Tie> ties;
        for(auto& row:rows)ties.push_back({row.tie,gd::hash_array({tie,row.tie})});
        Search search(ties,blocks,tie!=0);
        auto root=observe(source,viewer);
        std::map<gd::Bytes,int> observed;
        int batch=-1;
        map::Game world;
        Lineup answer;
        while(!search.done()){
            auto& d=rows.at(search.begin());
            if(batch!=search.batch_id()){
                batch=search.batch_id();
                world=sample_game(root,1009LL+round*173+viewer*31+batch*7919LL);
                answer=opponent(world,viewer,round,batch);
            }
            map::Game g=world;
            if(trace)*trace<<"T "<<batch<<" "<<(&d-rows.data())<<"\n";
            Policy p;
            p.begin_rollout(gd::hash_array({viewer,round,batch}));
            Continuation c(g,p,d,batch);
            ShopEntry entry;
            if(g.phase==map::ShopVisit){
                entry=c.shop_entry();
                c.shop_track(entry,d.action);
            }
            begin(g,d,viewer,answer);
            auto advance=[&](){
                if(g.phase==map::Draft)return g.pick_draft(g.active,p.draft_pick(g));
                if(g.phase==map::Formation)return c.resolve_formation();
                return c.resolve_turn();
            };
            for(;;){
                ++d.work;
                for(int i=0;g.phase!=map::Score;++i){
                    if(i>=120)throw std::logic_error("tree prefix limit");
                    if(!search.can_extend()){
                        if(g.phase==map::ShopVisit&&!entry.empty()&&!c.visit_shop(entry))
                            throw std::logic_error("tracked shop");
                        break;
                    }
                    if(g.phase!=map::ShopVisit)entry={};
                    if(g.phase==map::Formation||g.active!=viewer){
                        if(!advance())throw std::logic_error("invalid projected response");
                        continue;
                    }
                    auto actions=choices(g,true);
                    if(actions.empty())throw std::logic_error("missing menu");
                    int pick=0;
                    if(actions.size()>1){
                        auto key=gd::tree_key(g,viewer,actions);
                        auto hash=gd::hash_bytes(key);
                        if(trace){
                            constexpr char hex[]="0123456789abcdef";
                            *trace<<"X ";
                            for(auto x:key)*trace<<hex[x>>4]<<hex[x&15];
                            *trace<<"\n";
                        }
                        auto offset=hash%actions.size();
                        int id=observed.emplace(std::move(key),int(observed.size())).first->second;
                        pick=search.select(id,int(actions.size()),int(offset),g.phase==map::ShopVisit);
                        if(trace)*trace<<"K "<<hash<<" "<<actions.size()<<" "<<pick<<"\n";
                        if(pick<0){
                            if(g.phase!=map::ShopVisit||!c.visit_shop(entry))throw std::logic_error("invalid shop delegation");
                            break;
                        }
                    }
                    auto& action=actions.at(pick);
                    if(g.phase==map::ShopVisit){
                        if(entry.empty())entry=c.shop_entry();
                        c.shop_track(entry,action);
                    }
                    if(!apply(g,action))throw std::logic_error("tree prefix action");
                }
                for(int i=0;g.phase!=map::Score;++i){
                    if(i>=120||!advance())throw std::logic_error("invalid tree rollout");
                }
                if(trace)*trace<<"P "<<g.round_number<<" "<<g.scores[0]<<" "<<g.scores[1]<<" "<<g.water[0]<<" "<<g.water[1]<<" "<<std::int64_t(p.stream_state(0))<<" "<<std::int64_t(p.stream_state(1))<<"\n";
                if(g.winner>=0||g.round_number>=round+17)break;
                if(!g.next_round(g.first_chooser(),p.projected_starter(g),recovery_choices(g)))
                    throw std::logic_error("tree initiative");
            }
            d.terminal+=g.winner>=0;
            search.finish(g.winner<0?Search::Outcome::unresolved:g.winner==viewer?Search::Outcome::win:Search::Outcome::loss,g.round_number==round);
        }
        selected=search.best();
        for(size_t i=0;i<rows.size();++i){
            const auto& stat=search.report().at(i);
            auto& d=rows[i];
            d.samples=stat.samples;d.wins=stat.wins;d.quick=stat.quick_wins;d.loss=stat.quick_losses;
            d.tree_steps=stat.steps;d.tree_depth=stat.depth;d.tree_reserve=stat.reserve;
        }
    }
};
}
