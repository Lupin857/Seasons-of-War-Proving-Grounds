#pragma once
#include "map_catalog.hpp"
#include "../ai/pcg.hpp"
#include <array>

namespace oasis::map {
// Market.setup before drawing its row. The sampler subtracts known copies
// before this shuffle. A fresh game passes empty counts.
inline void shuffle_supply(std::array<std::vector<std::string>, 3>& decks,
                           std::vector<std::string>& stock,
                           const std::map<std::string, int>& known, ai::Pcg& rng) {
    for (auto& deck : decks) deck.clear();
    stock.clear();
    for (const auto& name : card_order) {
        const auto& card = cards.at(name);
        const auto found = known.find(name);
        int copies = card.copies - (found == known.end() ? 0 : found->second);
        if (copies <= 0 || name == "Moisture Harvester") continue;
        if (card.kind == "unit") {
            auto& deck = decks.at(card.cost - 1);
            deck.insert(deck.end(), copies, name);
        } else if (card.kind == "support" || card.kind == "gear") {
            stock.insert(stock.end(), copies, name);
        }
    }
    for (auto& deck : decks) rng.shuffle(deck);
    rng.shuffle(stock);
}
}
