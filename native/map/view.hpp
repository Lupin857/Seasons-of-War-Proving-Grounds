#pragma once
#include "../ai/keys.hpp"

namespace oasis::map {
// Trusted state transfer for the private local rules adapter only. Carries
// both players' secrets. Never expose to a policy, UI widget, log or network.
namespace view_detail {
using Writer = ai::gd::detail::Writer;

inline void board(Writer& w, const Game& g) {
    w.dictionary(3);
    w.fields("next_id",g.next_id,"fields");
    w.array_size(g.field_names.size());
    for (int i : {0,1,2}) {
        const auto it = std::find_if(field_order.begin(),field_order.end(),
            [&](const auto& f){ return f.first == g.field_names[i]; });
        const auto index = it - field_order.begin();
        w.dictionary(4);
        w.fields("name",g.field_names[i],"art",field_art.at(index),
                 "effect",field_effect.at(index),"vp",float(g.vp[i]));
    }
    w.put("stacks"); w.array_size(g.stacks.size());
    for (const auto& pile : g.stacks) {
        w.array_size(pile.size());
        for (const auto& order : pile) w.order(order);
    }
}

inline void market(Writer& w, const Game& g) {
    w.dictionary(17);
    w.fields("offers_ready",g.ready(),"sales_open",g.sales_open(),"draw_allowed");
    w.array_size(g.unit_decks.size());
    for (int tier = 1; tier <= int(g.unit_decks.size()); ++tier) w.put(g.can_draw(tier));
    w.put("unit_decks"); w.array_size(g.unit_decks.size());
    for (const auto& deck : g.unit_decks) w.list(deck);
    w.put("stock"); w.market(g,true);
    w.put("row"); w.market(g,false);
    w.put("hand"); w.list(g.hand);
    w.fields("draws",g.draws,"unit_buys",g.unit_buys,"market_buys",g.market_buys,
             "fallback",g.fallback,"workshop",g.workshop,"fence_count",g.fence_count,
             "offer_source",g.offer_source);
    w.put("fence_offers"); w.list(g.fence_offers);
    w.put("pending_offers"); w.list(g.pending_offers);
    static const auto gear = [] {
        std::vector<std::string> names;
        for (const auto& name : card_order)
            if (cards.at(name).kind == "gear" && cards.at(name).copies > 0) names.push_back(name);
        return names;
    }();
    w.put("gear_names"); w.list(gear);
}

inline void encounter(Writer& w, const Game& g) {
    if (g.phase != Formation && g.phase != Battle) return w.dictionary(0);
    const auto& b = g.battle;
    w.dictionary(5);
    w.fields("at",b.at,"attacker",b.attacker,"armies");
    w.array_size(2);
    for (const auto& army : b.armies) {
        w.array_size(army.size());
        for (const auto& unit : army) w.unit(unit);
    }
    w.put("bonuses"); w.array_size(2);
    for (const auto& bonus : b.bonuses) {
        w.dictionary(2);
        w.fields("arm",bonus.arm,"sh",bonus.sh);
    }
    w.fields("attack_size",b.attack_size);
}

inline void snapshot_unit(Writer& w,const combat::UnitSnapshot& u) {
    w.dictionary(14);
    w.fields("uid",u.uid,"name",u.name,"copy",u.copy,"pow",u.pow,"lvl",1,"dmg",u.dmg,
        "gear",u.gear.empty() ? "" : u.gear.front(),"arm",u.arm,"sh",u.sh,"tr",0,"sp");
    w.array_size(0);
    w.fields("sw",0,"map_id",u.map_id,"extra_gear");
    w.array_size(u.gear.empty()?0:u.gear.size()-1);
    for(std::size_t i=1;i<u.gear.size();++i)w.put(u.gear[i]);
}
inline void playback(Writer& w,const combat::Playback& frames) {
    w.array_size(frames.size());
    for(const auto& f:frames) {
        w.dictionary(7);
        w.fields("label",f.label,"kind",f.kind,"lines"); w.list(f.lines);
        w.put("events"); w.array_size(f.events.size());
        for(const auto& e:f.events) {
            w.dictionary(5);
            w.fields("kind",e.kind,"from_uid",e.from_uid,"to_uid",e.to_uid,"value",e.value,"text",e.text);
        }
        w.put("moves"); w.array_size(f.moves.size());
        for(const auto& m:f.moves) {
            w.dictionary(6);
            w.fields("uid",m.uid,"seat",m.seat,"kind",m.kind,"from",m.from,"to",m.to,"index",m.index);
        }
        w.put("notes"); w.array_size(f.notes.size());
        for(const auto& n:f.notes) {
            w.dictionary(7);
            w.fields("source",n.source,"uid",n.uid,"seat",n.seat,"level",1,"targets");
            w.list(n.targets); w.fields("kind",n.kind,"copy",n.copy);
        }
        w.put("snap"); w.array_size(2);
        for(const auto& side:f.snap) {
            w.dictionary(5);
            w.put("charge");
            if(side.charge)snapshot_unit(w,*side.charge);else w.word(0);
            w.put("deck"); w.array_size(side.deck.size());
            for(const auto& u:side.deck)snapshot_unit(w,u);
            w.put("grave"); w.array_size(side.grave.size());
            for(const auto& u:side.grave)snapshot_unit(w,u);
            w.put("tail"); w.array_size(0); w.fields("sil",0);
        }
    }
}
inline void outcome(Writer& w, const Game& g,const combat::Playback& frames) {
    if (g.phase != Battle) return w.dictionary(0);
    const auto& r = g.result;
    w.dictionary(9);
    w.put("frames"); playback(w,frames);
    w.fields("winner",r.winner,"reason",r.reason,"left"); w.list(r.left);
    w.put("water"); w.list(r.water);
    w.put("losses"); w.list(r.losses);
    w.put("map_survivors"); w.array_size(2);
    for (const auto& army : r.map_survivors) {
        w.array_size(army.size());
        for (const auto& u : army) {
            w.dictionary(3);
            w.fields("map_id",u.map_id,"gear",u.gear.empty() ? "" : u.gear.front(),"extra_gear");
            w.array_size(u.gear.empty() ? 0 : u.gear.size()-1);
            for (std::size_t i = 1; i < u.gear.size(); ++i) w.put(u.gear[i]);
        }
    }
    auto equipment = [&](const auto& items) {
        w.dictionary(items.size());
        for (const auto& entry : items) { w.put(entry.first); w.list(entry.second); }
    };
    w.put("defeated_gear"); equipment(r.defeated_gear);
    w.put("discarded"); equipment(r.discarded);
}
}

inline std::vector<std::uint8_t> view_bytes(const Game& g,const combat::Playback& frames={},std::string_view note={}) {
    view_detail::Writer w;
    w.dictionary(23);
    w.put("phase"); w.phase(g);
    w.fields("target",g.target,"round_number",g.round_number,"active",g.active,
             "first",g.first,"winner",g.winner,"scores"); w.list(g.scores);
    w.put("draft"); w.list(g.draft);
    w.put("board"); view_detail::board(w,g);
    w.put("players"); w.array_size(2); w.player(g,0); w.player(g,1);
    w.put("memory"); w.array_size(3); w.memory(g);
    w.put("order"); w.order(g.order);
    w.fields("produce_moves",g.produce_moves,"workshop_buys",g.workshop_buys,"pack_route"); w.route(g);
    w.put("deployment"); w.deployment(g);
    w.put("effect_log"); w.array_size(g.effect_log.size());
    for (const auto& e : g.effect_log) {
        w.dictionary(5);
        w.fields("trigger",e.trigger,"seat",e.seat,"source",e.source,"type",e.type,"amount",e.amount);
    }
    w.put("battle"); view_detail::encounter(w,g);
    w.put("round_points"); w.array_size(g.round_points.size());
    for (const auto& p : g.round_points) {
        w.dictionary(3);
        w.fields("at",p.at,"seat",p.seat,"points",p.points);
    }
    w.put("market"); view_detail::market(w,g);
    w.fields("rng_state",std::int64_t(g.rng_state),"note",note,"result");
    view_detail::outcome(w,g,frames);
    return std::move(w.bytes);
}
}
