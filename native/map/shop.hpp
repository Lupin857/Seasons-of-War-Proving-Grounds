#pragma once

#include "game.hpp"
#include <stdexcept>

namespace oasis::map {

inline bool Game::pick_draft(int seat, int index) {
    if (phase != Draft || seat != active || index < 0 || index >= int(draft.size()))
        return false;
    const auto name = draft[index];
    auto card = cards.find(name);
    if (card == cards.end() || card->second.kind != "unit" || card->second.cost != 1)
        return false;
    draft.erase(draft.begin() + index);
    order = {seat, -1, 3 + seat};
    order.action_first = true;
    phase = ShopVisit;
    draws = 2;
    recruit(name);
    on_purchase(name);
    resume_draft();
    return true;
}

inline void Game::resume_draft() {
    if (order.action != -1 || deployment >= 0 || !fence_offers.empty()) return;
    close_shop();
    order = {};
    phase = Draft;
    active = 1 - active;
    if (draft.empty()) begin_round();
}

inline void Game::recruit(const std::string& name) {
    units[active].push_back({++next_id, order.at, name});
    if (name != "Pipewalker") return;
    for (int i = 0; i < 3; ++i)
        if (control(i) < 0 && !river[i]) deployment_options.push_back(i);
    if (!deployment_options.empty()) deployment = next_id;
}

inline bool Game::deploy_pipewalker(int at) {
    if (phase != ShopVisit || deployment < 0) return false;
    if (at != -1) {
        if (std::find(deployment_options.begin(), deployment_options.end(), at) ==
            deployment_options.end() || control(at) >= 0) return false;
        for (auto& u : units[active])
            if (u.id == deployment) u.at = at;
    }
    deployment_options.clear();
    deployment = -1;
    resume_draft();
    return true;
}

inline bool Game::ready() const {
    return draws >= 2 || std::all_of(unit_decks.begin(), unit_decks.end(),
                                      [](const auto& d) { return d.empty(); });
}

inline void Game::bottom(std::vector<std::string>& names) {
    for (auto& name : names) {
        const auto& card = cards.at(name);
        auto& deck = card.kind == "unit" ? unit_decks.at(card.cost - 1) : market;
        deck.push_back(std::move(name));
    }
    names.clear();
}

inline void Game::close_shop() {
    deployment = -1;
    deployment_options.clear();
    offer_source.clear();
    pending_offers.clear();
    fence_count = 0;
    bottom(fence_offers);
    bottom(hand);
    draws = unit_buys = market_buys = 0;
    workshop = fallback = false;
    row_size = std::min(4, int(market.size()));
}

// Keep the public row intact. Only the suffix of market is hidden stock,
// even while purchases have left the row smaller than its usual four cards.
inline void Game::reveal_fence() {
    while (fence_offers.empty() && (!pending_offers.empty() || fence_count > 0)) {
        if (!pending_offers.empty()) {
            offer_source = pending_offers.front();
            pending_offers.erase(pending_offers.begin());
        } else {
            --fence_count;
            offer_source = "The Fence";
        }
        auto stock = market.begin() + visible_row();
        if (offer_source == "Scrap Dealer") {
            auto found = std::find_if(stock, market.end(), [](const auto& name) {
                return cards.at(name).kind == "gear";
            });
            if (found != market.end()) {
                std::rotate(stock, found, market.end());
                fence_offers.push_back(std::move(*stock));
                market.erase(stock);
            }
            continue;
        }
        for (auto& deck : unit_decks) {
            if (deck.empty()) continue;
            fence_offers.push_back(std::move(deck.front()));
            deck.erase(deck.begin());
        }
        if (offer_source == "The Fence" && stock != market.end()) {
            fence_offers.push_back(std::move(*stock));
            market.erase(stock);
        }
    }
}

inline void Game::finish_fence() {
    offer_source.clear();
    bottom(fence_offers);
    reveal_fence();
}

inline bool Game::skip_fence() {
    if (phase != ShopVisit || fence_offers.empty()) return false;
    finish_fence();
    resume_draft();
    return true;
}

inline std::vector<std::string> Game::shop_offers() const {
    if (phase != ShopVisit) return {};
    if (!fence_offers.empty()) return fence_offers;
    auto offers = hand;
    offers.insert(offers.end(), market.begin(), market.begin() + visible_row());
    offers.emplace_back("Moisture Harvester");
    return offers;
}

inline int Game::shop_price(const std::string& name) const {
    if (!fence_offers.empty() && offer_source == "Scrap Dealer") return 0;
    const int discount = !fence_offers.empty() && offer_source == "The Fence";
    return std::max(0, cards.at(name).cost - discount);
}

inline const std::string& Game::offer_at(int index) const {
    static const std::string harvester = "Moisture Harvester";
    if (!fence_offers.empty()) return fence_offers[index];
    const int slot = index - int(hand.size());
    if (slot < 0) return hand[index];
    return slot == visible_row() ? harvester : market[slot];
}

inline bool Game::allows(int index) const {
    if (index < 0 || !ready()) return false;
    if (!fence_offers.empty()) return index < int(fence_offers.size());
    const int slot = index - int(hand.size());
    return slot < 0 ? unit_buys > 0 : market_buys > 0 && slot <= visible_row();
}

inline bool Game::can_start_purchase(int seat, int index) const {
    return phase == ShopVisit && seat == active && deployment < 0 && allows(index) &&
           water[seat] >= shop_price(offer_at(index));
}

inline void Game::take(int index) {
    if (!fence_offers.empty()) {
        fence_offers.erase(fence_offers.begin() + index);
        finish_fence();
        return;
    }
    const int slot = index - int(hand.size());
    if (slot < 0) {
        hand.erase(hand.begin() + index);
        --unit_buys;
    } else {
        if (slot < visible_row()) {
            market.erase(market.begin() + slot);
            --row_size;
        }
        --market_buys;
    }
    if (fallback) unit_buys = market_buys = 0;
}

inline bool Game::buy(int index, int replace_id, std::string* note) {
    if (!can_start_purchase(active, index)) return false;
    const auto name = offer_at(index);
    const auto& card = cards.at(name);
    const int price = shop_price(name);
    // Godot starts CARD_BOUGHT before replacement validation.
    effect_log.clear();
    auto& row = support[active];
    if (card.kind == "unit") {
        auto& roster = units[active];
        if (std::count_if(roster.begin(), roster.end(),
                          [&](const Unit& u) { return u.at == order.at; }) >= 5) {
            auto old = std::find_if(roster.begin(), roster.end(), [&](const Unit& u) {
                return u.at == order.at && u.id == replace_id;
            });
            if (old == roster.end()) return false;
            forget(active, {order.at}, old->name == "Drifter");
            remove_unit(active, replace_id, Removal::Discard);
        }
        recruit(name);
    } else if (card.kind == "support") {
        if (row.size() >= 5) {
            if (replace_id < 0 || replace_id >= int(row.size())) return false;
            discard[active].push_back(row[replace_id]);
            row.erase(row.begin() + replace_id);
        }
        row.push_back(name);
    } else if (card.kind == "gear") {
        gear[active].push_back(name);
        const int slot = index - int(hand.size());
        if (fence_offers.empty() && slot >= 0 && slot < row_size)
            seen_gear[active].push_back(name);
    } else return false;
    water[active] -= price;
    take(index);
    on_purchase(name);
    if (note) *note = seat_label(active) + std::string(" bought ") + name + ".";
    resume_draft();
    return true;
}

inline bool Game::sales_open() const {
    return phase == ShopVisit && deployment < 0 && !workshop && fence_offers.empty();
}

inline bool Game::can_sell_support(int index, const std::string& title) const {
    const auto& row = support[active];
    return sales_open() && index >= 0 && index < int(row.size()) && row[index] == title;
}

inline bool Game::sell_support(int index, std::string title, std::string* note) {
    if (!can_sell_support(index, title)) return false;
    auto& row = support[active];
    row.erase(row.begin() + index);
    if (title != "Moisture Harvester") market.push_back(title);
    ++water[active];
    if (note) *note = "Sold " + title + " for 1 water.";
    return true;
}

inline int Game::sale_cost(int id) const {
    if (!sales_open()) return 0;
    for (auto* roster : {&units[active], &recover[active]})
        for (const auto& u : *roster)
            if (u.id == id && (roster == &recover[active] || u.at == 3 + active)) {
                const int cost = cards.at(u.name).cost;
                return cost >= 1 && cost <= 3 ? cost : 0;
            }
    return 0;
}

inline bool Game::sell(int id, int deck_cost, std::string* note) {
    const int cost = sale_cost(id);
    if (!cost || (deck_cost != -1 && cost != deck_cost)) return false;
    for (auto* roster : {&units[active], &recover[active]}) {
        auto old = std::find_if(roster->begin(), roster->end(),
                                [&](const Unit& u) { return u.id == id; });
        if (old == roster->end()) continue;
        forget(active, {roster == &recover[active] ? -1 : old->at});
        unit_decks[cost - 1].push_back(old->name);
        remove_unit(active, id, Removal::Sale);
        const int before = water[active];
        ++water[active];
        resolve_supports("UNIT_SOLD");
        if (note) *note = "Sold " + unit_decks[cost - 1].back() + " for " +
                          std::to_string(water[active] - before) + " water.";
        return true;
    }
    return false;
}

inline bool Game::can_reorder_supports(int seat) const {
    return seat >= 0 && seat < 2 && seat == active &&
           (phase == Planning || phase == Resolve || phase == ShopVisit) && support[seat].size() > 1;
}

inline bool Game::reorder_support(int seat, int from, int to) {
    if (!can_reorder_supports(seat)) return false;
    auto& row = support[active];
    if (from < 0 || to < 0 || from == to || std::max(from, to) >= int(row.size()))
        return false;
    auto name = row[from];
    row.erase(row.begin() + from);
    row.insert(row.begin() + to, name);
    return true;
}

inline void Game::resolve_card(const std::string& name, const std::string& trigger) {
    for (const auto& ability : cards.at(name).abilities) {
        if (ability.trigger != trigger) continue;
        for (const auto& effect : ability.effects) {
            const auto& type = effect.type;
            const int amount = effect.amount;
            if (type == "GAIN_WATER") water[active] += amount;
            else if (type == "GAIN_MIGHT") arm[active] += amount;
            else if (type == "GAIN_SHIELD") sh[active] += amount;
            else if (type == "WORKSHOP_BUY") workshop_buys += amount;
            else if (type == "GRANT_MOVE") produce_moves += amount;
            else throw std::logic_error("Unsupported Map effect: " + type);
            if (amount > 0) effect_log.push_back({trigger, active, name, type, amount});
        }
    }
}

inline void Game::resolve_supports(const std::string& trigger, int exclude) {
    effect_log.clear();
    const auto& row = support[active];
    for (int i = 0; i < int(row.size()); ++i)
        if (i != exclude) resolve_card(row[i], trigger);
}

inline int Game::base_production() const {
    int value = 1;
    for (int i = 0; i < 3; ++i)
        if (spigot[i] && control(i) == active) ++value;
    return value;
}

inline void Game::on_purchase(const std::string& name) {
    const auto& card = cards.at(name);
    resolve_supports("CARD_BOUGHT", card.kind == "support" ? int(support[active].size()) - 1 : -1);
    if (name == "Recruiter" || name == "Scrap Dealer") {
        pending_offers.push_back(name);
        reveal_fence();
    } else if (name == "Dew Collector") {
        water[active] += base_production();
        for (const auto& title : support[active])
            for (const auto& ability : cards.at(title).abilities)
                if (ability.trigger == "PRODUCE")
                    for (const auto& effect : ability.effects)
                        if (effect.type == "GAIN_WATER") water[active] += effect.amount;
    }
    if (card.kind == "unit") resolve_supports("UNIT_BOUGHT");
}

inline void Game::produce(std::string* note) {
    const int before = water[active];
    workshop_buys = produce_moves = 0;
    pack_from = pack_to = -1;
    water[active] += base_production();
    resolve_supports("PRODUCE");
    for (const auto& u : units[active]) resolve_card(u.name, "PRODUCE");
    // Round scoring may grant extra water after this order completes.
    if (note) *note = std::string(seat_label(active)) + " produced " +
                      std::to_string(water[active] - before) + " water.";
    if (workshop_buys > 0) {
        phase = ShopVisit;
        workshop = true;
        fallback = false;
        draws = 2;
        unit_buys = 0;
        market_buys = workshop_buys;
    } else if (produce_moves > 0) phase = ProduceMove;
    else complete();
}

inline bool Game::can_produce_shift(int id, int destination) const {
    if (phase != ProduceMove || produce_moves <= 0 || destination < 0 ||
        destination >= 5 || destination == 4 - active) return false;
    const auto& roster = units[active];
    if (std::count_if(roster.begin(), roster.end(),
                      [&](const Unit& u) { return u.at == destination; }) >= 5) return false;
    for (const auto& u : roster) {
        if (u.id != id || u.at == destination) continue;
        return adjacent(u.at, destination) &&
               (pack_from < 0 || (u.at == pack_from && destination == pack_to));
    }
    return false;
}

inline bool Game::produce_shift(int id, int destination) {
    if (!can_produce_shift(id, destination)) return false;
    for (auto& u : units[active]) {
        if (u.id != id) continue;
        if (control(destination) == 1 - active) {
            order.pack_home = order.at;
            order.at = destination;
            order.pack_origin = u.at;
            order.pack_limit = pack_from < 0 ? 2 : 1;
            phase = Move;
            return true;
        }
        pack_from = u.at;
        pack_to = destination;
        u.at = destination;
        remember_move(active, {pack_from, destination}, u.name == "Drifter");
        --produce_moves;
        if (produce_moves % 2 == 0) pack_from = pack_to = -1;
        if (produce_moves == 0) complete();
        return true;
    }
    return false;
}

} // namespace oasis::map
