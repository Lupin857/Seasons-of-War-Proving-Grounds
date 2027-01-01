#include "keys.hpp"
#include "position.hpp"
#include "../map/transcript.hpp"

static void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

// Deliberately poison every secret, preserving all publicly visible counts.
static Game changed_secrets(Game g, int viewer) {
    int rival = 1-viewer;
    for (auto& deck : g.unit_decks) std::reverse(deck.begin(), deck.end());
    std::reverse(g.market.begin() + g.row_size, g.market.end());
    g.rng_state ^= 0xFEDCBA9876543210ULL;
    for (auto& stack : g.stacks) for (auto& order : stack)
        if (order.seat == rival) order.action = (order.action + 1) % 3;
    g.orders[rival].fill(-1);
    for (auto zone : {&g.units[rival], &g.recover[rival]}) for (auto& unit : *zone) {
        if (unit.name != "Drifter") unit.name = "<unseen>";
        unit.gear = {"<unseen>"};
    }
    g.gear[rival].assign(g.gear[rival].size(), "<unseen>");
    g.discard[rival].push_back("<unseen>");
    if (g.active != viewer) {
        g.hand = g.fence_offers = g.pending_offers = {"<unseen>"};
        g.deployment = 9001; g.deployment_options = {99};
        g.offer_source = "<unseen>";
    }
    return g;
}

int main(int argc, char** argv) {
    int games = 0, worlds = 0, inactive = 0;
    std::array<int, 9> phases{};
    try {
        check(argc == 2, "expected positions.trace");
        std::ifstream in(argv[1]);
        in.exceptions(std::ios::failbit | std::ios::badbit);
        Game g;
        bool open = false;
        for (;;) {
            std::string tag;
            in >> tag;
            if (tag == "END") break;
            if (tag == "G") {
                check(!open, "unfinished game");
                std::uint64_t key;
                in >> key;
                g = deal(key);
                open = true;
                ++games;
                continue;
            }
            check(open, "missing game");
            if (tag == "E") { open = false; continue; }
            if (tag == "C") {
                Command cmd;
                bool expected;
                in >> cmd.op >> cmd.a >> cmd.b >> cmd.c >> expected;
                check(cmd.apply(g) == expected, "command");
                continue;
            }
            check(tag == "W", "unexpected record");
            int viewer, length;
            std::uint64_t seed;
            std::int64_t rng;
            in >> viewer >> seed >> rng >> length;
            check(length > 0 && length < 8192, "size");
            Vec expected(length);
            for (int& value : expected) in >> value;
            check(viewer == (g.phase == Score ? g.first_chooser() : g.active), "viewer");
            struct Key { int length; std::uint32_t hash; std::string hex; };
            Key tree, probe;
            for (auto key : {&tree,&probe}) in >> key->length >> key->hash >> key->hex;
            auto compare = [](const Key& key, const oasis::ai::gd::Bytes& bytes, const char* name) {
                if (key.hex != "-") {
                    const char* digits = "0123456789abcdef";
                    std::string hex;
                    for (int b : bytes) { hex += digits[b>>4]; hex += digits[b&15]; }
                    auto diff = std::mismatch(hex.begin(),hex.end(),key.hex.begin(),key.hex.end());
                    if (hex != key.hex) {
                        std::cerr << name << " first differing byte " << (diff.first-hex.begin())/2 << "\n";
                        throw std::runtime_error("serialized bytes");
                    }
                }
                check(int(bytes.size()) == key.length && oasis::ai::gd::hash_bytes(bytes) == key.hash, name);
            };
            for (bool twin : {false,true}) {
                auto projection = twin ? oasis::ai::observe(changed_secrets(g, viewer), viewer)
                                       : oasis::ai::observe(g, viewer);
                auto sampled = oasis::ai::sample_game(projection, seed);
                check(sampled.rng_state == std::uint64_t(rng), "RNG");
                check(sampled.field_names == g.field_names && sampled.target == g.target, "game setup");
                auto menu = oasis::ai::choices(sampled,true);
                compare(tree, oasis::ai::gd::tree_key(sampled,viewer,menu),"tree key");
                compare(probe, oasis::ai::gd::world_key(sampled),"world key");
                auto actual = snapshot(sampled, card_order);
                if (actual != expected) {
                    auto diff = std::mismatch(actual.begin(), actual.end(), expected.begin(), expected.end());
                    std::cerr << "twin=" << twin << " field=" << diff.first - actual.begin();
                    if (diff.first != actual.end()) std::cerr << " actual=" << *diff.first;
                    if (diff.second != expected.end()) std::cerr << " expected=" << *diff.second;
                    std::cerr << "\n";
                    throw std::runtime_error("sampled game");
                }
            }
            ++worlds;
            ++phases.at(g.phase);
            inactive += g.active != viewer;
        }
        int expected;
        in >> expected >> std::ws;
        check(!open && in.eof() && games == 48 && worlds == expected &&
              phases[Planning] && phases[ShopVisit] && inactive, "incomplete transcript");
        std::cout << "PASS " << games << " seeded runs, " << worlds << " sampled worlds and twins, "
                  << phases[Planning] << " planning, " << phases[ShopVisit] << " Shop, "
                  << phases[Score] << " score (" << inactive << " inactive)\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL game " << games << " world " << worlds+1 << ": " << e.what() << "\n";
        return 1;
    }
}
