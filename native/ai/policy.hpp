#pragma once
#include "formation.hpp"
#include "pcg.hpp"
#include "variant.hpp"

namespace oasis::ai {

// Rollout heuristics. The actor sees its own units and choices, plus public
// control and counts. Resolving a selected command belongs to map::Game.
class Policy {
    using Game = map::Game;
    using Units = std::vector<map::Unit>;
    std::array<Pcg, 2> streams{Pcg(0), Pcg(0)};
    bool seeded = false;

    static Units stationed(const Game& g, int seat, int at) {
        Units out;
        for (const auto& u : g.units[seat]) if (u.at == at) out.push_back(u);
        return out;
    }

    static int defense(const Game& g, int seat, int at) {
        const auto& enemy = g.units[1-seat];
        return 2 * int(std::count_if(enemy.begin(), enemy.end(),
                                    [&](const auto& u) { return u.at == at; }));
    }

public:
    // Base units precede field groups. Leave one unit behind per field
    // before ranking the combined force. Ties preserve this input order.
    static Units marching(const Game& g, const Units& origins) {
        Units mobile;
        std::array<Units, 3> fields;
        for (const auto& u : origins) {
            if (u.at >= 3) mobile.push_back(u);
            else fields.at(u.at).push_back(u);
        }
        for (auto& local : fields) {
            int count = int(local.size());
            if (count < 2) continue;
            auto group = g.strongest(std::move(local), count - 1);
            mobile.insert(mobile.end(), group.begin(), group.end());
        }
        return g.strongest(std::move(mobile));
    }

private:
    map::Order sample_order(const Game& g) {
        const int seat = g.active, base = seat + 3;
        const auto& remaining = g.orders[seat];
        // Derive routes from the current value. A fork can replace a Game
        // in place at the same address and round number.
        std::vector<int> fields, shops{base, base}, choices;
        for (int i : {0,1,2}) {
            const int owner = g.control(i);
            if (map::legal_order(seat, map::Shop, i, g.river)) {
                shops.push_back(i);
                if (owner == seat) shops.push_back(i);
            }
            if (!g.origins(seat,i).empty()) {
                fields.push_back(i);
                if (owner != seat) fields.push_back(i);
            }
        }
        if (remaining[map::Mobilize] && !fields.empty()) choices.push_back(map::Mobilize);
        if (remaining[map::Shop] && g.water[seat] > 0) choices.push_back(map::Shop);
        if (remaining[map::Produce]) choices.push_back(map::Produce);
        if (choices.empty())
            for (int a : {map::Shop,map::Mobilize,map::Produce})
                if (remaining[a]) choices.push_back(a);
        auto& rng = streams[seat];
        const int action = choices[rng.index(int(choices.size()))];
        int at = base;
        if (action == map::Mobilize)
            at = fields.empty() ? rng.index(3) : fields[rng.index(int(fields.size()))];
        else if (action == map::Shop) at = shops[rng.index(int(shops.size()))];
        else {
            const int target = rng.index(4);
            if (target < 3) at = target;
        }
        return {seat, action, at};
    }

    static double support_value(const Game& g, const std::string& name) {
        const auto& row = g.support[g.active];
        if (row.size() >= 5) return -1;
        bool fresh = std::find(row.begin(), row.end(), name) == row.end();
        auto count = g.units[g.active].size();
        if ((name == "Moisture Harvester" || name == "Wind Farm") && fresh)
            return g.round_number <= 4 ? 3.4 : 1.2;
        if (name == "Infirmary Tent") return count >= 6 && fresh ? 3.0 : 0.0;
        if (name == "Smithy" || name == "Dowser's Bathhouse" ||
            name == "Training Yard" || name == "Dowser's Blessing") return count >= 3 ? 2.2 : 0.0;
        if ((name == "The Fence" || name == "Mobile Workshop") && fresh) return 2.2;
        return -1;
    }

    bool shop(Game& g) {
        const int seat = g.active;
        auto& rng = streams[seat];
        if (g.deployment >= 0) {
            const auto& sites = g.deployment_options;
            return g.deploy_pipewalker(sites.at(seeded ? rng.index(int(sites.size())) : 0));
        }
        if (!g.ready()) {
            int budget = g.water[seat];
            if (seeded) budget = 1 + rng.index(std::clamp(budget,1,3));
            else if (!g.hand.empty()) budget -= map::cards.at(g.hand.front()).cost;
            else if (budget == 3) budget = 2;
            for (int cost : {std::clamp(budget,1,3),1,2,3})
                if (g.draw_pair(cost)) return true;
        }
        const auto offers = g.shop_offers();
        int picked = -1, replace = -1;
        double best = 0;
        Units roster;
        bool loaded = false;
        for (int i = 0; i < int(offers.size()); ++i) {
            if (!g.can_start_purchase(seat, i)) continue;
            const auto& name = offers[i];
            const auto& card = map::cards.at(name);
            if (card.kind == "unit" && !loaded) {
                roster = stationed(g, seat, g.order.at);
                loaded = true;
            }
            int candidate = -1;
            double value = -1;
            if (seeded) {
                if (card.kind == "unit" && roster.size() >= 5)
                    candidate = roster[rng.index(int(roster.size()))].id;
                else if (card.kind == "support" && g.support[seat].size() >= 5)
                    candidate = rng.index(int(g.support[seat].size()));
                value = 1.0 + rng.randf();
            } else if (card.kind == "unit") {
                value = 2 + card.power * 1.1 - g.shop_price(name) * 0.5;
                if (roster.size() >= 5) {
                    const auto weak = g.strongest(roster).back();
                    if (card.power <= g.strength(weak)) continue;
                    candidate = weak.id;
                    value -= g.strength(weak);
                }
            } else if (card.kind == "support") value = support_value(g, name);
            else if (card.kind == "gear" &&
                     (!g.shop_price(name) || (g.gear[seat].empty() && g.units[seat].size() >= 3)))
                value = 2.5;
            if (value > best) {
                best = value;
                picked = i;
                replace = candidate;
            }
        }
        if (picked >= 0 && g.buy(picked, replace)) return true;
        return g.skip_fence() || g.finish_order();
    }

    bool move(Game& g) {
        int seat = g.active, at = g.order.at;
        int owner = g.control(at);
        auto origins = g.origins(seat, at);
        auto selected = marching(g, origins);
        int limit = std::min(5, g.order.pack_limit);
        int count = owner == 1-seat ? limit : std::min(limit, 2);
        if (seeded) {
            auto& rng = streams[seat];
            if (selected.empty() || rng.index(4) == 0) selected = g.strongest(std::move(origins));
            if (!selected.empty()) {
                count = std::min(limit, int(selected.size()));
                if (owner != 1-seat) count = 1 + rng.index(count);
            }
        }
        if (count < int(selected.size())) selected.resize(count);
        if (!seeded && owner == 1-seat && total(g, selected) + 1 < defense(g, seat, at))
            return g.finish_order();
        std::vector<int> ids, keep;
        if (owner == seat) {
            auto local = stationed(g, seat, at);
            if (local.size() + selected.size() > 5) {
                local.insert(local.end(), selected.begin(), selected.end());
                for (const auto& u : g.strongest(std::move(local))) keep.push_back(u.id);
            }
        }
        for (const auto& u : selected) ids.push_back(u.id);
        return g.move(ids, keep) || g.finish_order();
    }

public:
    void begin_rollout(std::int64_t seed) {
        for (int seat : {0,1}) streams[seat] = Pcg(gd::hash_array({seed,seat}));
        seeded = true;
    }

    std::uint64_t stream_state(int seat) const { return seeded ? streams.at(seat).state : 0; }

    int rollout_index(int seat, int count) {
        if (!seeded || seat < 0 || seat > 1 || count < 1) return -1;
        return streams[seat].index(count);
    }

    int draft_pick(const Game& g) { return rollout_index(g.active, int(g.draft.size())); }

    int projected_starter(const Game& g) {
        int chooser = g.first_chooser();
        if (chooser < 0) return -1;
        if (seeded) return streams[chooser].index(2);
        for (int i : {0,1,2}) if (g.control(i) < 0) return chooser;
        return 1 - chooser;
    }

    static int total(const Game& g, const Units& units) {
        int power = 0;
        for (const auto& u : units) power += g.strength(u);
        return power;
    }

    map::Order plan_order(const Game& g) {
        if (seeded) return sample_order(g);
        int seat = g.active;
        const auto& left = g.orders[seat];
        std::array<bool,3> seen{};
        std::array<bool,5> used{};
        for (const auto& stack : g.stacks)
            for (const auto& token : stack)
                if (token.seat == seat) seen[token.action] = used[token.at] = true;
        int want = map::Mobilize;
        if (!seen[map::Shop] && g.water[seat] >= 2) want = map::Shop;
        else if (!seen[map::Produce] && (g.water[seat] < 3 || !left[map::Mobilize]))
            want = map::Produce;
        else if (!left[map::Mobilize]) want = left[map::Shop] ? map::Shop : map::Produce;
        if (!left[want])
            for (int a : {map::Shop,map::Mobilize,map::Produce})
                if (left[a]) { want = a; break; }
        int at = seat + 3;
        if (want == map::Mobilize) {
            double best = -std::numeric_limits<double>::infinity();
            for (int i : {0,1,2}) {
                int power = total(g, marching(g, g.origins(seat,i)));
                auto owner = g.control(i);
                double value = power * 0.35 - defense(g,seat,i) * 0.55 + g.vp[i];
                if (owner == -1) value += 4;
                if (owner == seat) value -= 4;
                if (power == 0) value -= 12;
                if (used[i]) value -= 4;
                if (g.spigot[i] || g.reservoir[i]) value += 0.6;
                if (value > best) { at = i; best = value; }
            }
        }
        return {seat,want,at};
    }

    bool plan(Game& g) {
        auto order = plan_order(g);
        return g.place_order(order.seat, order.action, order.at);
    }

    int reveal_at(const Game& g) {
        std::vector<int> exposed;
        for (int i = 0; i < int(g.stacks.size()); ++i) {
            const auto& stack = g.stacks[i];
            if (stack.empty() || stack.back().seat != g.active) continue;
            if (!seeded && stack.back().action == map::Shop && g.water[g.active] >= 2) return i;
            exposed.push_back(i);
        }
        if (exposed.empty()) return -1;
        return exposed[seeded ? streams[g.active].index(int(exposed.size())) : 0];
    }

    bool resolve(Game& g) {
        switch (g.phase) {
            case map::Planning: return plan(g);
            case map::Resolve: return g.reveal(reveal_at(g));
            case map::ShopVisit: return shop(g);
            case map::Move: return move(g);
            case map::ProduceMove: {
                const auto home = g.strongest(stationed(g, g.active, 3 + g.active));
                for (int i : {0,1,2}) {
                    if (g.control(i) != -1) continue;
                    for (const auto& u : home) if (g.produce_shift(u.id, i)) return true;
                }
                return g.finish_order();
            }
            default: return false;
        }
    }

    std::vector<combat::Entry> formation(const Game& g, int seat) const {
        return ai::formation(g, seat);
    }
};

} // namespace oasis::ai
