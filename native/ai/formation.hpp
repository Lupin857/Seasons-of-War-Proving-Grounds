#pragma once
#include "../map/game.hpp"

namespace oasis::ai {

// Read the chosen seat's own inventory and committed units only. Opposing
// replies must be constructed in the sampled position.
namespace formation_detail {
using Line = std::vector<combat::Entry>;

inline bool eligible(const combat::Entry& entry) {
    return std::find(entry.gear.begin(), entry.gear.end(), "Zweihander") == entry.gear.end();
}

inline combat::Gear pool(const map::Game& g, int seat) {
    auto items = g.gear[seat];
    for (const auto& u : g.battle.armies[seat])
        items.insert(items.end(), u.gear.begin(), u.gear.end());
    return items;
}

inline Line allocate(const Line& order, const combat::Gear& items, int start,
                     int arm, int sh, bool split) {
    Line line;
    line.reserve(order.size());
    for (const auto& u : order) line.push_back({u.map_id, u.name, 0, 0, {}});
    std::vector<int> hosts;
    std::size_t slot = 0;
    for (int i = 0; i < int(line.size()); ++i) {
        const int index = (start + i) % int(line.size());
        auto& u = line[index];
        while (slot < items.size() && u.gear.size() < map::gear_capacity(u.name))
            u.gear.push_back(items[slot++]);
        if (eligible(u)) hosts.push_back(index);
    }
    if (hosts.empty()) return line;
    if (split) {
        for (int i = 0; i < arm; ++i) ++line[hosts[i % hosts.size()]].arm;
        for (int i = 0; i < sh; ++i) ++line[hosts[(i + 1) % hosts.size()]].sh;
    } else {
        line[hosts.front()].arm = arm;
        line[hosts.front()].sh = sh;
    }
    return line;
}

inline void add(std::vector<Line>& options, Line line) {
    auto same = [](const combat::Entry& a, const combat::Entry& b) {
        return a.map_id == b.map_id && a.arm == b.arm && a.sh == b.sh &&
               a.name == b.name && a.gear == b.gear;
    };
    for (const auto& other : options)
        if (std::equal(other.begin(), other.end(), line.begin(), line.end(), same)) return;
    options.push_back(std::move(line));
}
} // namespace formation_detail

inline std::vector<combat::Entry> formation(const map::Game& g, int seat) {
    const auto bonus = g.battle_bonuses(seat);
    const auto& spare = g.gear.at(seat);
    std::size_t slot = 0;
    bool assigned = false;
    std::vector<combat::Entry> line;
    for (const auto& u : g.strongest(g.battle.armies[seat])) {
        combat::Entry entry{u.id, u.name, 0, 0, u.gear};
        while (slot < spare.size() && entry.gear.size() < map::gear_capacity(u.name))
            entry.gear.push_back(spare[slot++]);
        if (!assigned && formation_detail::eligible(entry)) {
            entry.arm = g.arm[seat] + bonus.arm;
            entry.sh = g.sh[seat] + bonus.sh;
            assigned = true;
        }
        line.push_back(std::move(entry));
    }
    return line;
}

// Call the policy stream only when the spare inventory competes for slots.
// Pick zero preserves the current lineup, including its attached equipment.
template<class RolloutIndex>
inline std::vector<combat::Entry> projected_formation(const map::Game& g, int seat,
        const std::vector<combat::Entry>& base, RolloutIndex&& rollout_index) {
    if (g.gear.at(seat).empty() || base.empty()) return base;
    std::size_t slots = 0;
    for (const auto& u : g.battle.armies[seat]) slots += map::gear_capacity(u.name);
    auto items = formation_detail::pool(g, seat);
    if (items.size() <= slots) return base;
    const int pick = rollout_index(seat, int(items.size()) + 1);
    if (pick <= 0) return base;
    if (pick > int(items.size())) throw std::out_of_range("formation gear rotation");
    std::rotate(items.begin(), items.begin() + (pick - 1), items.end());
    const auto bonus = g.battle_bonuses(seat);
    return formation_detail::allocate(base, items, 0, g.arm[seat] + bonus.arm,
                                      g.sh[seat] + bonus.sh, false);
}

inline std::vector<std::vector<combat::Entry>> formations(const map::Game& g, int seat) {
    using formation_detail::add;
    using formation_detail::allocate;
    auto base = formation(g, seat);
    std::vector<std::vector<combat::Entry>> options;
    add(options, base);
    for (std::size_t i = 0; i < base.size(); ++i) {
        for (std::size_t j = i + 1; j < base.size(); ++j) {
            auto order = base;
            std::swap(order[i], order[j]);
            add(options, std::move(order));
        }
    }
    auto reverse = base;
    std::reverse(reverse.begin(), reverse.end());
    add(options, reverse);
    const auto bonus = g.battle_bonuses(seat);
    const int arm = g.arm[seat] + bonus.arm, sh = g.sh[seat] + bonus.sh;
    const auto items = formation_detail::pool(g, seat);
    if (items.empty() && arm == 0 && sh == 0) return options;

    add(options, allocate(base, {}, 0, bonus.arm, bonus.sh, false));
    add(options, allocate(base, items, 0, bonus.arm, bonus.sh, false));
    add(options, allocate(base, {}, 0, arm, sh, false));
    for (int i = 0; i < int(base.size()); ++i) {
        add(options, allocate(base, items, i, arm, sh, false));
        add(options, allocate(base, items, i, arm, sh, true));
        add(options, allocate(reverse, items, i, arm, sh, false));
    }
    for (std::size_t i = 1; i < items.size(); ++i) {
        if (std::find(items.begin(), items.begin() + i, items[i]) != items.begin() + i) continue;
        auto rotated = items;
        std::rotate(rotated.begin(), rotated.begin() + i, rotated.end());
        add(options, allocate(base, rotated, 0, arm, sh, false));
    }
    return options;
}

} // namespace oasis::ai
