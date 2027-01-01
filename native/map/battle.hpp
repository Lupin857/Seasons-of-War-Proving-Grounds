#pragma once
#include "game.hpp"

namespace oasis::map {

inline void Game::prepare_armies() {
    for (int seat = 0; seat < 2; ++seat) {
        auto& army = battle.armies[seat];
        auto& bonus = battle.bonuses[seat];
        bonus = {};
        for (const auto& u : army)
            if (u.name == "Drill Instructor") ++bonus.arm;
        for (const auto& name : support[seat]) {
            for (const auto& ability : cards.at(name).abilities) {
                if (ability.trigger != "BEFORE_BATTLE") continue;
                for (const auto& effect : ability.effects) {
                    if (effect.type == "GAIN_MIGHT") bonus.arm += effect.amount;
                    else if (effect.type == "GAIN_SHIELD") bonus.sh += effect.amount;
                    else if (effect.type == "SUMMON_DRIFTER" && army.size() < 5)
                        army.push_back({-1 - int(army.size()), battle.at, "Drifter"});
                }
            }
        }
    }
}

inline Bonus Game::battle_bonuses(int seat) const {
    if (battle.at < 0 || seat < 0 || seat > 1) return {};
    auto bonus = battle.bonuses[seat];
    const auto& field = field_names[battle.at];
    if (field == "The Ribs" && seat == battle.attacker && battle.attack_size <= 2)
        bonus.arm += 2;
    if (field == "The Yard") ++bonus.arm;
    if (field == "The Great Crossing" && seat != battle.attacker) ++bonus.sh;
    return bonus;
}

inline bool Game::formation_cost(int seat, const std::vector<combat::Entry>& line,
                                 combat::Gear& pool, int& might, int& shields,
                                 std::array<bool,2>* spare_tokens) const {
    const auto& army = battle.armies[seat];
    if (line.size() != army.size()) return false;
    for (const auto& u : army) pool.insert(pool.end(), u.gear.begin(), u.gear.end());
    auto bonus = battle_bonuses(seat);
    std::int64_t spend_arm = 0, spend_sh = 0;
    std::vector<int> assigned;
    for (const auto& entry : line) {
        auto original = std::find_if(army.begin(), army.end(),
                                     [&](const Unit& u) { return u.id == entry.map_id; });
        if (original == army.end() || entry.name != original->name ||
            contains_int(assigned, entry.map_id) || entry.arm < 0 || entry.sh < 0 ||
            entry.gear.size() > gear_capacity(entry.name)) return false;
        assigned.push_back(entry.map_id);
        for (const auto& item : entry.gear) {
            if (item == "Zweihander" && (entry.arm || entry.sh)) return false;
            auto found = std::find(pool.begin(), pool.end(), item);
            if (found == pool.end()) return false;
            pool.erase(found);
        }
        spend_arm += entry.arm;
        spend_sh += entry.sh;
    }
    spend_arm -= bonus.arm;
    spend_sh -= bonus.sh;
    if (spend_arm > arm[seat] || spend_sh > sh[seat]) return false;
    // Unused field bonuses count on the bench but never enter the bank.
    if (spare_tokens) *spare_tokens = {spend_arm < arm[seat], spend_sh < sh[seat]};
    if (spend_arm > 0) might -= int(spend_arm);
    if (spend_sh > 0) shields -= int(spend_sh);
    return true;
}

inline bool Game::can_form(int seat, const std::vector<combat::Entry>& line) const {
    if (phase != Formation || seat < 0 || seat > 1) return false;
    auto pool = gear[seat];
    int might = arm[seat], shields = sh[seat];
    return formation_cost(seat, line, pool, might, shields);
}

// Local player only. Source and target index the current draft, so temporary
// Drifters with negative map IDs remain distinct from the bench (-1).
inline EditReason Game::edit_formation(std::vector<combat::Entry>& line, int source, int target,
                                       int item) const {
    using R = EditReason;
    if (phase != Formation || source == target || source < -1 || target < -1 ||
        source >= int(line.size()) || target >= int(line.size()) ||
        item < -2 || item >= int(card_order.size())) return R::Invalid;
    auto pool = gear[0];
    auto might = arm[0], shields = sh[0];
    std::array<bool,2> spare{};
    if (!formation_cost(0,line,pool,might,shields,&spare)) return R::Invalid;

    auto draft = line;
    auto* from = source < 0 ? nullptr : &draft[source];
    auto* to = target < 0 ? nullptr : &draft[target];
    if (item < 0) {
        const auto token = item == -1 ? &combat::Entry::arm : &combat::Entry::sh;
        if (from ? from->*token <= 0 : !spare[-item-1]) return R::Unavailable;
        if (to && std::find(to->gear.begin(),to->gear.end(),"Zweihander") != to->gear.end())
            return R::TokenOnBlade;
        if (from) --(from->*token);
        if (to) ++(to->*token);
    } else {
        const auto& title = card_order[item];
        if (cards.at(title).kind != "gear") return R::Invalid;
        auto& inventory = from ? from->gear : pool;
        auto it = std::find(inventory.begin(),inventory.end(),title);
        if (it == inventory.end()) return R::Unavailable;
        const bool full = to && to->gear.size() == gear_capacity(to->name);
        if (full && !from) return R::Full;
        if (to && title == "Zweihander" && (to->arm || to->sh)) return R::BladeOnTokens;
        if (full) {
            if (to->gear.front() == "Zweihander" && (from->arm || from->sh)) return R::BladeOnTokens;
            std::swap(*it,to->gear.front());
        } else {
            if (from) inventory.erase(it);
            if (to) to->gear.push_back(title);
        }
    }
    if (!can_form(0,draft)) return R::Invalid;
    line = std::move(draft);
    return R::Ok;
}

// Validate both private loadouts against the pre-battle inventory before
// spending tokens or revealing equipment.
inline bool Game::enter_battle(const combat::Input& input, combat::Playback* frames) {
    if (phase != Formation) return false;
    auto pools = gear;
    auto might = arm, shields = sh;
    for (int seat = 0; seat < 2; ++seat) {
        if (!formation_cost(seat, input.formations[seat], pools[seat], might[seat], shields[seat]))
            return false;
    }
    result = frames ? combat::resolve(input,*frames) : combat::resolve(input);
    gear = std::move(pools);
    arm = might;
    sh = shields;
    for (int seat = 0; seat < 2; ++seat) {
        auto& known = seen_gear[seat];
        for (const auto& entry : input.formations[seat]) {
            for (auto* roster : {&battle.armies[seat], &units[seat]}) {
                for (auto& u : *roster) {
                    if (u.id != entry.map_id) continue;
                    u.gear = entry.gear;
                    u.extra_gear_present = true;
                }
            }
            for (const auto& item : entry.gear) {
                auto seen = std::find(known.begin(), known.end(), item);
                if (seen != known.end()) known.erase(seen);
            }
        }
        result.water[seat] += result.losses[seat] *
            int(std::count(support[seat].begin(), support[seat].end(), "Altar of Sublimation"));
    }
    phase = Battle;
    return true;
}

inline bool Game::finish_battle() {
    if (phase != Battle) return false;
    for (int seat = 0; seat < 2; ++seat) {
        const auto& survivors = result.map_survivors[seat];
        auto& roster = units[seat];
        auto& army = battle.armies[seat];
        std::vector<int> origins, token_origins;
        std::vector<Unit> tokens;
        water[seat] += result.water[seat];
        for (auto& u : army) {
            auto lost = result.discarded.find(u.id);
            if (lost != result.discarded.end())
                discard[seat].insert(discard[seat].end(), lost->second.begin(), lost->second.end());
            if (u.id < 0) continue;
            add_place(u.name == "Drifter" ? token_origins : origins, u.at);
            auto live = std::find_if(roster.begin(), roster.end(),
                                     [&](const Unit& other) { return other.id == u.id; });
            if (live == roster.end()) throw std::logic_error("Missing battle unit");
            auto survivor = std::find_if(survivors.begin(), survivors.end(),
                                         [&](const combat::Survivor& s) { return s.map_id == u.id; });
            if (survivor == survivors.end()) {
                auto loot = result.defeated_gear.find(u.id);
                if (loot != result.defeated_gear.end()) u.gear = loot->second;
                live->gear = u.gear;
                remove_unit(seat, u.id, Removal::Battle);
                // Infirmary survivors move directly home. The face record
                // uses their final location just like the live roster.
                for (const auto& other : roster)
                    if (other.id == u.id) u.at = other.at;
            } else {
                u.gear = survivor->gear;
                if (seat == battle.attacker && result.winner == seat) u.at = battle.at;
                *live = u;
                if (u.name == "Drifter") tokens.push_back(u);
            }
        }
        if (!origins.empty()) reveal_faces(seat, origins, army);
        for (const auto& s : survivors) {
            if (s.map_id >= 0 || result.winner != seat) continue;
            if (std::count_if(roster.begin(), roster.end(),
                              [&](const Unit& u) { return u.at == battle.at; }) < 5) {
                roster.push_back({++next_id, battle.at, "Drifter", s.gear, true});
                tokens.push_back(roster.back());
            } else gear[seat].insert(gear[seat].end(), s.gear.begin(), s.gear.end());
        }
        reveal_tokens(seat, token_origins, tokens);
    }
    battle = {};
    result = {};
    complete();
    return true;
}

} // namespace oasis::map
