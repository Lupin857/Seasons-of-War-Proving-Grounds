#include "resolver.hpp"
#include <fstream>
#include <iostream>
#include <iomanip>
#include <sstream>

using namespace oasis::combat;

static bool same(const Result& a, const Result& b) {
    if (a.winner != b.winner || a.reason != b.reason || a.left != b.left ||
        a.water != b.water || a.losses != b.losses || a.defeated_gear != b.defeated_gear ||
        a.discarded != b.discarded) return false;
    for (int seat : {0,1}) {
        const auto& x = a.map_survivors[seat];
        const auto& y = b.map_survivors[seat];
        if (!std::equal(x.begin(), x.end(), y.begin(), y.end(), [](const auto& u, const auto& v) {
            return u.map_id == v.map_id && u.gear == v.gear;
        })) return false;
    }
    return true;
}

struct Check {
    std::istringstream input;
    explicit Check(const std::string& line) : input(line) {
        input.exceptions(std::ios::badbit | std::ios::failbit);
    }
    void value(const std::string& actual) {
        std::string expected;
        input >> std::quoted(expected);
        if (actual != expected) throw std::runtime_error("expected [" + expected + "] got [" + actual + "]");
    }
    void value(std::int64_t actual) {
        std::int64_t expected;
        input >> expected;
        if (actual != expected)
            throw std::runtime_error("expected " + std::to_string(expected) + " got " + std::to_string(actual));
    }
    template<class... T> void fields(const T&... values) { (value(values),...); }
    template<class T> void list(const T& items) {
        value(items.size());
        for (const auto& item : items) value(item);
    }
    void value(const UnitSnapshot& u) {
        fields(u.uid,u.map_id,u.name,u.copy,u.pow,u.dmg,u.arm,u.sh);
        list(u.gear);
    }
    void frame(const Frame& f) {
        fields(f.label,f.kind);
        list(f.lines);
        value(f.events.size());
        for (auto& e : f.events) fields(e.kind,e.from_uid,e.to_uid,e.value,e.text);
        value(f.moves.size());
        for (auto& m : f.moves) fields(m.uid,m.seat,m.kind,m.from,m.to,m.index);
        value(f.notes.size());
        for (auto& n : f.notes) {
            fields(n.source,n.uid,n.seat,n.kind,n.copy);
            list(n.targets);
        }
        for (const auto& side : f.snap) {
            value(side.charge.has_value());
            if (side.charge) value(*side.charge);
            list(side.deck);
            list(side.grave);
        }
        if (!input.eof()) input >> std::ws;
        if (!input.eof()) throw std::runtime_error("trailing frame fields");
    }
};

int main(int argc, char** argv) try {
    if (argc != 2) return 2;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit | std::ios::failbit);
    int count, frames = 0, failures = 0;
    in >> count;
    if (count != 288) return 2;
    Playback playback;
    for (int n = 0; n < count; ++n) {
        std::string name;
        in >> std::quoted(name);
        Input input;
        for (auto& team : input.formations) {
            int size;
            in >> size;
            if (size < 0 || size > 5) return 2;
            team.resize(size);
            for (auto& u : team) {
                int gear;
                in >> u.map_id >> std::quoted(u.name) >> u.arm >> u.sh >> gear;
                if (gear < 0 || gear > 3) return 2;
                u.gear.resize(gear);
                for (auto& item : u.gear) in >> std::quoted(item);
            }
        }
        int winner, length;
        in >> winner >> length;
        if (length < 2 || length > 5000) return 2;
        in.ignore(std::numeric_limits<std::streamsize>::max(),'\n');
        auto a = resolve(input), b = resolve(input,playback);
        if (!same(a,b) || b.winner != winner) throw std::runtime_error("outcome " + name);
        bool good = true;
        for (int i = 0; i < length; ++i) {
            std::string line;
            std::getline(in,line);
            if (!good) continue;
            try {
                Check(line).frame(playback.at(i));
            } catch (const std::exception& e) {
                if (failures < 12) std::cerr << name << " frame " << i << ": " << e.what() << "\n";
                good = false;
            }
        }
        if (int(playback.size()) != length || !good) ++failures;
        frames += length;
    }
    in >> std::ws;
    if (!in.eof()) return 2;
    std::cout << (failures ? "FAIL" : "PASS") << " playback " << count << " battles " << frames
              << " frames " << failures << " divergent battles\n";
    return failures ? 1 : 0;
} catch (const std::exception& e) {
    std::cerr << "FAIL playback " << e.what() << "\n";
    return 1;
}
