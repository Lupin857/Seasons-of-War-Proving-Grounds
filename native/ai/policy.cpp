#include "policy.hpp"
#include "../map/transcript.hpp"

namespace ai = oasis::ai;

static bool advance(Game& g, ai::Policy& policy, int key, bool seeded) {
    switch (g.phase) {
        case Draft: return g.pick_draft(g.active, seeded ? policy.draft_pick(g) : 0);
        case Formation: {
            oasis::combat::Input input;
            for (int seat : {0,1}) {
                auto team = policy.formation(g, seat);
                if (seeded && key % 2 == 0) {
                    team = ai::projected_formation(g, seat, team,
                        [&](int actor, int count) { return policy.rollout_index(actor, count); });
                }
                input.formations[seat] = std::move(team);
            }
            return g.enter_battle(input);
        }
        case Battle: return g.finish_battle();
        case Score: return g.next_round(g.first_chooser(), policy.projected_starter(g),
                                        ai::recovery_choices(g));
        default: return policy.resolve(g);
    }
}

int main(int argc, char** argv) try {
    if (argc != 2) return 2;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit | std::ios::failbit);
    int steps = 0, battles = 0;
    for (int key = 1; key <= 20; ++key) {
        char tag;
        int seed, rollout;
        in >> tag >> seed >> rollout;
        const bool seeded = key <= 16;
        if (tag != 'G' || seed != key || rollout != (seeded ? key * 7919 + 1009 : -1)) return 2;
        Game g = deal(key);
        ai::Policy policy;
        if (seeded) policy.begin_rollout(rollout);
        for (int step = 0; (in >> tag) && tag == 'S'; ++step) {
            if (g.winner >= 0 || step >= 3000) return 2;
            std::int64_t first, second, rng;
            int length;
            in >> first >> second >> rng >> length;
            if (length < 1 || length > 8192) return 2;
            Vec expected(length);
            for (auto& value : expected) in >> value;
            const auto before = g.phase;
            if (!advance(g, policy, key, seeded)) {
                std::cerr << "Rejected decision " << key << " step " << step << " phase " << before << "\n";
                return 1;
            }
            const auto actual = extended(g);
            if (actual != expected || g.rng_state != std::uint64_t(rng) ||
                policy.stream_state(0) != std::uint64_t(first) ||
                policy.stream_state(1) != std::uint64_t(second)) {
                auto i = std::size_t(std::mismatch(actual.begin(), actual.end(),
                                     expected.begin(), expected.end()).first - actual.begin());
                std::cerr << "Policy game " << key << " step " << step << " phase " << before
                          << " field " << i << " streams " << policy.stream_state(0) << " "
                          << policy.stream_state(1) << " expected " << std::uint64_t(first) << " "
                          << std::uint64_t(second) << "\n";
                if (i < actual.size() && i < expected.size())
                    std::cerr << "got " << actual[i] << " expected " << expected[i] << "\n";
                return 1;
            }
            ++steps;
            if (before == Formation) ++battles;
        }
        if (tag != 'E' || g.winner < 0) return 2;
    }
    in >> std::ws;
    if (!in.eof()) return 2;
    std::cout << "PASS policy 20 games " << steps << " steps " << battles << " battles\n";
    return 0;
} catch (const std::exception& e) {
    std::cerr << e.what() << "\n";
    return 2;
}
