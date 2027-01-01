#pragma once
#include "deal.hpp"
#include "../ai/light.hpp"

namespace oasis::map {

// One offline match. Only the trusted host reads state(). Keep the two
// private commitments outside Game so neither a view nor a fork contains them.
class Session {
public:
    // Reference is only for the historical GDScript differential fixtures.
    // It cannot be selected by the player or by a difficulty packet.
    using HardPolicy = ai::HardPolicy;
private:
    HardPolicy hard_policy;
    Game game;
    struct Settings {
        std::string level = "hard";
        bool fast = false, tree = false;
        int blocks = 1;
    };
    std::array<Settings,2> settings;
    std::array<ai::Lineup,2> pending;
    bool capture = false;
    combat::Playback playback;
    // A purchase or sale may identify a private card. Keep this text out
    // of Game, seat observations, search and untrusted projections.
    std::string status;

    bool resolve_committed(const combat::Input& both) {
        return game.enter_battle(both,capture ? &playback : nullptr);
    }

    bool may_choose(int seat) const {
        if (seat < 0 || seat > 1 || game.winner >= 0 || game.phase == Battle) return false;
        if (game.phase == Formation) return pending[seat].empty();
        if (game.phase == Score) return seat == game.first_chooser();
        return seat == game.active;
    }

public:
    // Optional diagnostics for the offline driver only. Never serialize
    // these reports into the player mirror or expose them to a rival.
    struct SearchReport {
        int seat=-1, selected=-1;
        std::vector<ai::Decision> rows;
    };
    // Offline comparison only. Never hand the policy a Session or the deal.
    using OfflinePolicy = SearchReport (*)(const Game&, int);
    explicit Session(std::uint64_t seed, int target = 10, HardPolicy hard = HardPolicy::Current)
        : hard_policy(hard), game(deal(seed,target)) {
        if (target <= 0) throw std::invalid_argument("nonpositive victory target");
    }

    const Game& state() const { return game; }
    const std::string& note() const { return status; }
    void set_capture(bool enabled) {
        capture = enabled;
        if (!enabled) playback.clear();
    }
    const combat::Playback& frames() const { return playback; }

    bool configure(int seat, const std::string& level, bool fast = false, bool tree = false,
                   int blocks = 1) {
        if (game.phase == Battle || seat < 0 || seat > 1 || blocks < 1 || blocks > 4 ||
            (level != "easy" && level != "normal" && level != "hard")) return false;
        settings[seat] = {level,fast,tree,blocks};
        return true;
    }

    // The sole input to search is reconstructed from this seat's observation.
    ai::Decision choose(int seat,SearchReport* report=nullptr, OfflinePolicy policy=nullptr) const {
        if(report)*report={};
        ai::Decision out{};
        if (!may_choose(seat)) return out;
        const auto& config = settings[seat];
        ai::MapAI bot(config.level);
        bot.hard_policy = hard_policy;
        bot.fast = config.fast;
        bot.use_tree = config.tree;
        bot.budget_multiplier = config.blocks;
        auto view = ai::decision_view(ai::observe(game,seat));
        if (policy) {
            auto result = policy(view,seat);
            if (result.seat != seat || result.selected < 0 || result.selected >= int(result.rows.size()))
                throw std::logic_error("invalid offline policy selection");
            const auto& choice = result.rows.at(result.selected);
            out.action = choice.action;
            out.lineup = choice.lineup;
            if (report) *report = std::move(result);
            return out;
        }
        if (game.phase == Formation) {
            out.lineup = bot.formation(view,seat);
            if (!out.lineup.empty()) out.action.kind = "formation";
        } else out.action = bot.choose(view);
        if(report)*report={seat,bot.selected,std::move(bot.last_report)};
        return out;
    }

    bool formation_pending(int seat) const {
        return seat >= 0 && seat <= 1 && !pending[seat].empty();
    }

    bool submit_formation(int seat, const ai::Lineup& lineup) {
        if (!may_choose(seat) || !game.can_form(seat,lineup) || lineup.empty()) return false;
        if (!formation_pending(1-seat)) {
            pending[seat] = lineup;
            return true;
        }
        combat::Input both{pending};
        both.formations[seat] = lineup;
        if (!resolve_committed(both)) return false;
        pending = {};
        return true;
    }

    bool enter_battle(const combat::Input& both) {
        return !formation_pending(0) && !formation_pending(1) && resolve_committed(both);
    }

    bool next_round(int chooser, int starter, const std::vector<int>& keep = {}) {
        if (!game.next_round(chooser,starter,keep)) return false;
        status.clear();
        return true;
    }

    bool reorder_support(int seat, int from, int to) {
        return may_choose(seat) && game.reorder_support(seat,from,to);
    }

    bool apply(int seat, const ai::Action& action) {
        if (!may_choose(seat) || game.phase == Formation) return false;
        if (game.phase == Score)
            return action.kind == "starter" && next_round(seat,action.a,action.keep);
        // Packet indices are untrusted. Use the shared action and site bounds
        // before any command dispatch that might index the player's pool.
        if (action.kind == "plan" && !legal_order(seat,action.a,action.b,game.river)) return false;
        if (!ai::apply(game,action,&status)) return false;
        if (game.phase == Planning) status.clear(); // Final draft or bonus pick.
        return true;
    }

    bool step(SearchReport* report=nullptr, int experimental=-1, OfflinePolicy policy=nullptr) {
        if ((policy && (experimental<0 || experimental>1)) || (!policy && experimental!=-1))
            throw std::invalid_argument("invalid offline policy seat");
        auto decide = [&](int seat) {
            return choose(seat,report,seat == experimental ? policy : nullptr);
        };
        if(report)*report={};
        if (game.winner >= 0) return false;
        if (game.phase == Battle) {
            auto reason = game.result.reason;
            if (!game.finish_battle()) return false;
            status = std::move(reason);
            playback.clear();
            return true;
        }
        if (game.phase == Score) {
            int chooser = game.first_chooser();
            int starter = chooser < 0 ? -1 : decide(chooser).action.a;
            // The host resolves recovery separately from choosing initiative.
            return next_round(chooser,starter,ai::recovery_choices(game));
        }
        if (game.phase == Formation) {
            int seat = formation_pending(0) ? 1 : 0;
            return submit_formation(seat,decide(seat).lineup);
        }
        int seat = game.active;
        return apply(seat,decide(seat).action);
    }
};

} // namespace oasis::map
