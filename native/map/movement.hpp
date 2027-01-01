#pragma once
#include "game.hpp"

namespace oasis::map {

inline int Game::strength(const Unit& u) const {
    int total = cards.at(u.name).power;
    for (const auto& item : u.gear) total += cards.at(item).power;
    return total;
}

inline std::vector<Unit> Game::strongest(std::vector<Unit> pool, int limit) const {
    // Preserve roster order for ties in these short armies.
    std::stable_sort(pool.begin(), pool.end(),
                     [&](const Unit& a, const Unit& b) { return strength(a) > strength(b); });
    if (int(pool.size()) > limit) pool.resize(std::max(0, limit));
    return pool;
}

inline std::vector<Unit> Game::origins(int seat, int destination) const {
    std::vector<Unit> available;
    if (seat < 0 || seat > 1 || destination < 0 || destination > 4) return available;
    for (const auto& u : units[seat]) {
        if (order.pack_origin >= 0 ? u.at == order.pack_origin :
            destination < 3 && adjacent(u.at, destination))
            available.push_back(u);
    }
    return available;
}

inline void Game::remove_unit(int seat, int id, Removal reason) {
    for (auto* roster : {&units[seat], &recover[seat]}) {
        auto old = std::find_if(roster->begin(), roster->end(),
                                [&](const Unit& u) { return u.id == id; });
        if (old == roster->end()) continue;
        auto u = std::move(*old);
        roster->erase(old);
        if (reason == Removal::Sale || reason == Removal::Discard || u.name == "Drifter") {
            if (reason != Removal::Sale && u.name != "Drifter") discard[seat].push_back(u.name);
            gear[seat].insert(gear[seat].end(), u.gear.begin(), u.gear.end());
        } else if (reason == Removal::Battle &&
                   std::find(support[seat].begin(), support[seat].end(), "Infirmary Tent") != support[seat].end() &&
                   std::count_if(units[seat].begin(), units[seat].end(),
                                 [&](const Unit& other) { return other.at == 3 + seat; }) < 5) {
            u.at = 3 + seat;
            units[seat].push_back(std::move(u));
        } else recover[seat].push_back(std::move(u));
        return;
    }
}

inline bool valid_keep(const std::vector<Unit>& candidates, const std::vector<int>& keep) {
    return keep.size() == 5 && std::count_if(candidates.begin(), candidates.end(),
        [&](const Unit& u) { return contains_int(keep, u.id); }) == 5;
}

// The staging preview and the actual move must filter the same IDs, in
// roster order, including Pack restrictions and duplicate rejection.
inline std::vector<Unit> Game::staged_army(int seat, int destination, const std::vector<int>& ids) const {
    if (phase != Move || seat != active || destination != order.at || ids.empty() ||
        ids.size() > std::size_t(order.pack_limit)) return {};
    auto army = origins(seat,destination);
    army.erase(std::remove_if(army.begin(),army.end(),
                              [&](const Unit& u) { return !contains_int(ids,u.id); }),army.end());
    if (army.size() != ids.size()) return {};
    return army;
}

inline bool Game::can_stage_move(int seat, int destination, const std::vector<int>& ids) const {
    return !staged_army(seat,destination,ids).empty();
}

inline bool Game::move(const std::vector<int>& ids, const std::vector<int>& keep, std::string* note) {
    auto army = staged_army(active,order.at,ids);
    if (army.empty()) return false;
    std::vector<Unit> combined;
    for (const auto& u : units[active])
        if (u.at == order.at) combined.push_back(u);
    if (control(order.at) == 1 - active) {
        battle = {};
        battle.at = order.at;
        battle.attacker = active;
        battle.attack_size = int(army.size());
        battle.armies[active] = std::move(army);
        for (const auto& u : units[1 - active])
            if (u.at == order.at) battle.armies[1 - active].push_back(u);
        prepare_armies();
        phase = Formation;
        return true;
    }
    combined.insert(combined.end(), army.begin(), army.end());
    std::vector<int> visible, tokens;
    if (!sightings[active].empty()) {
        for (const auto& u : army) add_place(u.name == "Drifter" ? tokens : visible, u.at);
        if (!visible.empty()) visible.push_back(order.at);
        if (!tokens.empty()) tokens.push_back(order.at);
    }
    if (combined.size() > 5) {
        if (!valid_keep(combined, keep)) return false;
        for (const auto& u : combined) {
            if (contains_int(keep, u.id)) continue;
            if (u.name == "Drifter") forget(active, {u.at}, true);
            else {
                add_place(visible, -1);
                add_place(visible, order.at);
            }
            remove_unit(active, u.id, Removal::Overflow);
        }
    }
    for (auto& u : units[active])
        if (contains_int(ids, u.id)) u.at = order.at;
    if (!visible.empty()) remember_move(active, visible);
    if (!tokens.empty()) remember_move(active, tokens, true);
    if (note) {
        const auto& name = order.at < 3 ? field_names[order.at] : order.at == 3 ? "Your base" : "Rival base";
        *note = std::string(seat_label(active)) + " moved to " + name + ".";
    }
    complete();
    return true;
}

inline std::vector<Unit> Game::recovering(int seat) const {
    std::vector<Unit> home;
    for (const auto& u : units[seat])
        if (u.at == 3 + seat) home.push_back(u);
    home.insert(home.end(), recover[seat].begin(), recover[seat].end());
    return home;
}

inline bool Game::next_round(int chooser, int starter, const std::vector<int>& keep) {
    if (phase != Score || winner >= 0 || chooser != first_chooser()) return false;
    if (chooser == -1) {
        if (starter != -1) return false;
        starter = automatic_starter();
    } else if (starter != 0 && starter != 1) return false;
    for (int seat = 0; seat < 2; ++seat) {
        const bool moved = !recover[seat].empty();
        auto candidates = recovering(seat);
        if (!moved && candidates.size() <= 5) continue;
        std::vector<int> choices;
        if (candidates.size() > 5) {
            if (seat == 0) {
                if (!valid_keep(candidates, keep)) return false;
                choices = keep;
            } else {
                for (const auto& u : strongest(candidates)) choices.push_back(u.id);
            }
        }
        bool discarded = false;
        for (const auto& u : candidates) {
            if (!choices.empty() && !contains_int(choices, u.id)) {
                if (u.name == "Drifter") forget(seat, {3 + seat}, true);
                else discarded = true;
                remove_unit(seat, u.id, Removal::Discard);
            }
        }
        for (auto& u : recover[seat]) {
            u.at = 3 + seat;
            units[seat].push_back(std::move(u));
        }
        recover[seat].clear();
        if (discarded) forget(seat, {-1, 3 + seat});
        else if (moved) remember_move(seat, {-1, 3 + seat});
    }
    first = starter;
    begin_round();
    return true;
}

} // namespace oasis::map
