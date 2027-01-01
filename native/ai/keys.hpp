#pragma once
#include "variant.hpp"
#include <cstring>

namespace oasis::ai::gd {
// Encode only the Variant shapes used by ai_tree._key and ai_search._world_key.
// Little-endian values, plain Arrays and insertion-ordered Dictionaries.
namespace detail {
struct Writer {
    Bytes bytes;
    Writer() { bytes.reserve(4096); }
    void word(Word x) {
        for (int shift : {0,8,16,24}) bytes.push_back(std::uint8_t(x >> shift));
    }
    void array_size(std::size_t count) { word(28); word(Word(count)); }
    void dictionary(std::size_t count) { word(27); word(Word(count)); }
    void put(bool value) { word(1); word(value); }
    void put(int value) { word(2); word(Word(value)); }
    void put(std::int64_t value) {
        if (value >= INT32_MIN && value <= INT32_MAX) return put(int(value));
        word(0x10002); word(Word(value)); word(Word(std::uint64_t(value) >> 32));
    }
    void put(float value) {
        Word bits;
        std::memcpy(&bits, &value, sizeof(bits));
        word(3); word(bits);
    }
    void text(std::string_view value,Word type) {
        word(type); word(Word(value.size()));
        bytes.insert(bytes.end(), value.begin(), value.end());
        while (bytes.size() % 4) bytes.push_back(0);
    }
    void put(std::string_view value) { text(value,4); }
    // Adding a missing dictionary key with dot syntax creates a StringName.
    void property(std::string_view value) { text(value,21); }
    void put(const char* value) { put(std::string_view(value)); }
    template<class T> void list(const T& values) {
        array_size(values.size());
        for (const auto& v : values) put(v);
    }
    template<class... T> void fields(const T&... values) { (put(values), ...); }

    void unit(const map::Unit& u) {
        bool extra = u.extra_gear_present || !u.gear.empty();
        dictionary(extra ? 5 : 4);
        fields("id",u.id,"name",u.name,"at",u.at,"gear",u.gear.empty() ? "" : u.gear.front());
        if (extra) {
            property("extra_gear");
            array_size(u.gear.empty() ? 0 : u.gear.size()-1);
            for (std::size_t i = 1; i < u.gear.size(); ++i) put(u.gear[i]);
        }
    }
    void orders(const map::Game& g, const std::array<int,3>& values) {
        dictionary(g.round_number ? 3 : 0);
        if (g.round_number) for (int i : {0,1,2}) fields(order_name(i),values[i]);
    }
    void player(const map::Game& g, int seat) {
        dictionary(9);
        fields("water",g.water[seat],"units");
        array_size(g.units[seat].size());
        for (auto& u : g.units[seat]) unit(u);
        put("recover"); array_size(g.recover[seat].size());
        for (auto& u : g.recover[seat]) unit(u);
        put("support"); list(g.support[seat]);
        put("gear"); list(g.gear[seat]);
        put("discard"); list(g.discard[seat]);
        fields("arm",g.arm[seat],"sh",g.sh[seat],"orders");
        orders(g, g.orders[seat]);
    }
    void order(const map::Order& o) {
        if (o.seat < 0) return dictionary(0);
        dictionary(o.pack_home >= 0 ? 6 : 3);
        const char* action = o.action < 0 ? "Draft" : order_name(o.action);
        if (o.action_first || o.action < 0) fields("action",action,"seat",o.seat);
        else fields("seat",o.seat,"action",action);
        fields("at",o.at);
        if (o.pack_home >= 0) {
            property("pack_home"); put(o.pack_home);
            property("pack_origin"); put(o.pack_origin);
            property("pack_limit"); put(o.pack_limit);
        }
    }
    void route(const map::Game& g) {
        dictionary(g.pack_from < 0 ? 0 : 2);
        if (g.pack_from >= 0) fields("from",g.pack_from,"to",g.pack_to);
    }
    void deployment(const map::Game& g) {
        if (g.deployment < 0) return dictionary(0);
        for (const auto& u : g.units[g.active]) if (u.id == g.deployment) {
            dictionary(2); put("unit"); unit(u); put("options"); list(g.deployment_options);
            return;
        }
        throw std::logic_error("missing deploying unit");
    }
    void memory(const map::Game& g) {
        array_size(2);
        for (const auto& bags : g.sightings) {
            array_size(bags.size());
            for (const auto& bag : bags) {
                dictionary(bag.token ? 3 : 2);
                put("places"); list(bag.places);
                put("faces"); array_size(bag.faces.size());
                for (const auto& face : bag.faces) {
                    dictionary(2); fields("name",face.name,"items"); list(face.items);
                }
                if (bag.token) { property("token"); put(true); }
            }
        }
        array_size(2);
        for (const auto& gear : g.seen_gear) list(gear);
        array_size(2);
        for (const auto& counts : g.unrevealed_orders) orders(g,counts);
    }
    void market(const map::Game& g, bool stock) {
        auto start = stock ? g.market.begin() + g.row_size : g.market.begin();
        auto end = stock ? g.market.end() : g.market.begin() + g.row_size;
        array_size(end-start);
        for (; start != end; ++start) put(*start);
    }
    void option(const Action& a) {
        auto& k = a.kind;
        if (k == "pass" || k == "skip") { array_size(1); put(k); }
        else if (k == "move") {
            array_size(a.keep.empty() ? 2 : 3);
            put(k); list(a.ids);
            if (!a.keep.empty()) list(a.keep);
        } else if (k == "plan") { array_size(3); fields(k,order_name(a.a),a.b); }
        else if (k == "sell_support") { array_size(3); fields(k,a.a,a.title); }
        else if (k == "buy" || k == "shift") { array_size(3); fields(k,a.a,a.b); }
        else { array_size(2); fields(k,a.a); }
    }
    void phase(const map::Game& g) {
        constexpr std::array<const char*,9> names{"draft","planning","resolve","shop","move",
            "score","produce_move","formation","battle"};
        put(names.at(g.phase));
    }
};
}

inline Bytes tree_key(const map::Game& g, int viewer, const std::vector<Action>& options) {
    detail::Writer w;
    w.array_size(24);
    w.phase(g); w.fields(g.round_number,g.first); w.list(g.scores); w.player(g,viewer);
    const int other = 1-viewer;
    std::array<int,10> backs{};
    for (const auto& u : g.units[other]) ++backs.at(2*u.at + (u.name == "Drifter"));
    w.word(30); w.word(10);
    for (int n : backs) w.word(n);
    w.put(g.water[other]); w.list(g.support[other]);
    w.fields(g.arm[other],g.sh[other],int(g.recover[other].size()),int(g.gear[other].size()));
    w.memory(g);
    std::size_t tokens = 0;
    for (const auto& stack : g.stacks) tokens += stack.size();
    w.array_size(tokens);
    for (int at : {0,1,2,3,4}) for (const auto& token : g.stacks[at]) {
        w.array_size(3);
        w.fields(at,token.seat,token.seat == viewer ? order_name(token.action) : "");
    }
    w.order(g.order); w.list(g.draft); w.put(g.produce_moves); w.route(g); w.market(g,false);
    w.array_size(3);
    for (const auto& deck : g.unit_decks) w.put(int(deck.size()));
    if (g.phase == map::ShopVisit) {
        if (g.active != viewer) throw std::logic_error("private Shop menu");
        w.array_size(12); w.list(g.hand); w.list(g.fence_offers); w.list(g.pending_offers);
        w.fields(g.unit_buys,g.market_buys,g.draws,g.offer_source,g.fallback,g.workshop,g.fence_count);
        w.deployment(g); w.put(g.workshop_buys);
    } else w.array_size(0);
    w.array_size(options.size());
    for (auto& action : options) w.option(action);
    return std::move(w.bytes);
}

// Probe cache only. Never accept an authoritative match here or expose this
// key to a policy, a public report, or a cross-decision cache.
inline Bytes world_key(const map::Game& g) {
    detail::Writer w;
    w.array_size(34);
    w.put(g.active); w.phase(g); w.fields(g.first,g.target,g.round_number); w.list(g.scores);
    w.array_size(3);
    for (int i : {0,1,2}) {
        auto found = std::find_if(map::field_order.begin(),map::field_order.end(),
            [&](const auto& field) { return field.first == g.field_names[i]; });
        auto j = found - map::field_order.begin();
        w.dictionary(4);
        w.fields("name",g.field_names[i],"art",map::field_art.at(j),"effect",map::field_effect.at(j),"vp",float(g.vp[i]));
    }
    w.array_size(g.stacks.size());
    for (const auto& stack : g.stacks) {
        w.array_size(stack.size());
        for (auto& token : stack) w.order(token);
    }
    w.put(g.next_id); w.array_size(2); w.player(g,0); w.player(g,1); w.memory(g);
    w.list(g.draft); w.order(g.order); w.fields(g.produce_moves,g.workshop_buys);
    w.route(g); w.deployment(g); w.put(std::int64_t(g.rng_state));
    w.array_size(3);
    for (const auto& deck : g.unit_decks) w.list(deck);
    w.market(g,true); w.market(g,false); w.list(g.hand);
    w.fields(g.draws,g.unit_buys,g.market_buys,g.fallback,g.workshop,g.fence_count);
    w.list(g.fence_offers); w.put(g.offer_source); w.list(g.pending_offers);
    static const auto gear_names = [] {
        std::vector<std::string> names;
        for (const auto& name : map::card_order) {
            const auto& spec = map::cards.at(name);
            if (spec.kind == "gear" && spec.copies > 0) names.push_back(name);
        }
        return names;
    }();
    w.list(gear_names);
    return std::move(w.bytes);
}
}
