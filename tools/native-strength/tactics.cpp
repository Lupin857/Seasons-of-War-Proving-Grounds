#include "../../native/map/deal.hpp"
#include "../../native/ai/challenger.hpp"
#include <iostream>

using namespace oasis;
using map::Game;

static void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

static void take(ai::Names& pool, const std::string& name) {
    auto it = std::find(pool.begin(), pool.end(), name);
    check(it != pool.end(), "fixture supply exhausted");
    pool.erase(it);
}

// Rules.new(10,47,false) with slot zero set by the test, no opening draft.
static Game fixture(bool spigot = false) {
    Game g;
    ai::Pcg rng(47);
    map::shuffle_supply(g.unit_decks, g.market, {}, rng);
    g.rng_state = rng.state;
    g.field_names = {spigot ? "Pipe Spigot" : "The Great Crossing", "The Ribs", "Namak River"};
    g.river[2] = true;
    g.spigot[0] = spigot;
    g.phase = map::Planning;
    g.round_number = 1;
    g.scores = {9,9};
    for (int s : {0,1}) {
        g.orders[s].fill(2);
        for (int i = 0; i < 2; ++i) g.units[s].push_back({++g.next_id, 3+s, "Drifter"});
    }
    g.unrevealed_orders = g.orders;
    return g;
}

// godot/tests/map_ai_denial_test.gd. Change only the buried permutation.
static Game denial(int seat, bool swap, bool planning) {
    Game g = fixture();
    int rival = 1-seat;
    g.first = g.active = rival;
    for (int s : {0,1}) {
        g.units[s].back().at = 1+s;
        g.water[s] = 0;
        take(g.market, "Pack Beasts");
        g.support[s].push_back("Pack Beasts");
    }
    auto place = [&](int s, int action, int at) {
        check(g.place_order(s, action, at), "illegal order");
    };
    if (planning) {
        int orders[] = {map::Shop,map::Produce,map::Shop,map::Mobilize};
        int own[] = {map::Produce,map::Shop,map::Mobilize};
        for (int i = 0; i < 4; ++i) {
            place(rival, orders[swap ? 3-i : i], 0);
            if (i < 3) place(seat, own[i], 0);
        }
        return g;
    }
    place(rival, swap ? map::Mobilize : map::Produce, 0);
    place(seat, map::Produce, 3+seat);
    place(rival, swap ? map::Produce : map::Mobilize, 0);
    place(seat, map::Shop, 0);
    for (int i = 0; i < 2; ++i) {
        place(rival, map::Shop, 3+rival);
        place(seat, map::Mobilize, 1);
    }
    for (int i = 0; i < 2; ++i) {
        check(g.reveal(3+rival) && g.phase == map::ShopVisit && g.finish_order(), "shop prefix");
        check(g.reveal(1) && g.phase == map::Move && g.finish_order(), "move prefix");
    }
    check(g.active == seat && g.exposed(rival).empty() && g.exposed(seat).size() == 2, "cover");
    return g;
}

// Both sides commit the reserve at the first opportunity. No purchases.
static void control(Game g, int seat, int reveal) {
    int first = reveal == 0 ? 1-seat : seat;
    check(g.reveal(reveal) && g.exposed(1-seat).empty() == (first == seat), "timing");
    int battles = 0;
    for (int i = 0; i < 24 && g.phase != map::Score; ++i) {
        int id = -1;
        for (const auto& u : g.units[g.active]) if (u.at == 3+g.active) id = u.id;
        if (g.phase == map::Resolve) {
            auto sites = g.exposed(g.active);
            check(sites.size() == 1 && g.reveal(sites.front()), "forced reveal");
        } else if (g.phase == map::Formation) {
            ++battles;
            check(g.battle.attacker == 1-first, "late attacker");
            check(ai::settle(g, ai::formation(g,0), ai::formation(g,1)), "battle");
        } else if (id >= 0 && g.phase == map::ProduceMove) {
            check(g.produce_shift(id,0), "pack shift");
        } else if (id >= 0 && g.phase == map::Move) {
            check(g.move({id}), "march");
        } else check(g.finish_order(), "pass");
    }
    check(battles == 1 && g.control(0) == first && g.phase == map::Score && g.winner == first,
          "first arrival should hold and win");
}

static ai::Challenger search(const Game& g, int seat) {
    return ai::Challenger(ai::decision_view(ai::observe(g,seat)),seat);
}

static void timing(int seat, bool planning) {
    Game g = denial(seat,false,planning), twin = denial(seat,true,planning);
    if (!planning) for (int at : {0,3+seat}) {
        control(g,seat,at);
        control(twin,seat,at);
    }
    auto a = search(g,seat), b = search(twin,seat);
    check(a.selected == b.selected && a.rows.size() == b.rows.size(), "secret changed selection");
    for (size_t i = 0; i < a.rows.size(); ++i) {
        const auto& x = a.rows[i];
        const auto& y = b.rows[i];
        check(x.tie == y.tie && x.samples == y.samples && x.wins == y.wins && x.quick == y.quick &&
              x.loss == y.loss && x.terminal == y.terminal && x.estimate == y.estimate &&
              x.deep == y.deep && x.deep_wins == y.deep_wins && x.probes == y.probes, "secret changed evidence");
    }
    auto action = a.rows.at(a.selected).action;
    std::cout << seat << " " << action.kind << " " << action.a << " " << action.b << "\n";
    check(ai::apply(g,action), "illegal denial choice");
    if (planning) check(action.kind == "plan" && action.b == 0, "failed to cover rival");
    else check(action.kind == "reveal" && action.a == 3+seat, "failed to keep rival covered");
}

// godot/tests/map_ai_counterpick_test.gd. The sighting is public, not the
// underlying opponent roster. The lost forward Shop permits a single buy.
static void counterpick(int seat, bool spigot, bool axe) {
    auto g = fixture(spigot);
    int other = 1-seat;
    g.first = g.active = seat;
    g.round_number = 6;
    g.phase = map::Resolve;
    g.units[seat] = {{++g.next_id,2,"Drifter"}};
    g.units[other] = {{++g.next_id,1,"Drifter"}};
    take(g.unit_decks[0],"Sellsword");
    g.units[other].push_back({++g.next_id,0,"Sellsword"});
    g.sightings[other].push_back({{0},{{"Sellsword",{}}}});
    g.stacks[0] = {{seat,map::Mobilize,0},{seat,map::Shop,0}};
    ai::Names row = {"Altar of Sublimation","Heirloom Blade","Heirloom Blade","Battle Axe"};
    std::rotate(g.market.begin(),g.market.begin()+g.row_size,g.market.end());
    for (const auto& title : row) take(g.market,title);
    if (axe) {
        take(g.market,"Battle Axe");
        g.gear[seat].push_back("Battle Axe");
    }
    g.market.insert(g.market.begin(),row.begin(),row.end());
    auto& deck = g.unit_decks[1];
    take(deck,"Assassin");
    take(deck,"Shieldbreaker");
    deck.insert(deck.begin(),{"Assassin","Shieldbreaker"});
    check(g.reveal(0) && g.fallback && g.draw_pair(2) && g.draw_pair(3), "counterpick prefix");
    auto offers = g.shop_offers();
    auto result = search(g,seat);
    auto action = result.rows.at(result.selected).action;
    double shield = -1, assassin = -1;
    for (auto& d : result.rows) if (d.action.kind == "buy") {
        check(d.samples > 0,"unsampled buy");
        auto title = offers.at(d.action.a);
        if (title == "Shieldbreaker") shield = double(d.quick)/d.samples;
        if (title == "Assassin") assassin = double(d.quick)/d.samples;
    }
    std::string pick = action.kind == "buy" ? offers.at(action.a) : action.kind;
    std::cout << seat << " " << g.field_names[0] << " axe=" << axe << " " << pick
              << " quick shield=" << shield << " assassin=" << assassin << "\n";
    check(ai::apply(g,action),"illegal purchase decision");
    check(shield == 1 && assassin >= 0, "expected both purchases and Shieldbreaker victory");
    if (!spigot && !axe) check(assassin < shield && pick == "Shieldbreaker", "missed shield counter");
    else check(assassin == shield, "redundant shieldbreaking advantage");
}

int main() {
    int failed = 0;
    for (int seat : {0,1}) for (int i = 0; i < 5; ++i) try {
        if (i < 2) timing(seat,i == 0);
        else counterpick(seat,i == 2,i == 4);
    } catch (const std::exception& e) {
        ++failed;
        std::cerr << "FAIL seat " << seat << " case " << i << " " << e.what() << "\n";
    }
    if (!failed) std::cout << "PASS both seats, denial controls and counterpicks\n";
    return failed != 0;
}
