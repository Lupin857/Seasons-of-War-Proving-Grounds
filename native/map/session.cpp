#include "session.hpp"
#include <climits>
#include <iostream>

namespace ai = oasis::ai;
using namespace oasis::map;

static void check(bool ok, const char* what) {
    if (!ok) throw std::runtime_error(what);
}

static bool equal_lines(const ai::Lineup& a, const ai::Lineup& b) {
    return std::equal(a.begin(), a.end(), b.begin(), b.end(), [](const auto& u, const auto& v) {
        return u.map_id == v.map_id && u.name == v.name && u.arm == v.arm &&
               u.sh == v.sh && u.gear == v.gear;
    });
}

static void secret_swaps(int me) {
    int other = 1 - me;
    auto a = deal(538733);
    a.active = me;
    a.phase = Planning;
    a.round_number = 1;
    a.draft.clear();
    a.next_id = 3;
    for (auto& pool : a.orders) pool.fill(2);
    a.unrevealed_orders = a.orders;
    a.units[me] = {{1,3+me,"Ambusher",{"Katana"}}};
    a.units[other] = {{2,3+other,"Slinger",{"War Banner"}}};
    a.recover[other] = {{3,2,"Novice Soldier"}};
    a.gear[other] = {"War Horn"};
    a.stacks[0] = {{other,Produce,0}};
    --a.orders[other][Produce];
    auto b = a;
    b.units[other][0].name = "Drill Instructor";
    b.units[other][0].gear = {"Heirloom Blade"};
    b.gear[other] = {"Battle Axe"};
    b.recover[other][0].name = "Dowser Initiate";
    b.stacks[0][0].action = Mobilize;
    ++b.orders[other][Produce];
    --b.orders[other][Mobilize];
    b.rng_state ^= 31;
    std::reverse(b.market.begin()+b.row_size,b.market.end());
    for (auto& deck : b.unit_decks) std::reverse(deck.begin(),deck.end());
    auto view = [&](const Game& g) { return ai::decision_view(ai::observe(g,me)); };
    auto left = view(a), right = view(b);
    check(ai::gd::world_key(left) == ai::gd::world_key(right),"secret swap changed view");
    check(left.units[other][0].name.empty() && left.units[other][0].gear.empty() &&
          left.recover[other][0].name.empty() && left.gear[other][0].empty() &&
          left.stacks[0][0].action == -1 && left.orders[other][Produce] == 0 &&
          left.market.size() == 4 && !left.rng_state && left.unit_decks[0][0].empty(),
          "hidden values retained");
    check(left.units[me][0].name == "Ambusher" && left.units[me][0].gear[0] == "Katana",
          "own information missing");
    ai::MapAI bot("normal");
    auto x = bot.choose(left), y = bot.choose(right);
    check(x.kind == "plan" && x.kind == y.kind && x.a == y.a && x.b == y.b,
          "secret swap changed chosen plan");
    a.active = other;
    a.phase = ShopVisit;
    a.hand = {"Ambusher"};
    a.fence_offers = {"Slinger"};
    check(view(a).hand.empty() && view(a).fence_offers.empty(),"rival offers");
    auto own = ai::decision_view(ai::observe(a,other));
    check(own.hand == a.hand && own.fence_offers == a.fence_offers,"own offers");
}

static void zweihander() {
    auto g = deal(1);
    g.phase = Formation;
    g.battle.at = 0;
    g.battle.attacker = 0;
    g.battle.armies[0] = {{1,3,"Master Swordsman"}};
    g.gear[0] = {"Buckler","Zweihander"};
    g.arm[0] = g.sh[0] = 1;
    ai::Lineup line{{1,"Master Swordsman",0,0,{"Buckler","Zweihander"}}};
    check(g.can_form(0,line),"legal Zweihander");
    line[0].arm = 1;
    check(!g.can_form(0,line),"Might with second-slot Zweihander");
    line[0].arm = 0;
    line[0].sh = 1;
    line[0].gear = {"Zweihander"};
    check(!g.can_form(0,line),"Shield with Zweihander");
    line[0].gear = {"Buckler"};
    check(g.can_form(0,line),"Shield with ordinary gear");
}

static void formation_edits() {
    using R = EditReason;
    using Gear = oasis::combat::Gear;
    const auto item = [](const std::string& title) {
        return int(std::find(card_order.begin(),card_order.end(),title)-card_order.begin());
    };
    const int blade = item("Zweihander"), shield = item("Buckler"), sword = item("Katana");
    Game g;
    g.phase = Formation;
    g.battle.at = 0;
    g.battle.bonuses[0].arm = 1;
    g.sh[0] = 1;
    g.battle.armies[0] = {{4,3,"Master Swordsman",{"Katana","Buckler"}},
                           {7,3,"Master Swordsman"},{-1,0,"Drifter"}};
    g.gear[0] = {"Zweihander","Buckler","Lance","War Horn","Katana"};
    g.gear[1] = {"Poison Oil"};
    ai::Lineup team{{-1,"Drifter",0,0,{}},{4,"Master Swordsman",0,0,{"Katana","Buckler"}},
                    {7,"Master Swordsman",0,0,{"Lance","War Horn","Buckler"}}};
    const auto inventory = g.gear;
    auto edit = [&](int source,int target,int kind,R expected=R::Ok) {
        const auto old = team;
        check(g.edit_formation(team,source,target,kind)==expected,"formation edit result");
        if(expected!=R::Ok) check(equal_lines(old,team),"failed edit changed draft");
        else check(g.can_form(0,team) && team[0].map_id==-1 && team[1].map_id==4 &&
                   team[2].map_id==7,"edited roster");
        check(g.gear==inventory && g.arm[0]==0 && g.sh[0]==1,"preview spent inventory");
    };
    edit(-1,0,-1);
    edit(-1,1,-1,R::Unavailable);
    edit(-1,0,blade,R::BladeOnTokens);
    edit(0,1,-1);
    edit(-1,0,blade);
    edit(-1,0,-2,R::TokenOnBlade);
    edit(1,0,shield,R::BladeOnTokens);
    edit(1,-1,-1);
    edit(1,0,shield);
    check(team[1].gear==Gear{"Katana","Zweihander"} && team[0].gear==Gear{"Buckler"},"donor swap slot");
    edit(-1,1,-1,R::TokenOnBlade);
    edit(1,2,blade);
    check(team[1].gear==Gear{"Katana","Lance"} &&
          team[2].gear==Gear{"Zweihander","War Horn","Buckler"},"primary swap preserves extras");
    edit(-1,2,sword,R::Full);
    edit(2,-1,blade);
    check(team[2].gear==Gear{"War Horn","Buckler"},"detach promotes next");
    edit(0,2,shield);
    check(team[2].gear==Gear{"War Horn","Buckler","Buckler"} && team[0].gear.empty(),"append duplicate");
    edit(2,-1,shield);
    edit(-1,0,shield);
    edit(-1,0,-2);
    edit(0,-1,-2);
    edit(0,-1,-2,R::Unavailable);
    edit(-1,1,item("Poison Oil"),R::Unavailable);
    edit(0,1,sword,R::Unavailable);
    edit(-1,1,item("Drifter"),R::Invalid);
    edit(-1,-1,sword,R::Invalid);
    edit(0,0,sword,R::Invalid);
    for(int bad : {INT_MIN,-3,3,INT_MAX}) {
        edit(bad,0,sword,R::Invalid);
        edit(0,bad,sword,R::Invalid);
    }
    edit(-1,0,INT_MIN,R::Invalid);
    edit(-1,0,INT_MAX,R::Invalid);
    team[2].map_id=4;
    edit(-1,0,-1,R::Invalid);
    team[2].map_id=7;
    team[2].gear.push_back("Buckler");
    edit(2,-1,shield,R::Invalid);
    team[2].gear.pop_back();
    g.phase=Battle;
    edit(0,-1,shield,R::Invalid);
}

static void order_notes() {
    Game g;
    g.phase = Resolve;
    g.reservoir[0] = true;
    g.field_names[0] = "Hidden Reservoir";
    g.units[0].push_back({1,3,"Ambusher"});
    g.stacks[0] = {{0,Produce,0},{0,Mobilize,0},{0,Shop,0}};
    g.unrevealed_orders[0].fill(2);
    std::string note;
    auto apply = [&](const ai::Action& action) { return ai::apply(g,action,&note); };
    check(apply({"reveal",0}) && note == "Forward Shop lost. One buy at base.","lost Shop note");
    check(apply({"buy",0}) && note == "You bought Moisture Harvester.","purchase note");
    check(apply({"sell_support",0,-1,"Moisture Harvester"}) &&
          note == "Sold Moisture Harvester for 1 water.","support sale note");
    check(apply({"pass"}) && apply({"reveal",0}) && note.empty(),"Mobilize note");
    check(apply({"move",-1,-1,"",{1}}) && note == "You moved to Hidden Reservoir.","movement note");
    int water = g.water[0];
    check(apply({"reveal",0}) && g.phase == Score && g.water[0] == water + 2 &&
          note == "You produced 1 water.","production excludes score water");
}

static int battles = 0, alternatives = 0, steps = 0, reorders = 0, sales = 0;

static void play(int seed, const char* level, bool fast, int blocks, int target,
                 int rounds, int first, int second) {
    Session s(seed,target);
    const auto& g = s.state();
    check(!s.configure(-1,level) && !s.configure(0,"unknown") &&
          !s.configure(0,level,false,false,5),"invalid settings");
    for (int seat : {0,1}) check(s.configure(seat,level,fast,true,blocks),"configure");
    check(!s.apply(1,{"draft",0}) && !s.apply(0,{"draft",4}) &&
          !s.next_round(-1,-1) && !s.submit_formation(0,{}) &&
          !s.enter_battle({}) && g.draft.size() == 4,"draft rejections");
    check(s.choose(-1).action.kind.empty() && s.choose(1).action.kind.empty() &&
          s.choose(2).action.kind.empty(),"invalid actor");
    std::array<int,2> last{};
    for (int n = 0; g.winner < 0; ++n) {
        check(n < 3000,"step limit");
        if (g.phase == ShopVisit && sales < 10) {
            for (const auto& u : g.recovering(g.active)) {
                int cost = g.sale_cost(u.id);
                if (!cost) continue;
                auto trial = s, automatic = s;
                check(!trial.apply(g.active,{"sell",u.id,1+cost%3}) &&
                      trial.state().water == g.water && trial.state().unit_decks == g.unit_decks &&
                      trial.state().sale_cost(u.id) == cost && trial.note() == s.note(),"wrong sale deck");
                check(trial.apply(g.active,{"sell",u.id,cost}) &&
                      automatic.apply(g.active,{"sell",u.id}) &&
                      trial.state().unit_decks[cost-1].back() == u.name &&
                      trial.state().unit_decks == automatic.state().unit_decks,"correct sale deck");
                check(trial.note() == "Sold " + u.name + " for " +
                      std::to_string(trial.state().water[g.active]-g.water[g.active]) + " water." &&
                      trial.note() == automatic.note(),"sale note");
                ++sales;
                break;
            }
        }
        if (g.phase == Planning) {
            const auto seat = g.active;
            const auto orders = g.orders;
            const auto placed = g.stacks[0].size();
            for (int bad : {INT_MIN,-1,3,INT_MAX})
                check(!s.apply(seat,{"plan",bad,0}),"invalid action accepted");
            for (int bad : {INT_MIN,-1,5,INT_MAX})
                check(!s.apply(seat,{"plan",Produce,bad}),"invalid location accepted");
            check(g.active == seat && g.orders == orders && g.stacks[0].size() == placed,
                  "rejected planning mutation");
        }
        if (g.phase == Planning || g.phase == Resolve || g.phase == ShopVisit) {
            auto seat = g.active;
            auto row = g.support[seat];
            check(!s.reorder_support(1-seat,0,1) && !s.reorder_support(seat,-1,0) &&
                  !s.reorder_support(seat,0,INT_MAX) && !s.reorder_support(seat,0,0) &&
                  g.support[seat] == row,"invalid reorder");
            if (row.size() >= 2 && row[0] != row[1]) {
                std::swap(row[0],row[1]);
                check(s.reorder_support(seat,0,1) && g.support[seat] == row &&
                      s.reorder_support(seat,1,0),"valid reorder");
                ++reorders;
            }
        }
        if (g.phase == Formation && !s.formation_pending(0)) {
            auto left = s.choose(0), right = s.choose(1);
            check(s.frames().empty(),"simulation captured private lineups");
            check(left.samples == 0 && right.samples == 0 && !left.lineup.empty() &&
                  !right.lineup.empty(),"lineup decision");
            auto bad = left.lineup;
            bad.front().map_id = 999999;
            check(!s.submit_formation(0,bad) && !s.formation_pending(0),"invalid lineup");
            auto copy = s;
            copy.set_capture(true);
            check(copy.submit_formation(1,right.lineup) && copy.formation_pending(1) &&
                  copy.state().phase == Formation && !copy.submit_formation(1,right.lineup) &&
                  copy.choose(1).action.kind.empty() && copy.frames().empty(),"pending privacy");
            check(equal_lines(copy.choose(0).lineup,left.lineup),"pending rival changed lineup");
            for (const auto& alt : ai::formations(ai::decision_view(ai::observe(g,1)),1)) {
                if (equal_lines(alt,right.lineup)) continue;
                auto twin = s;
                check(twin.submit_formation(1,alt) && equal_lines(twin.choose(0).lineup,left.lineup),
                      "alternative pending lineup changed choice");
                ++alternatives;
                break;
            }
            check(copy.submit_formation(0,left.lineup) && copy.state().phase == Battle &&
                  !copy.formation_pending(1),"reverse commit");
            check(copy.frames().size() >= 2 && copy.frames().front().kind == "Battle start" &&
                  copy.frames().back().kind == "Result","committed playback");
            auto reason = copy.state().result.reason;
            check(!copy.configure(0,"normal") && !copy.configure(1,"easy"),
                  "settings changed before battle settlement");
            check(copy.note() == s.note() && copy.step() && copy.frames().empty() &&
                  copy.note() == reason,"battle note or stale playback");
            ++battles;
        }
        check(s.step(),"session step");
        if (g.phase == Planning) check(s.note().empty(),"round reset note");
        check(s.frames().empty(),"default capture was enabled");
        ++steps;
        if (g.phase == Score) {
            check(g.round_points.size() == 3,"field score count");
            for (int i : {0,1,2}) {
                const auto& field = g.round_points[i];
                check(field.at == i && field.seat == g.control(i) &&
                      field.points == (field.seat < 0 ? 0 : g.vp[i]),"field score");
                if (field.seat >= 0) last[field.seat] += field.points;
            }
            check(last == g.scores && !s.next_round(2,2),"round score or chooser");
        }
    }
    check(g.round_number == rounds && g.scores[0] == first && g.scores[1] == second &&
          g.winner == int(second > first),"Godot fixture result");
    check(!s.step() && s.choose(0).action.kind.empty() && !s.next_round(-1,-1),"terminal");
}

int main() try {
    formation_edits();
    order_notes();
    zweihander();
    for (int seat : {0,1}) secret_swaps(seat);
    // Final results from the five native/ai/light.gd differential controls.
    play(538733,"easy",false,1,10,7,8,10);
    play(3,"normal",false,1,10,5,2,10);
    play(10,"normal",true,2,4,4,6,4);
    play(1,"hard",true,1,4,5,4,5);
    play(17,"easy",true,1,4,3,1,4);
    check(battles == 27 && alternatives > 0,"battle coverage");
    check(reorders > 0 && sales > 0,"missing reorder or sale coverage");
    std::cout << "PASS session 5 matches " << steps << " steps " << battles
              << " battles " << alternatives << " alternate hidden lineups "
              << reorders << " support reorders " << sales << " sale deck controls\n";
} catch (const std::exception& e) {
    std::cerr << "FAIL session " << e.what() << "\n";
    return 1;
}
