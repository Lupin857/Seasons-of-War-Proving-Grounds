#pragma once
#include <array>

namespace oasis::map {

enum Action { Shop, Mobilize, Produce };

inline bool legal_order(int seat, int action, int at, const std::array<bool, 3>& river) {
    if (seat < 0 || seat > 1 || action < Shop || action > Produce || at < 0 || at > 4)
        return false;
    if (at >= 3) return at == 3 + seat && action != Mobilize;
    return action != Shop || !river[at];
}

} // namespace oasis::map
