#pragma once
#include "challenger.hpp"
#include "continuation.hpp"

namespace oasis::ai {

// Spend one of Challenger's two reply waves on more
// paired games before committing to the finalists. Keep the existing
// simultaneous formation search, which has no reply budget to redistribute.
struct Next {
private:
    // Sample a recruitment then equipment sequence. A one-water shortfall
    // may be covered by an asset held on entry, never by cycling a new buy.
    static bool shop(map::Game& g, Policy& p, Continuation& visit, ShopEntry& entry) {
        if (entry.empty()) entry = visit.shop_entry();
        if (!g.ready() || g.deployment >= 0 || !g.fence_offers.empty())
            return p.resolve(g);
        const int seat = g.active;
        auto offers = g.shop_offers();
        for (auto kind : {"unit","gear"}) {
            std::vector<Action> buys;
            bool short_one = false;
            for (int i = 0; i < int(offers.size()); ++i) {
                if (!g.allows(i) || map::cards.at(offers[i]).kind != kind) continue;
                short_one |= g.shop_price(offers[i]) == g.water[seat] + 1;
                append_offer(g,i,offers[i],buys);
            }
            if (!buys.empty())
                return ai::apply(g,buys[p.rollout_index(seat,int(buys.size()))]);
            if (short_one && g.sales_open()) {
                std::vector<Action> sales;
                append_sales(g,sales);
                for (auto& a : sales) {
                    if (a.kind == "sell" ? a.a > entry.last_id : a.a >= entry.supports) continue;
                    visit.shop_track(entry,a);
                    return ai::apply(g,a);
                }
            }
        }
        return g.finish_order();
    }

    static void funded(map::Game g, Hard& search, Decision& d, int sample) {
        Policy p;
        p.begin_rollout(gd::hash_array({search.viewer,search.round,sample}));
        Continuation visit(g,p,d,sample);
        ShopEntry entry;
        if (g.phase == map::ShopVisit) {
            entry = visit.shop_entry();
            visit.shop_track(entry,d.action);
        }
        begin(g,d,search.viewer,{});
        for (int step = 0; g.phase != map::Score; ++step) {
            if (step >= 120) throw std::logic_error("funded rollout limit");
            if (g.phase != map::ShopVisit) entry = {};
            bool ok;
            if (g.phase == map::ShopVisit) ok = shop(g,p,visit,entry);
            else if (g.phase == map::Formation) ok = settle(g,formation(g,0),formation(g,1));
            else if (g.phase == map::Draft) ok = g.pick_draft(g.active,p.draft_pick(g));
            else if (g.phase == map::Resolve) {
                // Only inspect the actor's exposed orders.
                auto sites = g.exposed(g.active);
                auto rank = [&](int at) {
                    int a = g.stacks[at].back().action;
                    return a == map::Produce ? 0 : a == map::Shop ? 1 : 2;
                };
                int at = sites.at(0);
                for (int i : sites) if (rank(i) < rank(at)) at = i;
                ok = g.reveal(at);
            } else ok = p.resolve(g);
            if (!ok) throw std::logic_error("invalid funded continuation");
        }
        ++d.samples;
        if (g.winner >= 0) {
            ++d.terminal;
            d.wins += g.winner == search.viewer;
            d.quick += g.winner == search.viewer;
            d.loss += g.winner != search.viewer;
        } else {
            Decision future{};
            future.action = {"starter", p.projected_starter(g)};
            search.run(std::move(g),future,sample,false,{});
            d.terminal += future.terminal;
            d.wins += future.wins;
        }
    }

public:
    static constexpr const char* policy_id = "next";
    std::vector<Decision> rows;
    int selected = -1;

    explicit Next(const map::Game& view, int forming = -1, int blocks = 1) {
        if (view.phase == map::Formation) {
            Challenger battle(view, forming, blocks);
            rows = std::move(battle.rows);
            selected = battle.selected;
            return;
        }
        Hard search;
        const int seat = decision_seat(view, forming);
        if (seat < 0 || seat > 1) throw std::invalid_argument("next seat");
        search.viewer = seat;
        search.round = std::max(1, view.round_number + int(view.phase == map::Score));
        search.tie = planning_tie(view, seat);
        rows = menu(view, seat, search.round, true);
        if (rows.empty()) return;
        selected = 0;
        if (rows.size() == 1) return;

        const auto root = observe(view, seat);
        blocks = std::clamp(blocks, 1, 4);
        std::vector<int> pool(rows.size());
        std::iota(pool.begin(), pool.end(), 0);
        int sample = 0;
        auto stage = [&](int count, size_t keep, bool reply = false) {
            for (int n = 0; n < count * blocks; ++n, ++sample) {
                const auto world = sample_game(root, 1009LL + search.round * 173LL + seat * 31 + sample * 7919LL);
                for (int i : pool) {
                    auto& d = rows[i];
                    if (!reply && sample % 2 == 0 &&
                        (view.phase == map::ShopVisit || view.phase == map::Resolve))
                        funded(world,search,d,sample);
                    else search.run(world, d, sample, reply, {});
                    // Same double weight for a tested reply as Challenger.
                    // The probes that chose the reply are not extra games.
                    d.estimate = double(d.wins + d.deep_wins) / (d.samples + d.deep);
                }
            }
            if (pool.size() <= keep) return;
            std::stable_sort(pool.begin(), pool.end(), [&](int i, int j) {
                const auto& a = rows[i];
                const auto& b = rows[j];
                if (a.estimate != b.estimate) return a.estimate > b.estimate;
                if (a.quick != b.quick) return a.quick > b.quick;
                if (a.loss != b.loss) return a.loss < b.loss;
                if (a.deep_wins != b.deep_wins) return a.deep_wins > b.deep_wins;
                if (search.tie && !a.wins)
                    return gd::hash_array({search.tie, a.tie}) > gd::hash_array({search.tie, b.tie});
                return a.tie > b.tie;
            });
            pool.resize(keep);
        };

        // Keep the large-menu sweep bounded. Up to seven actions get a
        // second look before the four-way cut, including all typical draws.
        stage(rows.size() > 14 ? 3 : 6, 7);
        stage(3, 4);
        stage(4, 2);
        stage(4, 2);
        stage(1, 1, true);
        selected = pool.front();
    }
};

} // namespace oasis::ai
