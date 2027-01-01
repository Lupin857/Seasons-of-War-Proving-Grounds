#pragma once
#include "../map/supply.hpp"
#include "../map/order.hpp"
#include "../map/sightings.hpp"
#include <array>

namespace oasis::ai {
using Names = std::vector<std::string>;
using Orders = std::array<int, 3>; // Shop, Mobilize, Produce
using Stacks = std::array<std::vector<int>, 5>;
struct Back { int id, at; bool drifter; };
using map::Face;
using map::Sighting;

// Only information needed for hidden allocations. No game, deck references,
// private rival orders, actual faces on backs, or match RNG.
struct Observation {
    int viewer = 0, active = 0;
    bool score = false;
    std::array<bool, 3> river{};
    std::array<int, 3> deck_sizes{};
    Names row, draft, hand, fence_offers, owned, rival_support, seen_gear;
    int rival_gear_count = 0;
    Orders unrevealed{};
    std::array<std::vector<Back>, 2> backs; // field/base, recovery
    std::vector<Sighting> sightings;
    Stacks stacks; // viewer action, or -1 for a rival token
};

// Patch on a viewer-visible position. Faces use the same zone and index as
// Observation::backs. Use the original backs for IDs and locations.
struct Sample {
    int active;
    std::uint64_t rng_state;
    std::array<Names, 3> decks;
    Names stock, gear, discard;
    Orders remaining;
    std::array<std::vector<Face>, 2> faces;
    std::array<std::vector<bool>, 2> observed_faces;
    Stacks actions;
};

template<class T> T take_random(std::vector<T>& values, Pcg& rng) {
    auto it = values.begin() + rng.index(int(values.size()));
    auto value = std::move(*it);
    values.erase(it);
    return value;
}

// battle_memory.gd assigns within each bag without using IDs as evidence.
inline std::map<int, Face> deal(const Observation& o, Pcg& rng) {
    std::map<int, Face> assigned;
    for (const auto& group : o.sightings) {
        std::vector<int> slots;
        for (int zone : {0,1}) for (const auto& back : o.backs[zone]) {
            int place = zone == 1 ? -1 : back.at;
            if (group.token == back.drifter &&
                std::find(group.places.begin(), group.places.end(), place) != group.places.end())
                slots.push_back(back.id);
        }
        if (slots.size() < group.faces.size()) continue;
        for (const auto& face : group.faces) assigned[take_random(slots, rng)] = face;
    }
    return assigned;
}

inline Sample sample(const Observation& o, std::uint64_t seed) {
    if (!seed || (o.viewer != 0 && o.viewer != 1))
        throw std::invalid_argument("expected fixed seed and viewer");
    if (o.active != o.viewer && (!o.hand.empty() || !o.fence_offers.empty()))
        throw std::invalid_argument("nonviewer offers");
    Pcg rng(seed);
    Sample s{};
    s.active = o.score ? o.viewer : o.active;
    const auto observed = deal(o, rng);
    std::map<std::string, int> known;
    auto count = [&](const Names& names) { for (auto& name : names) ++known[name]; };
    count(o.row); count(o.draft); count(o.hand); count(o.fence_offers);
    count(o.owned); count(o.rival_support); count(o.seen_gear);
    for (const auto& entry : observed) {
        ++known[entry.second.name];
        count(entry.second.items);
    }
    // Reduce counts before shuffling. Market.setup deals a temporary row,
    // which ai_world.gd subsequently returns to the bottom of the stock.
    map::shuffle_supply(s.decks, s.stock, known, rng);
    std::rotate(s.stock.begin(), s.stock.begin() + std::min<int>(4, int(s.stock.size())), s.stock.end());
    s.gear = o.seen_gear;
    while (int(s.gear.size()) < o.rival_gear_count) {
        auto it = std::find_if(s.stock.begin(), s.stock.end(),
            [](const auto& name) { return map::cards.at(name).kind == "gear"; });
        if (it == s.stock.end()) break;
        s.gear.push_back(*it);
        s.stock.erase(it);
    }
    // Unassigned missing copies remain discarded and cannot return to a deck.
    for (int tier : {0,1,2}) {
        if (o.deck_sizes[tier] < 0) throw std::invalid_argument("deck size");
        auto& deck = s.decks[tier];
        int missing = std::max(0, int(deck.size()) - o.deck_sizes[tier]);
        s.discard.insert(s.discard.end(), deck.begin(), deck.begin() + missing);
        deck.erase(deck.begin(), deck.begin() + missing);
    }
    for (int zone : {0,1}) for (const auto& back : o.backs[zone]) {
        auto found = observed.find(back.id);
        s.observed_faces[zone].push_back(found != observed.end());
        if (found != observed.end()) s.faces[zone].push_back(found->second);
        else if (!back.drifter && !s.discard.empty())
            s.faces[zone].push_back({take_random(s.discard, rng), {}});
        else s.faces[zone].push_back({"Drifter", {}});
    }

    const int rival_base = 4 - o.viewer;
    std::vector<int> sites{rival_base};
    for (bool restricted : {true,false}) for (int i : {0,1,2})
        if (o.river[i] == restricted) sites.push_back(i);
    sites.push_back(3 + o.viewer);
    s.remaining = o.unrevealed;
    s.actions = o.stacks;
    for (int site : sites) for (auto& action : s.actions[site]) {
        if (action != -1) continue;
        std::vector<int> options;
        for (int a : {map::Shop, map::Mobilize, map::Produce})
            if (s.remaining[a] > 0 && map::legal_order(1-o.viewer, a, site, o.river)) options.push_back(a);
        action = options[rng.index(int(options.size()))];
        --s.remaining[action];
    }
    s.rng_state = rng.state;
    return s;
}
}
