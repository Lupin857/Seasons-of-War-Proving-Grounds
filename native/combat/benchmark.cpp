#include "resolver.hpp"
#include <chrono>
#include <iomanip>
#include <iostream>
#include <sstream>

using namespace oasis::combat;
namespace {
using Clock = std::chrono::steady_clock;

Input read_case() {
    Input input;
    for (auto& side : input.formations) {
        int count;
        if (!(std::cin >> count) || count < 0 || count > 5)
            throw std::runtime_error("Invalid side size");
        for (int i = 0; i < count; ++i) {
            Entry e;
            int gear;
            if (!(std::cin >> e.map_id >> std::quoted(e.name) >> e.arm >> e.sh >> gear)
                || gear < 0 || gear > 3) throw std::runtime_error("Invalid entry");
            e.gear.resize(gear);
            for (auto& item : e.gear)
                if (!(std::cin >> std::quoted(item))) throw std::runtime_error("Missing gear");
            side.push_back(std::move(e));
        }
    }
    return input;
}

template<class Range, class Emit>
void list(const Range& values, Emit emit) {
    std::cout << '[';
    bool first = true;
    for (const auto& value : values) {
        if (!first) std::cout << ',';
        emit(value);
        first = false;
    }
    std::cout << ']';
}

void gear_map(const std::map<int,Gear>& entries) {
    std::cout << '{';
    bool first = true;
    for (auto& [key,items] : entries) {
        if (!first) std::cout << ',';
        first = false;
        std::cout << '"' << key << "\":";
        list(items, [](auto& s){std::cout << std::quoted(s);});
    }
    std::cout << '}';
}

void emit_result(const Result& r) {
    auto number = [](int n){std::cout << n;};
    std::cout << "{\"winner\":" << r.winner << ",\"reason\":" << std::quoted(r.reason)
              << ",\"left\":";
    list(r.left, number);
    std::cout << ",\"water\":";
    list(r.water, number);
    std::cout << ",\"losses\":";
    list(r.losses, number);
    std::cout << ",\"map_survivors\":";
    list(r.map_survivors, [](auto& side){
        list(side, [](const Survivor& u){
            std::cout << "{\"map_id\":" << u.map_id << ",\"gear\":"
                      << std::quoted(u.gear.empty() ? "" : u.gear[0]) << ",\"extra_gear\":";
            Gear extra;
            if (!u.gear.empty()) extra.assign(u.gear.begin()+1, u.gear.end());
            list(extra, [](auto& s){std::cout << std::quoted(s);});
            std::cout << '}';
        });
    });
    std::cout << ",\"defeated_gear\":";
    gear_map(r.defeated_gear);
    std::cout << ",\"discarded\":";
    gear_map(r.discarded);
    std::cout << "}\n";
}
}

int main() {
    std::ios::sync_with_stdio(false);
    std::cin.tie(nullptr);
    int index = 0;
    try {
        int count, repeats;
        if (!(std::cin >> count >> repeats) || count < 1 || count > 100000 ||
            repeats < 1 || repeats > 50) throw std::runtime_error("Bad batch size");
        std::vector<Input> inputs;
        for (; index < count; ++index) inputs.push_back(read_case());
        std::cin >> std::ws;
        if (!std::cin.eof()) throw std::runtime_error("Trailing input");
        // Only the input crosses into this process. Compare all output externally.
        for (index = 0; index < count; ++index) emit_result(resolve(inputs[index]));
        std::cout.flush();
        std::vector<double> times;
        std::uint64_t checksum = 0;
        for (int pass = 0; pass < repeats; ++pass) {
            const auto before = Clock::now();
            for (index = 0; index < count; ++index) {
                auto r = resolve(inputs[index]);
                checksum += 1 + r.winner + r.left[0] + r.left[1] + r.reason.size();
            }
            times.push_back(std::chrono::duration<double, std::micro>(Clock::now()-before).count());
        }
        std::cerr << "{\"checksum\":" << checksum << ",\"samples_usec\":[";
        for (int i = 0; i < repeats; ++i)
            std::cerr << (i ? "," : "") << std::setprecision(12) << times[i];
        std::cerr << "]}\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "Case " << index << ": " << e.what() << '\n';
        return 1;
    }
}
