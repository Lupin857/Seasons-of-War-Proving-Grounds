#include "../../native/map/session.hpp"
#include "../../native/ai/challenger.hpp"
#ifdef OASIS_NEXT
#include "../../native/ai/next.hpp"
#endif
#include <chrono>
#include <iostream>
#include <tuple>

using namespace oasis;
using Report = map::Session::SearchReport;
using Clock = std::chrono::steady_clock;

static Report incumbent(const map::Game& view, int seat) {
    ai::Challenger bot(view, seat);
    return {seat, bot.selected, std::move(bot.rows)};
}
#ifdef OASIS_NEXT
static Report candidate(const map::Game& view, int seat) {
    ai::Next bot(view, seat);
    return {seat,bot.selected,std::move(bot.rows)};
}
constexpr auto baseline = incumbent;
#else
constexpr auto candidate = incumbent;
constexpr map::Session::OfflinePolicy baseline = nullptr;
#endif

// Test-only mutation of an independent, non-const copy. No state injector
// belongs in Session, and neither search ever receives this source Game.
static map::Game& fixture(map::Session& copy) {
    return const_cast<map::Game&>(copy.state());
}

static void changed_secrets(map::Game& g, int seat) {
    int other = 1-seat;
    for (auto& deck : g.unit_decks) std::reverse(deck.begin(), deck.end());
    std::reverse(g.market.begin()+g.row_size, g.market.end());
    g.rng_state ^= 0xFEDCBA9876543210ULL;
    for (auto& stack : g.stacks) for (auto& order : stack)
        if (order.seat == other) order.action = (order.action+1)%3;
    g.orders[other].fill(-1);
    for (auto roster : {&g.units[other], &g.recover[other], &g.battle.armies[other]})
        for (auto& u : *roster) {
            if (u.name != "Drifter") u.name = "<unseen>";
            u.gear = {"<unseen>"};
        }
    g.gear[other].assign(g.gear[other].size(), "<unseen>");
    g.discard[other].push_back("<unseen>");
    if (g.active != seat) {
        g.hand = g.fence_offers = g.pending_offers = {"<unseen>"};
        g.deployment = 9001;
        g.deployment_options = {99};
        g.offer_source = "<unseen>";
    }
}

static bool same_move(const ai::Decision& a, const ai::Decision& b) {
    auto action = [](const ai::Action& x) { return std::tie(x.kind,x.a,x.b,x.title,x.ids,x.keep); };
    auto entry = [](const combat::Entry& u) { return std::tie(u.map_id,u.name,u.arm,u.sh,u.gear); };
    return action(a.action) == action(b.action) &&
        std::equal(a.lineup.begin(),a.lineup.end(),b.lineup.begin(),b.lineup.end(),
                   [&](const auto& u,const auto& v){ return entry(u)==entry(v); });
}

static auto counters(const ai::Decision& d) {
    return std::tie(d.tie,d.samples,d.wins,d.terminal,d.quick,d.loss,d.deep,d.deep_wins,d.deep_quick,
        d.deep_loss,d.probes,d.hits,d.replies,d.adaptations,d.follow,d.pass_probes,d.pass_wins,
        d.pass_unresolved,d.gear_probes,d.gear_worlds,d.gear_combats,d.gear_wins,d.gear_unresolved,
        d.gear_decisive,d.work,d.tree_steps,d.tree_depth,d.tree_reserve,d.estimate);
}

struct Cost {
    int samples=0, probes=0, unresolved=0;
    std::vector<double> ms;
    void record(const Report& r, double elapsed) {
        ms.push_back(elapsed);
        for (const auto& d : r.rows) {
            samples += d.samples;
            probes += d.probes;
            unresolved += d.samples-d.terminal;
        }
    }
    void print() {
        std::sort(ms.begin(),ms.end());
        std::cout << "{\"meanMs\":" << std::accumulate(ms.begin(),ms.end(),0.)/ms.size()
                  << ",\"p95Ms\":" << ms.at((95*ms.size()+99)/100-1)
                  << ",\"samples\":" << samples << ",\"probes\":" << probes
                  << ",\"unresolved\":" << unresolved << "}";
    }
};

struct Trial {
    Cost costs[2];
    int count[8]{}, changed[8]{}, calls[2]{}, work[2]{}, twins=0;
    ai::Decision compare(const map::Session& game, int seat) {
        const int phase = game.state().phase;
        Report r[2], masked;
        ai::Decision pick[2];
        for (int n : {0,1}) {
            const int k = n ^ (twins%2);
            auto tick = Clock::now();
            pick[k] = game.choose(seat,&r[k],k ? candidate : baseline);
            double elapsed = std::chrono::duration<double,std::milli>(Clock::now()-tick).count();
            if (r[k].seat!=seat || !same_move(pick[k],r[k].rows.at(r[k].selected)))
                throw std::runtime_error("inconsistent choice");
            costs[k].record(r[k],elapsed);
        }
        auto twin = game;
        changed_secrets(fixture(twin),seat);
        auto choice = twin.choose(seat,&masked,candidate);
        if (!same_move(choice,pick[1]) || masked.seat!=seat || masked.selected!=r[1].selected ||
            masked.rows.size()!=r[1].rows.size()) throw std::runtime_error("twin selection");
        for (size_t i=0;i<masked.rows.size();++i) {
            const auto& a = masked.rows[i];
            const auto& b = r[1].rows[i];
            if (!same_move(a,b) || counters(a)!=counters(b)) throw std::runtime_error("twin row");
        }
        ++twins;
        ++calls[seat];
        ++count[phase];
        changed[phase] += !same_move(pick[0],pick[1]);
        // Preserve the same 350 historical positions for every experiment.
        if (baseline) pick[0] = game.choose(seat,&r[0]);
        for (const auto& d : r[0].rows) work[seat] += d.samples+d.probes;
        return pick[0];
    }
};

int main() try {
    map::Session game(538733,10,map::Session::HardPolicy::Reference);
    const auto& g = game.state();
    Trial test;
    map::Session extra = game;
    bool prepared = false;
    int steps=0, battles=0;
    while (g.winner<0) {
        if (++steps>4000) throw std::runtime_error("match limit");
        if (g.phase==map::Battle || (g.phase==map::Score && g.first_chooser()<0)) {
            battles += g.phase==map::Battle;
            if (!game.step()) throw std::runtime_error("automatic step");
            continue;
        }
        int seat = ai::decision_seat(g,game.formation_pending(0)?1:0);
        auto d = test.compare(game,seat);
        // Keep a separate legal Produce fork in case this deal has no shifts.
        if (!prepared && g.phase==map::Resolve && g.support[seat].empty()) {
            for (int at=0;at<5;++at) {
                if (g.stacks[at].empty() || g.stacks[at].back().seat!=seat ||
                    g.stacks[at].back().action!=map::Produce) continue;
                extra = game;
                auto& fork = fixture(extra);
                auto it = std::find(fork.market.begin()+fork.row_size,fork.market.end(),"Pack Beasts");
                if (it==fork.market.end()) break;
                fork.support[seat].push_back(*it);
                fork.market.erase(it);
                prepared = fork.reveal(at) && fork.phase==map::ProduceMove;
                break;
            }
        }
        if (g.phase==map::Score) d.action.keep = ai::recovery_choices(g);
        if (!(g.phase==map::Formation ? game.submit_formation(seat,d.lineup) : game.apply(seat,d.action)))
            throw std::runtime_error("Hard trajectory rejected");
    }
    // Current native baseline, recorded before the candidate was added.
    if (g.round_number!=9 || g.scores[0]!=10 || g.scores[1]!=11 || g.winner!=1 || battles!=6 ||
        test.calls[0]!=159 || test.calls[1]!=191 || test.work[0]!=24448 || test.work[1]!=32359)
        throw std::runtime_error("Hard baseline changed");
    bool supplemental = !test.count[map::ProduceMove];
    if (supplemental) {
        if (!prepared) throw std::runtime_error("missing Produce fixture");
        Trial fork;
        fork.compare(extra,extra.state().active);
        test.count[map::ProduceMove] = 1;
        test.changed[map::ProduceMove] = fork.changed[map::ProduceMove];
        test.twins += fork.twins;
    }
    for (int n : test.count) if (!n) throw std::runtime_error("uncovered phase");
    const char* names[]={"draft","planning","resolve","shop","move","score","produceMove","formation"};
    std::cout << "{\"seed\":538733,\"goal\":10,\"baselineDecisions\":350,\"supplementalShifts\":" << supplemental
              << ",\"twins\":" << test.twins << ",\"hard\":";
    test.costs[0].print();
    std::cout << ",\"challenger\":";
    test.costs[1].print();
    std::cout << ",\"phases\":{";
    for (int i=0;i<8;++i)
        std::cout << (i?",":"") << "\"" << names[i] << "\":{\"positions\":" << test.count[i]
                  << ",\"different\":" << test.changed[i] << "}";
    std::cout << "}}\n";
    return 0;
} catch (const std::exception& e) {
    std::cerr << e.what() << "\n";
    return 1;
}
