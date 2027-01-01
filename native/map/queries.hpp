#pragma once
#include "../ai/keys.hpp"

namespace oasis::map {

// Trusted local adapter only. In particular shop_offers can include the
// active seat's private hand. No command execution or sampling here.
inline void write_query(ai::gd::detail::Writer& w, const Game& g, int kind, int a,
                        int b, int c, const std::vector<int>& ids) {
    const auto card = [](int i) { return i >= 0 && i < int(card_order.size()); };
    switch (kind) {
        case 0: return w.put(g.can_reorder_supports(a));
        case 1: return w.list(g.shop_offers());
        case 2: return w.put(card(a) ? g.shop_price(card_order[a]) : -1);
        case 3: return w.put(g.can_start_purchase(a,b));
        case 4: return w.put(g.sale_cost(a));
        case 5: return w.put(card(b) && g.can_sell_support(a,card_order[b]));
        case 6: // Movement origins
        case 15: { // Recovery roster, including units already at base
            if (a < 0 || a > 1) return w.array_size(0);
            const auto units = kind == 6 ? g.origins(a,b) : g.recovering(a);
            w.array_size(units.size());
            for (const auto& u : units) w.put(u.id);
            return;
        }
        case 7: return w.put(g.can_stage_move(a,b,ids));
        case 8: return w.put(g.can_produce_shift(a,b));
        case 9: {
            const auto bonus = g.battle_bonuses(a);
            w.dictionary(2);
            return w.fields("arm",bonus.arm,"sh",bonus.sh);
        }
        case 10: return w.put(g.can_place_order(a,b,c));
        case 11: return w.list(g.exposed(a));
        case 12: return w.put(g.first_chooser());
        case 13: return w.put(g.automatic_starter());
        case 14: return w.put(g.control(a));
        default: return w.word(0); // Variant NIL
    }
}

} // namespace oasis::map
