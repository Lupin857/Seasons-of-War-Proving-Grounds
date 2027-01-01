#pragma once
#include "game.hpp"

namespace oasis::map {

// These records describe public faces among indistinguishable card backs.
// Slot identities are deliberately absent. Match only the original route,
// not other piles brought in by a prior merge.
inline Sighting Game::merge_sightings(int seat, const std::vector<int>& places, bool token) {
    Sighting bag{places, {}, token};
    auto& groups = sightings[seat];
    for (int i = int(groups.size()) - 1; i >= 0; --i) {
        const auto& old = groups[i];
        if (old.token != token || std::none_of(old.places.begin(), old.places.end(),
            [&](int at) { return contains_int(places, at); })) continue;
        for (int place : old.places) add_place(bag.places, place);
        bag.faces.insert(bag.faces.end(), old.faces.begin(), old.faces.end());
        groups.erase(groups.begin() + i);
    }
    return bag;
}

inline void Game::retain(int seat, Sighting bag) {
    if (bag.faces.empty()) return;
    auto empty = [&](int at) {
        if (at == -1) return bag.token || recover[seat].empty();
        return std::none_of(units[seat].begin(), units[seat].end(), [&](const Unit& u) {
            return u.at == at && (u.name == "Drifter") == bag.token;
        });
    };
    auto& places = bag.places;
    places.erase(std::remove_if(places.begin(), places.end(), empty), places.end());
    if (!places.empty()) sightings[seat].push_back(std::move(bag));
}

inline void Game::remember_move(int seat, const std::vector<int>& places, bool token) {
    if (!sightings[seat].empty()) retain(seat, merge_sightings(seat, places, token));
}

inline void Game::forget(int seat, const std::vector<int>& places, bool token) {
    if (!sightings[seat].empty()) merge_sightings(seat, places, token);
}

inline void Game::reveal_tokens(int seat, const std::vector<int>& origins,
                                const std::vector<Unit>& survivors) {
    if (!origins.empty()) forget(seat, origins, true);
    for (const auto& u : survivors) {
        if (u.gear.empty()) continue;
        auto group = merge_sightings(seat, {u.at}, true);
        group.faces.push_back({"Drifter", u.gear});
        retain(seat, std::move(group));
    }
}

inline void Game::reveal_faces(int seat, const std::vector<int>& origins,
                               const std::vector<Unit>& army) {
    auto past = merge_sightings(seat, origins, false);
    std::vector<Sighting> arrivals;
    for (const auto& u : army) {
        if (u.id < 0 || u.name == "Drifter") continue;
        auto prior = std::find_if(past.faces.begin(), past.faces.end(),
                                  [&](const Face& f) { return f.name == u.name; });
        if (prior != past.faces.end()) past.faces.erase(prior);
        const bool down = std::any_of(recover[seat].begin(), recover[seat].end(),
                                      [&](const Unit& r) { return r.id == u.id; });
        int place = down ? -1 : u.at;
        auto target = std::find_if(arrivals.begin(), arrivals.end(),
                                   [&](const Sighting& s) { return s.places.front() == place; });
        if (target == arrivals.end()) arrivals.push_back({{place}, {{u.name, u.gear}}, false});
        else target->faces.push_back({u.name, u.gear});
    }
    retain(seat, std::move(past));
    for (const auto& incoming : arrivals) {
        auto group = merge_sightings(seat, incoming.places, false);
        group.faces.insert(group.faces.end(), incoming.faces.begin(), incoming.faces.end());
        retain(seat, std::move(group));
    }
}

} // namespace oasis::map
