#pragma once
#include "hard.hpp"

namespace oasis::ai {

struct ShopEntry {
    int last_id = -1, supports = 0;
    bool empty() const { return last_id < 0; }
};

// One trial, one sampled state. A planned visit never retains a private
// hand or a target across a change of shopper. Only planning menus persist.
class Continuation {
    using Actions = std::vector<Action>;
    using Groups = std::vector<Actions>;
    struct Sale { Action command; int water; };
    using Funding = std::vector<Sale>;
    struct Plan {
        int remaining = 0, slot = -1, hand = 0;
        Funding funding;
    };

    map::Game& g;
    Policy& bot;
    Decision& row;
    int trial;
    std::map<std::array<int,4>, Groups> planning;

    static bool same_group(const Action& a, const Action& b) {
        if (a.kind == "sell" || a.kind == "sell_support")
            return b.kind == "sell" || b.kind == "sell_support";
        if (a.kind != b.kind) return false;
        if (a.kind == "move") return a.ids == b.ids;
        if (a.kind == "buy" || a.kind == "plan") return a.a == b.a;
        return a.a == b.a && a.b == b.b && a.title == b.title;
    }

    // First-occurrence order matters. Draw once per intent, then choose
    // among its destinations, valid replacements, or overflow selections.
    static Groups group_choices(Actions options) {
        Groups groups;
        for (auto& a : options) {
            auto dst = std::find_if(groups.begin(), groups.end(),
                                    [&](const Actions& group) { return same_group(group.front(), a); });
            if (dst == groups.end()) {
                groups.emplace_back();
                dst = groups.end() - 1;
            }
            dst->push_back(std::move(a));
        }
        return groups;
    }

    Action sample_groups(const Groups& groups) {
        int i = bot.rollout_index(g.active, int(groups.size()));
        if (i < 0) return {};
        const auto& targets = groups[i];
        int j = bot.rollout_index(g.active, int(targets.size()));
        return j < 0 ? Action{} : targets[j];
    }

    Action sample_continuation(Actions options) {
        return sample_groups(group_choices(std::move(options)));
    }

    Action sample_plan() {
        const auto& left = g.orders[g.active];
        std::array<int,4> key{g.active,left[0],left[1],left[2]};
        auto slot = planning.try_emplace(key);
        if (slot.second) slot.first->second = group_choices(choices(g,true));
        return sample_groups(slot.first->second);
    }

    int funding_capacity(const Actions& sales, int ceiling, Funding& funding,
                         bool units_first = false) {
        auto probe = g;
        std::array<Actions, 2> pools;
        for (const auto& sale : sales)
            pools[units_first && sale.kind != "sell"].push_back(sale);
        for (auto& pool : pools) {
            while (!pool.empty()) {
                int index = bot.rollout_index(g.active, int(pool.size()));
                if (index < 0) return -1;
                auto sale = pool[index];
                pool.erase(pool.begin() + index);
                if (!ai::apply(probe,sale)) return -1;
                int water = probe.water[g.active];
                funding.push_back({sale,water});
                if (water >= ceiling) return water;
                if (sale.kind == "sell_support") {
                    for (auto& other : pool)
                        if (other.kind == "sell_support" && other.a > sale.a) --other.a;
                }
            }
        }
        return probe.water[g.active];
    }

    static int sales_needed(const Funding& funding, int price) {
        for (int i = 0; i < int(funding.size()); ++i)
            if (funding[i].water >= price) return i + 1;
        return std::numeric_limits<int>::max();
    }

    Actions planned_sales(ShopEntry entry) const {
        Actions sales;
        append_sales(g, sales);
        sales.erase(std::remove_if(sales.begin(), sales.end(), [&](const Action& a) {
            return a.kind == "sell" ? a.a > entry.last_id : a.a >= entry.supports;
        }), sales.end());
        return sales;
    }

    Action planned_shop_action(ShopEntry entry, Plan& plan) {
        if (g.deployment >= 0 || !g.fence_offers.empty())
            return sample_continuation(choices(g,true));
        if (!g.ready()) {
            Actions draws;
            append_draws(g,draws);
            return sample_continuation(std::move(draws));
        }
        if (!plan.remaining) return {"pass"};
        const int water = g.water[g.active];
        const auto offers = g.shop_offers();
        Actions sales;
        if (plan.slot < 0) {
            std::vector<int> targets, prices(offers.size());
            int ceiling = water;
            for (int i = 0; i < int(offers.size()); ++i) {
                if (!g.allows(i)) continue;
                prices[i] = g.shop_price(offers[i]);
                ceiling = std::max(ceiling, prices[i]);
                targets.push_back(i);
            }
            plan.funding.clear();
            Funding retry;
            if (ceiling > water) {
                sales = planned_sales(entry);
                int capacity = sales.empty() ? water : funding_capacity(sales, ceiling, plan.funding);
                if (capacity < 0) return {};
                int reachable = capacity;
                bool units = false, supports = false;
                for (const auto& sale : sales) {
                    units |= sale.kind == "sell";
                    supports |= sale.kind == "sell_support";
                }
                // A second sequence can preserve sale-trigger supports.
                if ((capacity < ceiling || plan.funding.size() > 1) && units && supports) {
                    int alternative = funding_capacity(sales, ceiling, retry, true);
                    if (alternative < 0) return {};
                    reachable = std::max(reachable, alternative);
                }
                targets.erase(std::remove_if(targets.begin(), targets.end(),
                    [&](int i) { return prices[i] > reachable; }), targets.end());
            }
            if (targets.empty()) return {"pass"};
            int pick = bot.rollout_index(g.active, int(targets.size()));
            if (pick < 0) return {};
            plan.slot = targets[pick];
            int price = prices[plan.slot];
            if (price > water && !retry.empty() &&
                sales_needed(retry,price) < sales_needed(plan.funding,price))
                plan.funding = std::move(retry);
            plan.hand = int(g.hand.size());
        }
        // A sale can reopen a previously exhausted deck, extending the hand.
        if (plan.slot >= plan.hand) {
            plan.slot += int(g.hand.size()) - plan.hand;
            plan.hand = int(g.hand.size());
        }
        if (plan.slot >= int(offers.size())) return {};
        if (g.shop_price(offers[plan.slot]) > water) {
            if (sales.empty()) sales = planned_sales(entry);
            if (plan.funding.empty()) return {};
            auto sale = plan.funding.front().command;
            if (std::none_of(sales.begin(), sales.end(), [&](const Action& other) {
                return sale.kind == other.kind && sale.a == other.a && sale.title == other.title;
            })) return {};
            plan.funding.erase(plan.funding.begin());
            return sale;
        }
        Actions buys;
        append_offer(g, plan.slot, offers[plan.slot], buys);
        return sample_continuation(std::move(buys));
    }

    bool can_close_round(int actor) const {
        for (const auto& stack : g.stacks) if (!stack.empty()) return false;
        int ceiling = g.scores[actor];
        for (int points : g.vp) ceiling += std::max(0,points);
        return ceiling >= g.target;
    }

    bool winning_pass() {
        if (!can_close_round(g.active)) return false;
        auto probe = g;
        if (!ai::apply(probe,{"pass"})) return false;
        bool terminal = probe.phase == map::Score && probe.winner >= 0;
        bool won = terminal && probe.winner == g.active;
        ++row.pass_probes;
        row.pass_wins += won;
        row.pass_unresolved += !terminal;
        return won;
    }

    Lineup contested_gear(int seat) {
        std::vector<Lineup> kits;
        for (auto& line : formations(g, seat)) {
            const auto& u = line.front();
            if (u.gear.size() != 1) continue;
            auto old = std::find_if(kits.begin(), kits.end(), [&](const Lineup& other) {
                return other.front().gear == u.gear;
            });
            if (old == kits.end()) {
                kits.push_back(std::move(line));
                if (kits.size() > 2) return {};
            } else if (u.arm >= old->front().arm && u.sh >= old->front().sh)
                *old = std::move(line);
        }
        if (kits.size() != 2) return {};
        ++row.gear_probes;
        std::array<bool,2> robust{true,true};
        bool unresolved = false;
        const auto visible = observe(g,seat);
        for (int sample : {0,1}) {
            auto key = gd::hash_array({"gear",seat,g.round_number,g.battle.at,trial,sample});
            auto world = sample_game(visible,key ? key : 1);
            ++row.gear_worlds;
            auto replies = formations(world, 1-seat);
            if (replies.empty() || replies.size() > 2) return {};
            for (const auto& reply : replies) {
                for (int i : {0,1}) {
                    auto probe = world;
                    bool valid = seat ? settle(probe,reply,kits[i]) : settle(probe,kits[i],reply);
                    if (!valid) throw std::logic_error("invalid contested gear lineup");
                    ++row.gear_combats;
                    bool terminal = probe.phase == map::Score && probe.winner >= 0;
                    bool won = terminal && probe.winner == seat;
                    row.gear_wins += won;
                    row.gear_unresolved += !terminal;
                    unresolved |= !terminal;
                    robust[i] &= won;
                }
            }
        }
        if (unresolved || robust[0] == robust[1]) return {};
        ++row.gear_decisive;
        return kits[robust[0] ? 0 : 1];
    }

public:
    Continuation(map::Game& game, Policy& policy, Decision& decision, int sample)
        : g(game), bot(policy), row(decision), trial(sample) {}

    ShopEntry shop_entry() const { return {g.next_id, int(g.support[g.active].size())}; }

    void shop_track(ShopEntry& entry, const Action& a) const {
        int removed = -1;
        if (a.kind == "sell_support") removed = a.a;
        else if (a.kind == "buy" && a.b >= 0 &&
                 map::cards.at(g.shop_offers().at(a.a)).kind == "support") removed = a.b;
        if (removed >= 0 && removed < entry.supports) --entry.supports;
    }

    bool project_shop(bool planned, ShopEntry entry = {}) {
        if (g.phase != map::ShopVisit) return false;
        const int seat = g.active;
        Plan plan;
        if (planned) {
            if (entry.empty()) entry = shop_entry();
            int quota = g.unit_buys + g.market_buys;
            if (g.fallback) quota = std::min(1,quota);
            plan.remaining = bot.rollout_index(seat,quota+1);
            if (plan.remaining < 0) return false;
        }
        for (int i = 0; i < 120; ++i) {
            Action a = planned ? planned_shop_action(entry,plan) : sample_continuation(choices(g,true));
            if (a.kind.empty()) return false;
            if (planned) {
                shop_track(entry,a);
                if (a.kind == "buy" && g.fence_offers.empty()) {
                    --plan.remaining;
                    plan.slot = -1;
                }
            }
            if (!ai::apply(g,a)) return false;
            if (g.phase != map::ShopVisit || g.active != seat) return true;
        }
        return false;
    }

    bool visit_shop(ShopEntry entry = {}) {
        int draw = bot.rollout_index(g.active,8);
        return draw >= 0 && project_shop(draw != 0,entry);
    }

    Lineup projected_lineup(int seat) {
        auto base = bot.formation(g,seat);
        if (base.size() == 1 && base[0].map_id >= 0 &&
            map::gear_capacity(base[0].name) == 1 &&
            !g.gear[seat].empty() && can_close_round(seat)) {
            auto best = contested_gear(seat);
            if (!best.empty()) return best;
        }
        return projected_formation(g,seat,base,
            [&](int actor,int count) { return bot.rollout_index(actor,count); });
    }

    bool resolve_formation() {
        auto first = projected_lineup(0);
        auto second = projected_lineup(1);
        return settle(g,std::move(first),std::move(second));
    }

    bool resolve_turn() {
        if (g.phase == map::ShopVisit) return visit_shop();
        if (g.phase == map::Move) {
            auto origins = g.origins(g.active,g.order.at);
            if (origins.empty()) return bot.resolve(g);
            if (winning_pass()) return ai::apply(g,{"pass"});
            bool garrisons = g.control(g.order.at) == g.active && Policy::marching(g,origins).empty();
            if (!garrisons && bot.rollout_index(g.active,8) != 0) return bot.resolve(g);
        } else if (g.phase != map::Planning) return bot.resolve(g);
        auto a = g.phase == map::Planning ? sample_plan() : sample_continuation(choices(g,true));
        return !a.kind.empty() && ai::apply(g,a);
    }
};

} // namespace oasis::ai
