#pragma once
#include "world.hpp"
#include "../map/game.hpp"

namespace oasis::ai {
// Own cards and public state accompanying the minimal allocation observation.
// No retained references to a live Game. Never give a policy the source Game.
struct Position : Observation {
    map::Phase phase;
    int target, round_number, first, next_id;
    std::array<int, 2> scores, water, arm, sh;
    std::array<std::string, 3> fields;
    std::array<int, 3> vp;
    std::array<bool, 3> reservoir, spigot;
    std::vector<map::Unit> units, recover;
    std::vector<Sighting> own_sightings;
    Names support, gear, discard, own_seen_gear;
    Orders orders, own_unrevealed;
    map::Order order;
    int pack_from, pack_to, produce_moves, workshop_buys;
    int draws, unit_buys, market_buys, fence_count;
    bool fallback, workshop;
    int deployment = -1;
    std::vector<int> deployment_options;
    Names pending_offers;
    std::string offer_source;
    int at = -1, attacker = -1;
    std::array<std::vector<int>, 2> army_ids;
};

inline Position observe(const map::Game& g, int me) {
    if (me != 0 && me != 1) throw std::invalid_argument("viewer");
    if (g.phase == map::Battle || g.winner >= 0) throw std::invalid_argument("no pending decision");
    int other = 1-me;
    Position p{};
    p.viewer = me; p.active = g.active; p.score = g.phase == map::Score;
    p.phase = g.phase; p.target = g.target; p.round_number = g.round_number;
    p.first = g.first; p.next_id = g.next_id;
    p.scores = g.scores; p.water = g.water; p.arm = g.arm; p.sh = g.sh;
    p.fields = g.field_names; p.vp = g.vp;
    p.reservoir = g.reservoir; p.spigot = g.spigot; p.river = g.river;
    p.order = g.order; p.pack_from = g.pack_from; p.pack_to = g.pack_to;
    p.produce_moves = g.produce_moves; p.workshop_buys = g.workshop_buys;
    p.draws = g.draws; p.unit_buys = g.unit_buys; p.market_buys = g.market_buys;
    p.fallback = g.fallback; p.workshop = g.workshop; p.fence_count = g.fence_count;
    p.draft = g.draft;
    if (g.row_size < 0 || g.row_size > 4 || g.row_size > int(g.market.size()))
        throw std::invalid_argument("market row");
    p.row.assign(g.market.begin(), g.market.begin() + g.row_size);
    for (int i : {0,1,2}) p.deck_sizes[i] = int(g.unit_decks[i].size());
    if (me == g.active) {
        p.hand = g.hand; p.fence_offers = g.fence_offers; p.pending_offers = g.pending_offers;
        p.offer_source = g.offer_source; p.deployment = g.deployment;
        p.deployment_options = g.deployment_options;
    }
    p.orders = g.orders[me]; p.own_unrevealed = g.unrevealed_orders[me];
    p.unrevealed = g.unrevealed_orders[other];
    for (int i : {0,1,2,3,4}) for (const auto& token : g.stacks[i])
        p.stacks[i].push_back(token.seat == me ? token.action : -1);
    p.units = g.units[me]; p.recover = g.recover[me];
    p.support = g.support[me]; p.gear = g.gear[me]; p.discard = g.discard[me];
    p.own_seen_gear = g.seen_gear[me]; p.own_sightings = g.sightings[me];
    auto append = [&](const Names& names){ p.owned.insert(p.owned.end(), names.begin(), names.end()); };
    append(p.support); append(p.gear); append(p.discard);
    for (auto zone : {&p.units, &p.recover}) for (const auto& u : *zone) {
        p.owned.push_back(u.name);
        append(u.gear);
    }
    p.rival_support = g.support[other]; p.seen_gear = g.seen_gear[other];
    p.rival_gear_count = int(g.gear[other].size());
    p.sightings = g.sightings[other];
    for (int z : {0,1}) for (const auto& u : z ? g.recover[other] : g.units[other])
        p.backs[z].push_back({u.id, u.at, u.name == "Drifter"});
    if (g.phase == map::Formation) {
        p.at = g.battle.at; p.attacker = g.battle.attacker;
        for (int seat : {0,1}) for (const auto& u : g.battle.armies[seat])
            if (u.id >= 0) p.army_ids[seat].push_back(u.id);
    }
    return p;
}

inline map::Game materialize(const Position& p, Sample s) {
    const int me = p.viewer, other = 1-me;
    map::Game g{};
    g.active = s.active; g.rng_state = s.rng_state;
    g.phase = p.phase; g.target = p.target; g.round_number = p.round_number;
    g.first = p.first; g.next_id = p.next_id;
    g.scores = p.scores; g.water = p.water; g.arm = p.arm; g.sh = p.sh;
    g.field_names = p.fields; g.vp = p.vp;
    g.reservoir = p.reservoir; g.spigot = p.spigot; g.river = p.river;
    g.order = p.order; g.pack_from = p.pack_from; g.pack_to = p.pack_to;
    g.produce_moves = p.produce_moves; g.workshop_buys = p.workshop_buys;
    g.draws = p.draws; g.unit_buys = p.unit_buys; g.market_buys = p.market_buys;
    g.fallback = p.fallback; g.workshop = p.workshop; g.fence_count = p.fence_count;
    g.draft = p.draft;
    g.row_size = int(p.row.size()); g.market = std::move(s.stock);
    g.market.insert(g.market.begin(), p.row.begin(), p.row.end());
    g.unit_decks = std::move(s.decks);
    g.hand = p.hand; g.fence_offers = p.fence_offers; g.pending_offers = p.pending_offers;
    g.offer_source = p.offer_source; g.deployment = p.deployment;
    g.deployment_options = p.deployment_options;
    g.orders[me] = p.orders; g.orders[other] = s.remaining;
    g.unrevealed_orders[me] = p.own_unrevealed; g.unrevealed_orders[other] = p.unrevealed;
    for (int i : {0,1,2,3,4}) for (std::size_t n = 0; n < p.stacks[i].size(); ++n)
        g.stacks[i].push_back({p.stacks[i][n] == -1 ? other : me, s.actions[i][n], i});
    g.units[me] = p.units; g.recover[me] = p.recover;
    g.support[me] = p.support; g.gear[me] = p.gear; g.discard[me] = p.discard;
    g.sightings[me] = p.own_sightings; g.seen_gear[me] = p.own_seen_gear;
    g.support[other] = p.rival_support; g.seen_gear[other] = p.seen_gear;
    g.gear[other] = std::move(s.gear); g.discard[other] = std::move(s.discard);
    g.sightings[other] = p.sightings;
    for (int z : {0,1}) for (std::size_t n = 0; n < p.backs[z].size(); ++n) {
        const auto& back = p.backs[z][n];
        auto& face = s.faces[z][n];
        (z ? g.recover[other] : g.units[other]).push_back(
            {back.id, back.at, std::move(face.name), std::move(face.items), s.observed_faces[z][n]});
    }
    if (p.phase == map::Formation) {
        g.battle.at = p.at; g.battle.attacker = p.attacker;
        for (int seat : {0,1}) for (int id : p.army_ids[seat])
            for (const auto& u : g.units[seat]) if (u.id == id) g.battle.armies[seat].push_back(u);
        g.battle.attack_size = int(g.battle.armies.at(p.attacker).size());
        g.prepare_armies();
    }
    return g;
}

inline map::Game sample_game(const Position& p, std::uint64_t seed) {
    return materialize(p, sample(p, seed));
}

// Build an AI root without drawing a world or retaining the source Game.
// Hidden deck and gear slots are empty strings. A non-token back has no
// title. The existing searches draw their own worlds from this projection.
inline map::Game decision_view(const Position& p) {
    Sample masked{};
    masked.active = p.active;
    masked.actions = p.stacks;
    masked.gear.resize(p.rival_gear_count);
    for (int i : {0,1,2}) masked.decks[i].resize(p.deck_sizes[i]);
    for (int z : {0,1}) {
        masked.observed_faces[z].resize(p.backs[z].size());
        for (const auto& back : p.backs[z])
            masked.faces[z].push_back({back.drifter ? "Drifter" : "", {}});
    }
    return materialize(p, std::move(masked));
}
}
