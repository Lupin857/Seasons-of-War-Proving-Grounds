#pragma once
#include "map_catalog.hpp"
#include "order.hpp"
#include "sightings.hpp"
#include "../combat/resolver.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace oasis::map {

enum Phase { Draft, Planning, Resolve, ShopVisit, Move, Score, ProduceMove, Formation, Battle };
enum class Removal { Discard, Overflow, Battle, Sale };

inline const char* seat_label(int seat) { return seat == 0 ? "You" : "Rival"; }

inline std::size_t gear_capacity(const std::string& name) {
    return name == "Master Swordsman" ? 3u : 1u;
}

enum class EditReason {
    Ok = 0, Unavailable = 1, Full = 2, TokenOnBlade = 3, BladeOnTokens = 4, Invalid = 5
};

inline bool contains_int(const std::vector<int>& values, int value) {
    return std::find(values.begin(), values.end(), value) != values.end();
}

inline void add_place(std::vector<int>& places, int place) {
    if (!contains_int(places, place)) places.push_back(place);
}

struct Unit {
    int id, at;
    std::string name;
    std::vector<std::string> gear{};
    // Gear.assign writes extra_gear even with no items. Preserve that
    // distinction for the Godot observation serializer only.
    bool extra_gear_present = false;
};

struct Bonus {
    int arm = 0, sh = 0;
};

struct RoundPoint {
    int at, seat, points;
};

struct Encounter {
    int at = -1, attacker = -1, attack_size = 0;
    std::array<std::vector<Unit>, 2> armies;
    std::array<Bonus, 2> bonuses;
};

struct Order {
    int seat = -1, action = -1, at = -1;
    int pack_origin = -1, pack_home = -1, pack_limit = 5;
    bool action_first = false; // Draft and Pack continuation dictionary order.
};

struct EffectRecord {
    std::string trigger;
    int seat;
    std::string source, type;
    int amount;
};

// Authoritative state, including private faces and order identities. Never
// hand a Game to a policy as its observation. Fixtures supply the dealt draft,
// field flags, ordered market (public row followed by hidden stock) and
// unit decks after the four draft cards were dealt, top card first.
struct Game {
    Phase phase = Draft;
    int round_number = 0, first = 0, active = 0, winner = -1;
    int target = 10;
    std::uint64_t rng_state = 0;
    std::array<std::string, 3> field_names{};
    std::array<std::vector<Sighting>, 2> sightings;
    Encounter battle;
    combat::Result result;
    std::array<int, 2> scores{}, water{2, 2};
    std::vector<RoundPoint> round_points;
    std::array<int, 3> vp{1, 1, 1};
    std::array<bool, 3> reservoir{}, river{}, spigot{};
    std::vector<std::string> draft, market;
    std::array<std::vector<std::string>, 3> unit_decks;
    std::vector<std::string> hand;
    int draws = 0;
    std::array<std::vector<Unit>, 2> units, recover;
    std::array<std::vector<std::string>, 2> support, gear, discard, seen_gear;
    std::array<int, 2> arm{}, sh{};
    int next_id = 0;
    std::vector<EffectRecord> effect_log;
    std::array<std::array<int, 3>, 2> orders{}, unrevealed_orders{};
    std::array<std::vector<Order>, 5> stacks;
    Order order;
    bool fallback = false;
    int unit_buys = 0, market_buys = 0;

    int row_size = 4, fence_count = 0, workshop_buys = 0, produce_moves = 0;
    int deployment = -1, pack_from = -1, pack_to = -1;
    bool workshop = false;
    std::vector<int> deployment_options;
    std::string offer_source;
    std::vector<std::string> fence_offers, pending_offers;

    bool pick_draft(int seat, int index);
    bool deploy_pipewalker(int at);
    bool skip_fence();
    bool ready() const;
    std::vector<std::string> shop_offers() const;
    int shop_price(const std::string& name) const;
    bool allows(int index) const;
    bool can_start_purchase(int seat, int index) const;
    bool buy(int index, int replace_id = -1, std::string* note = nullptr);
    bool sales_open() const;
    int sale_cost(int id) const;
    bool sell(int id, int deck_cost = -1, std::string* note = nullptr);
    bool can_sell_support(int index, const std::string& title) const;
    bool sell_support(int index, std::string title, std::string* note = nullptr);
    bool can_reorder_supports(int seat) const;
    bool reorder_support(int seat, int from, int to);
    bool can_produce_shift(int id, int destination) const;
    bool produce_shift(int id, int destination);
    void remember_move(int seat, const std::vector<int>& places, bool token = false);
    void forget(int seat, const std::vector<int>& places, bool token = false);
    void reveal_tokens(int seat, const std::vector<int>& origins, const std::vector<Unit>& survivors);
    void reveal_faces(int seat, const std::vector<int>& origins, const std::vector<Unit>& army);
    void remove_unit(int seat, int id, Removal reason);
    int strength(const Unit& unit) const;
    std::vector<Unit> strongest(std::vector<Unit> pool, int limit = 5) const;
    std::vector<Unit> origins(int seat, int destination) const;
    bool can_stage_move(int seat, int destination, const std::vector<int>& ids) const;
    std::vector<Unit> recovering(int seat) const;
    Bonus battle_bonuses(int seat) const;
    void prepare_armies();
    bool can_form(int seat, const std::vector<combat::Entry>& line) const;
    EditReason edit_formation(std::vector<combat::Entry>& line, int source, int target, int item) const;
    bool enter_battle(const combat::Input& input, combat::Playback* frames = nullptr);
    bool finish_battle();

    int control(int at) const {
        if (at < 0 || at > 4) return -1;
        if (at >= 3) return at - 3;
        for (int seat = 0; seat < 2; ++seat)
            for (const auto& unit : units[seat])
                if (unit.at == at) return seat;
        return -1;
    }

    bool can_place_order(int seat, int action, int at) const {
        return phase == Planning && seat == active && legal_order(seat, action, at, river) &&
               orders[seat][action] > 0;
    }

    bool place_order(int seat, int action, int at) {
        if (!can_place_order(seat, action, at)) return false;
        stacks[at].push_back({seat, action, at});
        --orders[seat][action];
        active = 1 - active;
        int placed = 0;
        for (const auto& stack : stacks) placed += int(stack.size());
        if (placed == 8) {
            phase = Resolve;
            active = first;
            skip_blocked();
        }
        return true;
    }

    std::vector<int> exposed(int seat) const {
        std::vector<int> places;
        if (seat < 0 || seat > 1) return places;
        for (int at = 0; at < int(stacks.size()); ++at)
            if (!stacks[at].empty() && stacks[at].back().seat == seat) places.push_back(at);
        return places;
    }

    bool reveal(int at, std::string* note = nullptr) {
        if (phase != Resolve || at < 0 || at > 4 || stacks[at].empty() ||
            stacks[at].back().seat != active) return false;
        order = stacks[at].back();
        stacks[at].pop_back();
        --unrevealed_orders[active][order.action];
        if (order.action == Produce) {
            produce(note);
        } else if (order.action == Shop) {
            fallback = at < 3 && control(at) != active;
            if (note) *note = fallback ? "Forward Shop lost. One buy at base." : "";
            if (fallback) order.at = 3 + active;
            unit_buys = fallback ? 1 : 2;
            market_buys = 1;
            phase = ShopVisit;
            fence_count = int(std::count(support[active].begin(), support[active].end(), "The Fence"));
            if (ready()) reveal_fence();
        } else {
            if (note) note->clear();
            phase = Move;
        }
        return true;
    }

    bool can_draw(int cost) const {
        if (phase != ShopVisit || draws >= 2 || cost < 1 || cost > 3) return false;
        const auto remaining = unit_decks[cost - 1].size();
        if (remaining != 1) return remaining >= 2;
        // A single is legal only once no deck can supply a pair.
        for (const auto& deck : unit_decks)
            if (deck.size() >= 2) return false;
        return true;
    }

    bool draw_pair(int cost) {
        if (!can_draw(cost)) return false;
        auto& deck = unit_decks[cost - 1];
        const int count = deck.size() >= 2 ? 2 : 1;
        for (int i = 0; i < count; ++i) {
            hand.push_back(std::move(deck[i]));
        }
        deck.erase(deck.begin(), deck.begin() + count);
        ++draws;
        if (ready()) reveal_fence();
        return true;
    }

    static bool adjacent(int from, int to) {
        if (from >= 3) return to == 0 || to == 2;
        if (to >= 3) return from == 0 || from == 2;
        return from == to + 1 || to == from + 1;
    }

    bool move(const std::vector<int>& ids, const std::vector<int>& keep = {}, std::string* note = nullptr);

    bool finish_order() {
        if (phase != Move && phase != ShopVisit && phase != ProduceMove) return false;
        if (phase == ShopVisit && order.action == -1) return false;
        complete();
        return true;
    }

    int first_chooser() const {
        if (phase != Score || winner >= 0 || scores[0] == scores[1]) return -1;
        return scores[0] < scores[1] ? 0 : 1;
    }

    int automatic_starter() const {
        if (phase != Score || winner >= 0 || scores[0] != scores[1]) return -1;
        return 1 - first;
    }

    bool next_round(int chooser = -1, int starter = -1, const std::vector<int>& keep = {});

private:
    std::vector<Unit> staged_army(int seat, int destination, const std::vector<int>& ids) const;
    bool formation_cost(int seat, const std::vector<combat::Entry>& line,
                        combat::Gear& pool, int& might, int& shields,
                        std::array<bool,2>* spare_tokens = nullptr) const;
    Sighting merge_sightings(int seat, const std::vector<int>& places, bool token);
    void retain(int seat, Sighting bag);
    void resume_draft();
    void recruit(const std::string& name);
    void on_purchase(const std::string& name);
    void bottom(std::vector<std::string>& names);
    void reveal_fence();
    void finish_fence();
    void close_shop();
    int visible_row() const { return std::min(row_size, int(market.size())); }
    const std::string& offer_at(int index) const;
    void take(int index);
    void resolve_card(const std::string& name, const std::string& trigger);
    void resolve_supports(const std::string& trigger, int exclude = -1);
    int base_production() const;
    void produce(std::string* note);

    void begin_round() {
        ++round_number;
        active = first;
        phase = Planning;
        for (auto& pool : orders) pool.fill(2);
        unrevealed_orders = orders;
    }

    void complete() {
        if (order.pack_home >= 0 && produce_moves > 2) {
            produce_moves -= 2;
            order = {active, Produce, order.pack_home};
            order.action_first = true;
            pack_from = pack_to = -1;
            phase = ProduceMove;
            return;
        }
        if (phase == ShopVisit) {
            close_shop();
            if (produce_moves > 0) {
                phase = ProduceMove;
                return;
            }
        }
        workshop_buys = produce_moves = 0;
        phase = Resolve;
        order = {};
        active = 1 - active;
        skip_blocked();
    }

    void skip_blocked() {
        bool opponent_exposed = false;
        for (const auto& stack : stacks) {
            if (stack.empty()) continue;
            if (stack.back().seat == active) return;
            opponent_exposed = true;
        }
        active = 1 - active;
        if (!opponent_exposed) score_round();
    }

    void score_round() {
        if (int(market.size()) > row_size)
            std::rotate(market.begin(), market.begin() + row_size, market.end());
        row_size = std::min(4, int(market.size()));
        round_points.clear();
        round_points.reserve(3);
        for (int i = 0; i < 3; ++i) {
            int seat = control(i);
            round_points.push_back({i, seat, seat < 0 ? 0 : vp[i]});
            if (seat < 0) continue;
            scores[seat] += vp[i];
            if (reservoir[i]) ++water[seat];
        }
        if (scores[0] != scores[1] && std::max(scores[0], scores[1]) >= target)
            winner = scores[0] > scores[1] ? 0 : 1;
        phase = Score;
    }
};

} // namespace oasis::map

#include "shop.hpp"
#include "battle_memory.hpp"
#include "movement.hpp"
#include "battle.hpp"
