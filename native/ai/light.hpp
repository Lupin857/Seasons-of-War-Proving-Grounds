#pragma once
#include "tree.hpp"
#include "next.hpp"

namespace oasis::ai {

// Legacy one-round search and fast Hard. These modes have no response
// probes or finalist stage. Hard still plays the sampled game to completion.
struct Light {
    std::vector<Decision> rows;
    int selected = -1;

    static int draft_pick(const map::Game& g) {
        int best = 0;
        double high = -std::numeric_limits<double>::infinity();
        for (int i = 0; i < int(g.draft.size()); ++i) {
            const auto& title = g.draft[i];
            double value = map::cards.at(title).power;
            if (title == "Pipewalker") {
                for (int field : {0,1,2}) {
                    if (g.control(field) < 0 && !g.river[field]) { value += 2; break; }
                }
            } else if (title == "Recruiter" && g.water[g.active] > 0) value += 1.5;
            else if (title == "Scrap Dealer" || title == "Drill Instructor" ||
                     title == "Sump Guardsman" || title == "Slinger" ||
                     title == "Namaki Spearfisher") value += 1;
            else if (title == "Ambusher") value += 1.5;
            else if (title == "Dew Collector") value += .75;
            if (value > high) { high = value; best = i; }
        }
        return best;
    }

    // Only evaluate a sampled position. A resolved win always overrides
    // this short-horizon estimate.
    static double cutoff(const map::Game& g, int viewer) {
        double lead = 0;
        const int distance = g.target - std::max(g.scores[0], g.scores[1]);
        const double horizon = std::clamp(distance / 4.0, .15, 1.0);
        for (int seat : {0,1}) {
            double economy = std::min(g.water[seat],6) * .075 + g.support[seat].size() * .15;
            double score = g.scores[seat] * .62 + economy * horizon;
            score += g.gear[seat].size() * .105 + Policy::total(g,g.units[seat]) * .075;
            score += Policy::total(g,g.recover[seat]) * .055 * horizon;
            for (int field : {0,1,2})
                if (g.control(field) == seat) score += g.vp[field] * (.40 - .16 * horizon);
            lead += seat == viewer ? score : -score;
        }
        return std::clamp(1.0 / (1.0 + std::exp(-lead)), .03, .97);
    }

    static void run(map::Game g, Decision& d, int viewer, int round, int sample,
                    const Lineup& answer, bool match) {
        Policy policy;
        if (match) policy.begin_rollout(gd::hash_array({viewer,round,sample}));
        begin(g,d,viewer,answer);
        for (;;) {
            for (int step = 0; g.phase != map::Score; ++step) {
                if (step >= 120) throw std::logic_error("light rollout limit");
                bool valid;
                if (g.phase == map::Draft)
                    valid = g.pick_draft(g.active, match ? policy.draft_pick(g) : draft_pick(g));
                else if (g.phase == map::Formation)
                    valid = settle(g,ai::formation(g,0),ai::formation(g,1));
                else valid = policy.resolve(g);
                if (!valid) throw std::logic_error("invalid light continuation");
            }
            if (!match || g.winner >= 0 || g.round_number >= round + 17) break;
            if (!g.next_round(g.first_chooser(),policy.projected_starter(g),recovery_choices(g)))
                throw std::logic_error("invalid light initiative");
        }
        ++d.samples;
        const bool win = g.winner == viewer;
        d.wins += win;
        d.terminal += g.winner >= 0;
        d.quick += win && g.round_number == round;
        d.loss += g.winner == 1-viewer && g.round_number == round;
        if (match) d.estimate = double(d.wins) / d.samples;
        else {
            double value = g.winner >= 0 ? double(win) : cutoff(g,viewer);
            d.estimate += (value - d.estimate) / d.samples;
        }
    }

    explicit Light(const map::Game& g, const std::string& level, bool fast = false,
                   int forming = -1, int blocks = 1) {
        if (level != "easy" && level != "normal" && !(level == "hard" && fast))
            throw std::invalid_argument("expected Easy, Normal or fast Hard");
        const int viewer = decision_seat(g,forming);
        if (viewer < 0 || viewer > 1) throw std::invalid_argument("decision seat");
        const int round = std::max(1,g.round_number + int(g.phase == map::Score));
        rows = menu(g,viewer,round,false);
        if (rows.empty()) return;
        selected = 0;
        if (rows.size() == 1) return;
        const auto root = observe(g,viewer);
        const int count = (fast || level == "easy" ? 1 : 3) * std::clamp(blocks,1,4);
        for (int i = count-1; i >= 0; --i) {
            auto world = sample_game(root,1009LL + round*173 + viewer*31 + i*7919LL);
            auto answer = opponent(world,viewer,round,i);
            for (auto it = rows.rbegin(); it != rows.rend(); ++it)
                run(world,*it,viewer,round,i,answer,level == "hard");
        }
        // All rows have identical sample counts and no rescue samples.
        for (int i = 1; i < int(rows.size()); ++i) {
            const auto& a = rows[i];
            const auto& b = rows[selected];
            if (std::abs(a.estimate - b.estimate) >= 1e-5 ? a.estimate > b.estimate :
                a.quick != b.quick ? a.quick > b.quick : a.tie > b.tie) selected = i;
        }
    }
};

// Synchronous counterpart to map_ai.gd. Scene scheduling and cached results
// from asynchronous think() belong to the eventual live adapter.
using ActiveHard = Next;
enum class HardPolicy { Current, Reference, Promoted };
struct MapAI {
    std::string difficulty;
    bool fast = false, use_tree = false;
    HardPolicy hard_policy = HardPolicy::Current;
    int budget_multiplier = 1, selected = -1;
    std::vector<Decision> last_report;

    explicit MapAI(const std::string& level = "hard")
        : difficulty(level == "easy" || level == "normal" ? level : "hard") {}

    Action choose(const map::Game& g, int forming = -1) {
        auto save = [&](auto search) {
            selected = search.selected;
            last_report = std::move(search.rows);
        };
        if (fast || difficulty != "hard") save(Light(g,difficulty,fast,forming,budget_multiplier));
        else if (use_tree) save(Tree(g,forming,budget_multiplier));
        else if (hard_policy == HardPolicy::Reference) save(Hard(g,forming,budget_multiplier));
        else if (hard_policy == HardPolicy::Promoted) save(Challenger(g,forming,budget_multiplier));
        else save(ActiveHard(g,forming,budget_multiplier));
        return selected < 0 ? Action{} : last_report.at(selected).action;
    }

    Lineup formation(const map::Game& g, int seat) {
        if (difficulty == "hard" && g.phase == map::Formation) {
            if (choose(g,seat).kind.empty()) return {};
            return last_report.at(selected).lineup;
        }
        return ai::formation(g,seat);
    }

    map::Order plan_order(const map::Game& g) {
        auto action = choose(g);
        if (action.kind.empty()) return Policy().plan_order(g);
        return {g.active,action.a,action.b};
    }

    int choose_starter(const map::Game& g) {
        int chooser = g.first_chooser();
        if (chooser < 0) return -1;
        auto action = choose(g);
        return action.kind.empty() ? chooser : action.a;
    }

    int pick_draft(const map::Game& g) {
        auto action = choose(g);
        return action.kind.empty() ? 0 : action.a;
    }

    int reveal_at(const map::Game& g) {
        auto action = choose(g);
        return action.kind.empty() ? Policy().reveal_at(g) : action.a;
    }

    Action resolve_action(map::Game& g) {
        if (g.phase == map::Score || g.phase == map::Formation || g.phase == map::Battle) return {};
        auto a = choose(g);
        return !a.kind.empty() && ai::apply(g,a) ? a : Action{};
    }

    bool resolve(map::Game& g) { return !resolve_action(g).kind.empty(); }
};

} // namespace oasis::ai
