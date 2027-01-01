#pragma once
#include "actions.hpp"
#include <cstdint>
#include <string_view>
#include <type_traits>

namespace oasis::ai::gd {
// Godot Variant compatibility only. Hash tokens drive AI stream seeds and
// tie order. Always keep full observation bytes for structural equality.
using Word = std::uint32_t;
using Bytes = std::vector<std::uint8_t>;

namespace detail {
constexpr Word seed = 0x07f07c65;
inline Word rotate(Word w, int n) { return (w << n) | (w >> (32-n)); }
inline Word block(Word value) { return rotate(value * 0xcc9e2d51u, 15) * 0x1b873593u; }
inline Word mix(Word h, Word value) {
    return 5u * rotate(h ^ block(value), 13) + 0xe6546b64u;
}
inline Word finish(Word h) {
    h = 0x85ebca6bu * (h ^ (h >> 16));
    h = 0xc2b2ae35u * (h ^ (h >> 13));
    return h ^ (h >> 16);
}
inline Word integer(std::uint64_t n) {
    n = n * 262143 - 1;
    n = (n ^ (n >> 31)) * 21;
    n = (n ^ (n >> 11)) * 65;
    return Word(n ^ (n >> 22));
}
inline Word text(std::string_view bytes) {
    Word hash = 5381;
    for (std::size_t i = 0; i < bytes.size();) {
        auto lead = std::uint8_t(bytes[i++]);
        int extra = lead < 128 ? 0 : lead < 224 ? 1 : lead < 240 ? 2 : 3;
        Word point = extra ? lead & (63u >> extra) : lead;
        for (int j = 0; j < extra; ++j)
            point = (point << 6) | (bytes.at(i++) & 63u);
        hash = hash * 33 + point;
    }
    return hash;
}
}

inline Word hash_bytes(const Bytes& bytes) {
    using namespace detail;
    if (bytes.empty()) return mix(mix(seed,0),0);
    Word h = seed, word = 0;
    int bits = 0;
    for (Word byte : bytes) {
        word |= byte << bits;
        bits += 8;
        if (bits == 32) {
            h = mix(h,word);
            bits = 0;
            word = 0;
        }
    }
    return finish(h ^ block(word) ^ Word(bytes.size()));
}

struct Hash {
    Word value;
    Hash(bool b) : value(b) {}
    template<class I, std::enable_if_t<std::is_integral_v<I>,int> = 0>
    Hash(I i) : value(detail::integer(std::uint64_t(i))) {}
    Hash(const std::string& s) : value(detail::text(s)) {}
    Hash(const char* s) : value(detail::text(s)) {}
    Hash(const Bytes& bytes) : value(hash_bytes(bytes)) {}
    Hash(const Action& action);
    static Hash raw(Word h) { Hash result(false); result.value = h; return result; }
};

struct ArrayHash {
    Word state = detail::mix(detail::seed, 28);
    void add(Hash h) { state = detail::mix(state, h.value); }
    Hash token() const { return Hash::raw(detail::finish(state)); }
};
struct DictionaryHash {
    Word state = detail::mix(detail::seed, 27);
    void add(Hash k, Hash v) { state = detail::mix(detail::mix(state,k.value),v.value); }
    Hash token() const { return Hash::raw(detail::finish(state)); }
};
inline Word hash_array(std::initializer_list<Hash> values) {
    ArrayHash a;
    for (auto h : values) a.add(h);
    return a.token().value;
}
inline Hash array(std::initializer_list<Hash> values) { return Hash::raw(hash_array(values)); }
template<class I> inline Hash sequence(I first, I last) {
    ArrayHash a;
    for (; first != last; ++first) a.add(*first);
    return a.token();
}
inline const char* order_name(int action) {
    constexpr std::array<const char*,3> names{"Shop", "Mobilize", "Produce"};
    return names.at(action);
}
inline Hash::Hash(const Action& action) {
    const auto& k = action.kind;
    if (k == "pass" || k == "skip") value = hash_array({k});
    else if (k == "plan") value = hash_array({k, order_name(action.a), action.b});
    else if (k == "sell_support") value = hash_array({k, action.a, action.title});
    else if (k == "buy" || k == "shift") value = hash_array({k, action.a, action.b});
    else if (k == "move") {
        auto ids = sequence(action.ids.begin(), action.ids.end());
        value = action.keep.empty() ? hash_array({k,ids}) :
            hash_array({k,ids,sequence(action.keep.begin(), action.keep.end())});
    } else value = hash_array({k,action.a});
}
inline Hash formation_action(const std::vector<combat::Entry>& line) {
    ArrayHash deck;
    for (const auto& u : line) {
        DictionaryHash d;
        d.add("name", u.name);
        d.add("map_id", u.map_id);
        d.add("arm", u.arm);
        d.add("sh", u.sh);
        if (!u.gear.empty()) {
            d.add("gear", u.gear.front());
            d.add("extra_gear", sequence(u.gear.begin()+1,u.gear.end()));
        }
        deck.add(d.token());
    }
    return array({"formation",deck.token()});
}
}
