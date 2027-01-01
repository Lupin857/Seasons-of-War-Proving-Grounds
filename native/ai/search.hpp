#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <stdexcept>
#include <unordered_map>
#include <vector>

namespace oasis::ai {

// ai_tree.gd, enabled path only. The caller owns legal menu ordering, exact
// observation interning (including the menu), engine hashes and simulation.
struct Tie {
    std::int64_t normal, planning;
};
struct Stats {
    int samples = 0, wins = 0, quick_wins = 0, quick_losses = 0;
    int steps = 0, depth = 0, reserve = 0;
    double rate(int count) const { return double(count) / std::max(1, samples); }
};

class Search {
    struct Edge {
        int index;
        int visits = 0, wins = 0;
        std::unordered_map<int, int> children;
    };
    struct Node {
        int size, offset;
        bool shop;
        int visits = 0;
        std::vector<int> edges;
    };
    std::vector<Tie> ties;
    std::vector<Stats> rows;
    std::vector<Edge> edges;
    std::vector<Node> nodes;
    std::vector<int> pending, path;
    bool planning, extending = false;
    int initial, limit, reserve_limit, completed = 0, batch = -1;

    int budget(int multiplier) const {
        int sweep = 3 * int(rows.size());
        int n = std::max(72, sweep + 4) * std::clamp(multiplier, 1, 4);
        return n + (n - sweep) % 2;
    }
    static double ucb(int wins, int visits, int total) {
        if (!visits) return std::numeric_limits<double>::infinity();
        return double(wins) / visits + 1.2 * std::sqrt(std::log(total + 1.0) / visits);
    }
    void next_batch() {
        if (completed >= limit && limit < reserve_limit &&
            std::all_of(rows.begin(), rows.end(), [](const Stats& r){ return r.wins == 0; }))
            limit = reserve_limit;
        if (completed >= limit) return;
        ++batch;
        for (int i = 0; i < int(rows.size()); ++i) pending.push_back(i);
        if (batch < 3) return;
        std::vector<double> priority;
        for (const auto& r : rows) priority.push_back(ucb(r.wins, r.samples, completed));
        std::sort(pending.begin(), pending.end(), [&](int a, int b){
            if (priority[a] != priority[b]) return priority[a] > priority[b];
            return ties[a].normal > ties[b].normal;
        });
        pending.resize(2);
    }
    bool better(int a, int b) const {
        const auto& x = rows[a];
        const auto& y = rows[b];
        // Match is_equal_approx on probabilities in [0,1].
        double p = x.rate(x.wins), q = y.rate(y.wins);
        if (std::abs(p - q) >= 1e-5) return p > q;
        if (x.rate(x.quick_wins) != y.rate(y.quick_wins))
            return x.rate(x.quick_wins) > y.rate(y.quick_wins);
        if (planning && !x.wins && !y.wins) {
            if (x.rate(x.quick_losses) != y.rate(y.quick_losses))
                return x.rate(x.quick_losses) < y.rate(y.quick_losses);
            return ties[a].planning > ties[b].planning;
        }
        return ties[a].normal > ties[b].normal;
    }

public:
    Search(const std::vector<Tie>& menu, int multiplier, bool threat)
        : ties(menu), rows(menu.size()), planning(threat) {
        if (menu.size() > 1000000) throw std::length_error("root menu");
        initial = limit = menu.size() < 2 ? 0 : budget(multiplier);
        reserve_limit = budget(2 * std::clamp(multiplier, 1, 4));
        for (int i = 0; i < int(rows.size()); ++i) edges.push_back({i, 0, 0, {}});
        if (initial) next_batch();
    }
    int initial_budget() const { return initial; }
    int reserve_budget() const { return reserve_limit; }
    int batch_id() const { return batch; }
    const std::vector<Stats>& report() const { return rows; }
    bool done() const { return pending.empty(); }
    int begin() {
        if (done() || !path.empty()) throw std::logic_error("unexpected trial");
        extending = true;
        path.push_back(pending.back()); // Godot tasks are a stack.
        return path.front();
    }
    bool can_extend() const { return extending && path.size() < 12; }

    // Call only on a viewer decision with multiple choices. -1 delegates
    // the first visit to a private Shop hand to the rollout policy.
    int select(int observation, int size, int offset, bool shop) {
        if (!can_extend() || size < 2 || offset < 0 || offset >= size)
            throw std::logic_error("invalid observation");
        auto& children = edges[path.back()].children;
        auto entry = children.emplace(observation, int(nodes.size()));
        if (entry.second) {
            nodes.push_back({size, offset, shop, 0, {}});
            if (shop) { extending = false; return -1; }
        }
        auto& node = nodes[entry.first->second];
        if (node.size != size || node.offset != offset || node.shop != shop)
            throw std::logic_error("inconsistent observation");
        int width = std::min(size, 1 + int(std::sqrt(node.visits)));
        int chosen = -1;
        if (int(node.edges.size()) < width) {
            int index = int((offset + node.edges.size()) % size);
            chosen = int(edges.size());
            node.edges.push_back(chosen);
            edges.push_back({index, 0, 0, {}});
            extending = false;
        } else {
            double best = -1;
            for (int id : node.edges) {
                auto& edge = edges[id];
                double v = ucb(edge.wins, edge.visits, node.visits);
                if (v > best) { best = v; chosen = id; }
            }
        }
        ++node.visits;
        path.push_back(chosen);
        return edges[chosen].index;
    }
    enum class Outcome { win, loss, unresolved };
    void finish(Outcome outcome, bool immediate) {
        if (path.empty()) throw std::logic_error("missing trial");
        bool win = outcome == Outcome::win;
        for (std::size_t i = 1; i < path.size(); ++i) {
            auto& edge = edges[path[i]];
            ++edge.visits;
            edge.wins += win;
        }
        auto& r = rows[path.front()];
        ++r.samples;
        r.wins += win;
        r.quick_wins += win && immediate;
        r.quick_losses += outcome == Outcome::loss && immediate;
        r.steps += int(path.size());
        r.depth = std::max(r.depth, int(path.size()));
        r.reserve += completed >= initial;
        ++completed;
        path.clear();
        extending = false;
        pending.pop_back();
        if (pending.empty()) next_batch();
    }
    int best() const {
        if (rows.empty()) return -1;
        int chosen = 0;
        for (int i = 1; i < int(rows.size()); ++i) if (better(i, chosen)) chosen = i;
        return chosen;
    }
};
} // namespace oasis::ai
