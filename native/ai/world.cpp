#include "world.hpp"
#include <fstream>
#include <iostream>
#include <sstream>
using namespace oasis::ai;

static void check(bool ok, const char* reason) {
    if (!ok) throw std::runtime_error(reason);
}

struct Reader {
    std::istringstream fields;
    int number() {
        int n;
        check(bool(fields >> n), "bad integer");
        return n;
    }
    int count() {
        int n = number();
        check(n >= 0 && n <= 4096, "bad count");
        return n;
    }
    std::string title() { return oasis::map::card_order.at(number()); }
    Names names() {
        Names result(count());
        for (auto& name : result) name = title();
        return result;
    }
    Face face() { return {title(), names()}; }
    Orders pool() { return {number(), number(), number()}; }
    Stacks stacks() {
        Stacks result;
        for (auto& stack : result) {
            stack.resize(count());
            for (auto& action : stack) action = number();
        }
        return result;
    }
    Observation read() {
        Observation o;
        o.viewer = number(); o.active = number(); o.score = number();
        for (auto& river : o.river) river = number();
        for (auto& size : o.deck_sizes) size = count();
        o.row = names(); o.draft = names(); o.hand = names(); o.fence_offers = names();
        o.owned = names(); o.rival_support = names(); o.seen_gear = names();
        o.rival_gear_count = count(); o.unrevealed = pool();
        for (auto& zone : o.backs) {
            zone.resize(count());
            for (auto& back : zone) back = {number(), number(), bool(number())};
        }
        o.sightings.resize(count());
        for (auto& group : o.sightings) {
            group.token = number();
            group.places.resize(count());
            for (auto& p : group.places) p = number();
            group.faces.resize(count());
            for (auto& f : group.faces) f = face();
        }
        o.stacks = stacks();
        return o;
    }
    void verify(const Observation& o, const Sample& s) {
        check(s.active == number(), "chooser");
        std::int64_t state;
        check(bool(fields >> state) && s.rng_state == std::uint64_t(state), "RNG state");
        for (const auto& deck : s.decks) check(deck == names(), "unit deck");
        check(s.stock == names(), "stock");
        check(s.gear == names(), "gear");
        check(s.discard == names(), "discard");
        check(s.remaining == pool(), "order pool");
        for (int z : {0,1}) {
            check(int(s.faces[z].size()) == count(), "roster length");
            for (std::size_t i = 0; i < s.faces[z].size(); ++i) {
                const auto& back = o.backs[z][i];
                check(back.id == number() && back.at == number(), "back");
                const auto& actual = s.faces[z][i];
                auto expected = face();
                check(actual.name == expected.name && actual.items == expected.items, "face");
                check((actual.name == "Drifter") == back.drifter, "back type");
            }
        }
        check(s.actions == stacks(), "stacks");
        fields >> std::ws;
        check(fields.eof(), "trailing fields");
    }
};

static void conserve(const Observation& o, const Sample& s) {
    std::map<std::string,int> counts;
    auto add = [&](const Names& names){ for (const auto& name : names) ++counts[name]; };
    add(o.row); add(o.draft); add(o.hand); add(o.fence_offers); add(o.owned); add(o.rival_support);
    add(s.stock); add(s.gear); add(s.discard);
    for (int i : {0,1,2}) {
        check(int(s.decks[i].size()) == o.deck_sizes[i], "deck length");
        add(s.decks[i]);
    }
    for (auto& zone : s.faces) for (auto& f : zone) { ++counts[f.name]; add(f.items); }
    for (auto& entry : oasis::map::cards)
        if (entry.second.copies > 0) check(counts[entry.first] == entry.second.copies, "card conservation");
    auto orders = s.remaining;
    for (int i : {0,1,2,3,4}) for (std::size_t j = 0; j < o.stacks[i].size(); ++j)
        if (o.stacks[i][j] == -1) ++orders.at(s.actions[i][j]);
    check(orders == o.unrevealed, "order conservation");
}

int main(int argc, char** argv) {
    int n = 0;
    try {
        check(argc == 2, "expected world.trace");
        std::ifstream in(argv[1]);
        std::string line, twin;
        while (std::getline(in, line) && line != "END") {
            if (n % 2) check(line == twin, "hidden twin");
            else twin = line;
            Reader reader{std::istringstream(line)};
            std::uint64_t seed;
            check(bool(reader.fields >> seed), "seed");
            const auto o = reader.read();
            const auto s = sample(o, seed);
            reader.verify(o, s);
            conserve(o, s);
            ++n;
        }
        in >> std::ws;
        check(n == 120 && line == "END" && in.eof(), "incomplete trace");
        std::cout << "PASS AI worlds: " << n << " samples, " << n/2 << " twin pairs, RNG and conservation\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL world " << n + 1 << ": " << e.what() << '\n';
        return 1;
    }
}
