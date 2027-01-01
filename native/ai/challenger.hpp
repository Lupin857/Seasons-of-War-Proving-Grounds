#pragma once
#include "hard.hpp"

namespace oasis::ai {

// Experimental offline search. Reuse Hard's legal actions, sampled replies,
// reply cache and win accounting. Also allow ending the Shop visit early.
struct Challenger {
    std::vector<Decision> rows;
    int selected = -1;

    explicit Challenger(const map::Game& view, int forming = -1, int blocks = 1) {
        Hard search;
        const int seat = decision_seat(view, forming);
        if (seat < 0 || seat > 1) throw std::invalid_argument("challenger seat");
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
        auto batch = [&](int count, bool reply) {
            for (int n = 0; n < count * blocks; ++n, ++sample) {
                auto world = sample_game(root, 1009LL + search.round * 173LL + seat * 31 + sample * 7919LL);
                auto answer = opponent(world, seat, search.round, sample);
                for (int i : pool) {
                    auto& d = rows[i];
                    search.run(world, d, sample, reply, answer);
                    // Keep the initial evidence. Give a tested reply twice
                    // the weight of a policy continuation, without counting
                    // the nested probes as independent wins.
                    d.estimate = double(d.wins + d.deep_wins) / (d.samples + d.deep);
                }
            }
        };
        auto narrow = [&](size_t width) {
            // Every row still in contention has faced the same worlds.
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
            pool.resize(std::min(width, pool.size()));
        };

        // Bound the initial sweep for large march and equipment menus.
        // After committing formations there is no immediate counterorder.
        const bool battle = view.phase == map::Formation;
        batch(battle || rows.size() > 14 ? 3 : 5, false);
        narrow(4);
        batch(battle ? 1 : 3, false);
        narrow(2);
        batch(2, !battle);
        narrow(1);
        selected = pool.front();
    }
};

} // namespace oasis::ai
