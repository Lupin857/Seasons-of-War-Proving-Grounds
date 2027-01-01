#pragma once
#include <algorithm>
#include <cstdint>
#include <cmath>
#include <stdexcept>
#include <vector>

namespace oasis::ai {
// Godot RandomPCG's default stream. Explicit seeds only for reproducible work.
struct Pcg {
    std::uint64_t state = 0;
    explicit Pcg(std::uint64_t seed) {
        next();
        state += seed;
        next();
    }
    std::uint32_t next() {
        auto old = state;
        state = old * 6364136223846793005ULL + (1442695040888963407ULL * 2 + 1);
        auto bits = std::uint32_t(((old >> 18) ^ old) >> 27);
        auto shift = unsigned(old >> 59);
        return (bits >> shift) | (bits << ((32 - shift) & 31));
    }
    float randf() {
        // Godot uses a separate word for the exponent and mantissa.
        auto exponent = next();
        if (!exponent) return 0;
        int shift = -32;
        while (!(exponent & 0x80000000u)) {
            exponent <<= 1;
            --shift;
        }
        return std::ldexp(float(next() | 0x80000001u), shift);
    }
    int index(int count) {
        if (count <= 0) throw std::invalid_argument("empty draw");
        if (count == 1) return 0;
        auto bound = std::uint32_t(count);
        auto threshold = (0u - bound) % bound;
        for (;;) {
            auto value = next();
            if (value >= threshold) return int(value % bound);
        }
    }
    template<class T> void shuffle(std::vector<T>& items) {
        for (int n = int(items.size()); n > 1; --n)
            std::swap(items[n-1], items[index(n)]);
    }
};
}
