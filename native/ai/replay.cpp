// Replay the test-only ai-tree.trace produced by oracle.gd. Expected choices
// are assertions, never inputs to Search.
#include "search.hpp"
#include <fstream>
#include <iostream>
#include <string>

using oasis::ai::Search;
using oasis::ai::Tie;

static void require(bool ok, const char* detail) {
    if (!ok) throw std::runtime_error(detail);
}

int main(int argc, char** argv) {
    int roots = 0, trials = 0, selections = 0, delegates = 0, reserves = 0;
    try {
        require(argc == 2, "usage: replay ai-tree.trace");
        std::ifstream in(argv[1]);
        in.exceptions(std::ios::failbit | std::ios::badbit);
        std::string tag;
        for (;;) {
            in >> tag;
            if (tag == "END") break;
            require(tag == "R", "missing root");
            ++roots;
            int n, multiplier, viewer, planning, initial, reserve;
            in >> n >> multiplier >> viewer >> planning >> initial >> reserve;
            require(n >= 2 && n <= 1000000 && (viewer == 0 || viewer == 1), "root header");
            std::vector<Tie> menu(n);
            for (auto& tie : menu) in >> tie.normal >> tie.planning;
            Search tree(menu, multiplier, planning != 0);
            require(initial == tree.initial_budget() && reserve == tree.reserve_budget(), "budget");
            int count = 0;
            while (!tree.done()) {
                int batch, index;
                in >> tag >> batch >> index;
                require(tag == "T" && batch == tree.batch_id() && index == tree.begin(), "trial order");
                ++count;
                ++trials;
                in >> tag;
                while (tag == "S") {
                    int id, size, offset, shop, expected;
                    in >> id >> size >> offset >> shop >> expected;
                    require(tree.select(id, size, offset, shop != 0) == expected, "tree choice");
                    ++selections;
                    delegates += expected < 0;
                    in >> tag;
                }
                require(tag == "F", "missing outcome");
                int winner, immediate;
                in >> winner >> immediate;
                require(winner >= -1 && winner <= 1, "invalid winner");
                tree.finish(winner < 0 ? Search::Outcome::unresolved :
                    winner == viewer ? Search::Outcome::win : Search::Outcome::loss, immediate != 0);
            }
            int best, total;
            in >> tag >> best >> total;
            require(tag == "E" && count == total && tree.best() == best, "final decision");
            for (auto& row : tree.report()) {
                for (int value : {row.samples, row.wins, row.quick_wins, row.quick_losses,
                                  row.steps, row.depth, row.reserve}) {
                    int expected;
                    in >> expected;
                    require(expected == value, "branch counters");
                }
                reserves += row.reserve;
            }
        }
        require(roots == 24 && reserves > 0 && selections > 0, "incomplete fixture");
        in >> std::ws;
        require(in.eof(), "trailing records");
        std::cout << "PASS AI tree: " << roots << " searches, " << trials << " trials ("
                  << reserves << " reserve), " << selections << " selections ("
                  << delegates << " Shop delegations)\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL search " << roots << ", trial " << trials << ", selection "
                  << selections << ": " << e.what() << '\n';
        return 1;
    }
}
