#pragma once
#include "game.hpp"
#include "supply.hpp"

namespace oasis::map {
// Rules.new(target, seed, true). Godot treats zero as randomize, so decline
// that value for reproducible deals. Game::market stores row then stock.
inline Game deal(std::uint64_t seed, int target = 10) {
    if (!seed) throw std::invalid_argument("seed zero is nondeterministic");
    ai::Pcg rng(seed);
    Game g;
    g.target = target;
    shuffle_supply(g.unit_decks, g.market, {}, rng);
    g.row_size = std::min(4, int(g.market.size()));

    // Catalog.load_cards draws fields after the market, without replacement.
    auto fields = field_order;
    for (int i : {0,1,2}) {
        auto pick = fields.begin() + rng.index(int(fields.size()));
        const auto& name = pick->first;
        g.field_names[i] = name;
        g.vp[i] = pick->second;
        g.spigot[i] = name == "Pipe Spigot";
        g.reservoir[i] = name == "Hidden Reservoir";
        g.river[i] = name == "Namak River";
        fields.erase(pick);
    }
    auto& deck = g.unit_decks[0];
    if (deck.size() < 4) throw std::logic_error("incomplete opening draft");
    g.draft.assign(deck.begin(), deck.begin() + 4);
    deck.erase(deck.begin(), deck.begin() + 4);
    g.rng_state = rng.state;
    return g;
}
}
