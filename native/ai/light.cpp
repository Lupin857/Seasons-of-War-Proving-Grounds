#include "../map/deal.hpp"
#include "light.hpp"
#include <fstream>
#include <iostream>

namespace ai = oasis::ai;
namespace game = oasis::map;

struct Case { int seed; const char* level; bool fast; int blocks, target; };
constexpr Case cases[] = {
    {538733,"easy",false,1,10}, {3,"normal",false,1,10}, {10,"normal",true,2,4},
    {1,"hard",true,1,4}, {17,"easy",true,1,4}
};

int main(int argc, char** argv) try {
    if (argc != 2) return 2;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit | std::ios::failbit);
    char tag;
    int decisions = 0, branches = 0, lineups = 0;
    for (const auto& c : cases) {
        ai::MapAI bot(c.level);
        bot.fast = c.fast;
        bot.use_tree = true;
        bot.budget_multiplier = c.blocks;
        auto g = game::deal(c.seed,c.target);
        int seed;
        in >> tag >> seed;
        if (tag != 'G' || seed != c.seed) return 2;
        auto record = [&]() {
            int best, size;
            in >> tag >> best >> size;
            if (tag != 'R' || best != bot.selected || best < 0 || size != int(bot.last_report.size()))
                throw std::runtime_error("decision mismatch at " + std::to_string(decisions));
            for (const auto& row : bot.last_report) {
                const std::int64_t fields[] = {row.tie,row.samples,row.wins,row.terminal,row.quick,row.loss,
                                               std::llround(row.estimate * 1e9)};
                for (int i = 0; i < 7; ++i) {
                    std::int64_t expected;
                    in >> expected;
                    if (fields[i] != expected) {
                        std::cerr << "Seed " << seed << " decision " << decisions << " field " << i
                                  << " expected " << expected << " got " << fields[i] << "\n";
                        throw std::runtime_error("report mismatch");
                    }
                }
                ++branches;
            }
            ++decisions;
        };
        for (int step = 0; g.winner < 0; ++step) {
            if (step >= 3000) return 2;
            if (g.phase == game::Formation) {
                oasis::combat::Input input;
                for (int seat : {0,1}) {
                    auto& lineup = input.formations[seat];
                    lineup = bot.formation(g,seat);
                    if (bot.difficulty == "hard") record();
                    int actor, size;
                    in >> tag >> actor >> size;
                    if (tag != 'F' || seat != actor || size != int(lineup.size())) return 1;
                    for (const auto& u : lineup) {
                        int id, name, arm, sh, count;
                        in >> id >> name >> arm >> sh >> count;
                        if (id != u.map_id || game::card_order.at(name) != u.name ||
                            arm != u.arm || sh != u.sh || count != int(u.gear.size())) return 1;
                        for (const auto& item : u.gear) {
                            in >> name;
                            if (game::card_order.at(name) != item) return 1;
                        }
                    }
                    ++lineups;
                }
                if (!g.enter_battle(input) || !g.finish_battle()) return 1;
            } else if (g.phase == game::Score) {
                int chooser = g.first_chooser(), starter = bot.choose_starter(g);
                if (chooser >= 0) record();
                if (!g.next_round(chooser,starter,ai::recovery_choices(g))) return 1;
            } else {
                if (!bot.resolve(g)) return 1;
                record();
            }
        }
        int round, first, second, winner;
        in >> tag >> round >> first >> second >> winner;
        if (tag != 'E' || round != g.round_number || first != g.scores[0] ||
            second != g.scores[1] || winner != g.winner) return 1;
    }
    in >> std::ws;
    if (!in.eof()) return 2;
    std::cout << "PASS light " << std::size(cases) << " games " << decisions << " decisions "
              << branches << " branches " << lineups << " lineups\n";
} catch (const std::exception& e) {
    std::cerr << "FAIL light " << e.what() << "\n";
    return 1;
}
