#pragma once
#include "../map/game.hpp"
#include <cmath>

namespace oasis::ai {
struct March {
    std::vector<int> ids, keep;
};

// Mirror ai_marches.gd. Keep order deterministic: the search consumes menu
// offsets and the rollout policy samples groups in first-occurrence order.
inline std::vector<March> marches(const map::Game& g) {
    constexpr int cap = 5, max_groups = 40, extra_keeps = 16;
    using Ids = std::vector<int>;
    const auto pool = g.origins(g.active, g.order.at);
    const int count = int(pool.size());
    const auto ranked = g.strongest(pool, count);
    const int limit = std::min(g.order.pack_limit, count);
    Ids ids;
    std::vector<Ids> groups;
    auto add = [&](Ids group) {
        if (group.empty() || groups.size() >= max_groups) return;
        std::sort(group.begin(), group.end());
        if (std::find(groups.begin(), groups.end(), group) == groups.end())
            groups.push_back(std::move(group));
    };
    for (const auto& unit : ranked) {
        ids.push_back(unit.id);
        add({unit.id});
    }
    if (count <= cap) {
        for (int mask = 1; mask < (1 << count); ++mask) {
            Ids group;
            for (int i = 0; i < count; ++i) if (mask & (1 << i)) group.push_back(ids[i]);
            if (int(group.size()) <= limit) add(std::move(group));
        }
    } else {
        Ids reserve;
        std::array<int, 5> left{};
        for (const auto& unit : ranked) ++left.at(unit.at);
        for (const auto& unit : ranked) {
            if (unit.at < 3 && left[unit.at] == 1) continue;
            --left[unit.at];
            reserve.push_back(unit.id);
        }
        for (int n = 2; n <= limit; ++n) {
            add(Ids(ids.begin(), ids.begin() + n));
            add(Ids(reserve.begin(), reserve.begin() + std::min(n, int(reserve.size()))));
        }
        Ids doubled = ids;
        doubled.insert(doubled.end(), ids.begin(), ids.end());
        for (int offset = 0; offset < count && groups.size() < max_groups; ++offset) {
            for (int n = 2; n <= limit; ++n) {
                add(Ids(doubled.begin() + offset, doubled.begin() + offset + n));
                if (n == 2) add({ids[offset], ids[(offset + count/2) % count]});
            }
        }
    }

    std::vector<map::Unit> resident;
    for (const auto& u : g.units[g.active]) if (u.at == g.order.at) resident.push_back(u);
    std::vector<March> moves;
    struct Overflow { int move; Ids ranked; };
    std::vector<Overflow> overflow;
    for (const auto& group : groups) {
        moves.push_back({group, {}});
        if (resident.size() + group.size() <= cap) continue;
        auto combined = resident;
        for (const auto& u : pool) if (map::contains_int(group, u.id)) combined.push_back(u);
        Ids order;
        for (const auto& u : g.strongest(combined, int(combined.size()))) order.push_back(u.id);
        moves.back().keep.assign(order.begin(), order.begin() + cap);
        overflow.push_back({int(moves.size()) - 1, std::move(order)});
    }
    // Sample substitutions across the overflow list before giving any
    // individual march a second alternative.
    int extras = 0;
    int width = std::min(int(overflow.size()), extra_keeps);
    for (int sweep = 0; sweep < cap && extras < extra_keeps; ++sweep) {
        for (int j = 0; j < width && extras < extra_keeps; ++j) {
            int index = int(std::round(double(j) * (int(overflow.size()) - 1) / std::max(1, width-1)));
            const auto& line = overflow[index];
            auto variant = moves[line.move];
            variant.keep[cap-1-sweep] = line.ranked[cap + (index+sweep) % (line.ranked.size()-cap)];
            moves.push_back(std::move(variant));
            ++extras;
        }
    }
    return moves;
}
}
