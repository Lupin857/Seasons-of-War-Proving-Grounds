#pragma once
#include "deal.hpp"
#include <chrono>
#include <fstream>
#include <iostream>
#include <sstream>
#include <stdexcept>
using namespace oasis::map;
using Vec=std::vector<int>;
struct Command {
    int op,a,b,c;
    bool apply(Game& g) const {
        switch(op) {
            case 0:return g.pick_draft(a,b);
            case 1:return g.place_order(a,b,c);
            case 2:return g.reveal(a);
            case 3:return g.move({a});
            case 4:return g.finish_order();
            case 5:return g.next_round(a,b);
            case 6:return g.draw_pair(a);
            case 7:return g.buy(a,b);
            case 8:return g.skip_fence();
            case 9:return g.deploy_pipewalker(a);
            case 10:return g.sell(a,b);
            case 11:return g.sell_support(a,card_order.at(b));
            case 12:return g.reorder_support(g.active,a,b);
            case 13:return g.produce_shift(a,b);
            default:throw std::runtime_error("bad opcode");
        }
    }
};
struct Replay { Game start; std::vector<Command> commands; };
inline Vec snapshot(const Game& g,const std::vector<std::string>& titles) {
    Vec v{g.phase,g.round_number,g.active,g.first,g.winner};
    auto order=[&](Order o){v.insert(v.end(),{o.seat,o.action,o.at});};
    auto title=[&](const std::string& s){v.push_back(int(std::find(titles.begin(),titles.end(),s)-titles.begin()));};
    order(g.order);
    for(int i=0;i<2;i++){
        v.insert(v.end(),{g.scores[i],g.water[i],int(g.units[i].size())});
        for(auto& u:g.units[i]){v.insert(v.end(),{u.id,u.at});title(u.name);}
        for(auto& pool:{g.orders[i],g.unrevealed_orders[i]})v.insert(v.end(),pool.begin(),pool.end());
    }
    for(auto& stack:g.stacks){v.push_back(int(stack.size()));for(auto o:stack)order(o);}
    v.push_back(int(g.draft.size()));
    for(auto& s:g.draft)title(s);
    for(auto& s:g.market)title(s);
    v.insert(v.end(),{g.draws,g.unit_buys,g.market_buys,int(g.fallback)});
    auto pile=[&](const auto& cards){
        v.push_back(int(cards.size()));
        for(const auto& name:cards)title(name);
    };
    for(const auto& deck:g.unit_decks)pile(deck);
    pile(g.hand);
    v.insert(v.end(),{g.next_id,g.row_size,g.fence_count,int(g.workshop),g.workshop_buys,g.produce_moves,
                      g.pack_from,g.pack_to});
    if(g.offer_source.empty())v.push_back(-1);else title(g.offer_source);
    v.push_back(g.deployment);
    v.push_back(int(g.deployment_options.size()));
    v.insert(v.end(),g.deployment_options.begin(),g.deployment_options.end());
    pile(g.fence_offers);pile(g.pending_offers);
    for(int i=0;i<2;++i){
        v.insert(v.end(),{g.arm[i],g.sh[i]});
        pile(g.support[i]);pile(g.gear[i]);pile(g.discard[i]);pile(g.seen_gear[i]);
    }
    static const std::vector<std::string> events{"PRODUCE","CARD_BOUGHT","UNIT_BOUGHT","UNIT_SOLD"};
    static const std::vector<std::string> types{"GAIN_WATER","GAIN_MIGHT","GAIN_SHIELD","WORKSHOP_BUY","GRANT_MOVE"};
    v.push_back(int(g.effect_log.size()));
    for(const auto& e:g.effect_log){
        v.push_back(int(std::find(events.begin(),events.end(),e.trigger)-events.begin()));
        v.push_back(e.seat);
        title(e.source);
        v.push_back(int(std::find(types.begin(),types.end(),e.type)-types.begin()));
        v.push_back(e.amount);
    }
    return v;
}
inline std::istream& read_deal(std::istream& in,Game& out,int* seed_out=nullptr){
    char tag;
    int seed,len;
    std::int64_t state;
    in>>tag>>seed>>state;
    if(tag!='G')throw std::runtime_error("invalid deal");

    Game d;
    for(int i=0;i<3;i++){
        int field;
        in>>field>>d.vp[i]>>d.reservoir[i]>>d.spigot[i]>>d.river[i];
        d.field_names[i]=field_order.at(field).first;
    }
    in>>len;
    if(len<4||len>8192)throw std::runtime_error("invalid deal");
    for(int i=0;i<len+4;i++){int id;in>>id;(i<4?d.draft:d.market).push_back(card_order.at(id));}
    for(auto& deck:d.unit_decks){
        in>>len;
        if(len<0||len>8192)throw std::runtime_error("invalid deal");
        for(int i=0;i<len;i++){int id;in>>id;deck.push_back(card_order.at(id));}
    }
    out=deal(seed);
    const Game& g=out;
    if(g.rng_state!=std::uint64_t(state)||g.vp!=d.vp||g.field_names!=d.field_names||
        g.reservoir!=d.reservoir||g.spigot!=d.spigot||g.river!=d.river||
        g.draft!=d.draft||g.market!=d.market||g.unit_decks!=d.unit_decks)throw std::runtime_error("seeded deal mismatch");
    if(seed_out)*seed_out=seed;
    return in;
}

inline Vec extended(const Game& g) {
    auto v=snapshot(g,card_order);
    auto name=[&](const std::string& s){v.push_back(int(std::find(card_order.begin(),card_order.end(),s)-card_order.begin()));};
    auto items=[&](const auto& names){v.push_back(int(names.size()));for(auto& s:names)name(s);};
    auto unit=[&](const Unit& u){v.insert(v.end(),{u.id,u.at});name(u.name);items(u.gear);};
    v.insert(v.end(),{g.order.pack_origin,g.order.pack_home,g.order.pack_limit});
    for(int seat:{0,1}){
        for(auto& u:g.units[seat])items(u.gear);
        v.push_back(int(g.recover[seat].size()));
        for(auto& u:g.recover[seat])unit(u);
        v.push_back(int(g.sightings[seat].size()));
        for(auto& b:g.sightings[seat]){
            v.insert(v.end(),{int(b.token),int(b.places.size())});
            v.insert(v.end(),b.places.begin(),b.places.end());
            v.push_back(int(b.faces.size()));
            for(auto& f:b.faces){name(f.name);items(f.items);}
        }
    }
    if(g.phase==Formation||g.phase==Battle){
        auto& b=g.battle;
        v.insert(v.end(),{b.at,b.attacker,b.attack_size});
        for(int seat:{0,1}){
            v.insert(v.end(),{b.bonuses[seat].arm,b.bonuses[seat].sh,int(b.armies[seat].size())});
            for(auto& u:b.armies[seat])unit(u);
        }
    }
    if(g.phase==Battle){
        auto& r=g.result;
        v.push_back(r.winner);
        for(int seat:{0,1}){
            v.insert(v.end(),{r.water[seat],int(r.map_survivors[seat].size())});
            for(auto& u:r.map_survivors[seat]){v.push_back(u.map_id);items(u.gear);}
        }
    }
    return v;
}
