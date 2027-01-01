// Standalone diagnostic. Synthetic controls establish reachable payoffs,
// not optimal play. No private state is sent to Challenger.
#include "../../native/map/deal.hpp"
#include "../../native/ai/challenger.hpp"
#include <iostream>
#include <stdexcept>

using namespace oasis;
using map::Game;
using ai::Names;
using std::string;

static const string farm = "Wind Farm", sword = "Zweihander", master = "Master Swordsman";

static void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

static void take(Names& pool, const string& title) {
    auto it = std::find(pool.begin(), pool.end(), title);
    check(it != pool.end(), "missing physical copy");
    pool.erase(it);
}

static Game base(int seed, int first, int score) {
    Game g;
    ai::Pcg rng(seed);
    map::shuffle_supply(g.unit_decks,g.market,{},rng);
    g.rng_state = rng.state;
    g.phase = map::Planning;
    g.first = g.active = first;
    g.scores = {score,score};
    g.field_names = {"Namak River","The Ribs","The Yard"};
    g.river[0] = true;
    for (auto& orders : g.orders) orders.fill(2);
    g.unrevealed_orders = g.orders;
    return g;
}

static void buy(Game& g, const string& title) {
    auto offers = g.shop_offers();
    auto i = std::find(offers.begin(),offers.end(),title);
    check(i != offers.end() && g.buy(int(i-offers.begin())), "purchase");
}

static void finish(Game& g) {
    check(g.finish_order(), "finish");
}

// godot/tests/map_ai_investment_test.gd. Identical offers, publicly
// different forces. The rival commits its lone attacker when possible.
static Game investment(int seat, bool rush) {
    Game g = base(4241,seat,9);
    g.round_number = 9;
    const int rival = 1-seat, home = 3+rival;
    g.next_id = 4;
    g.units[seat].push_back({++g.next_id,1,"Drifter"});
    g.units[rival].push_back({++g.next_id,2,"Drifter"});
    if (rush) {
        take(g.market,"Heirloom Blade");
        for (int side : {seat,rival}) {
            take(g.unit_decks[2],"Namaki Warrior");
            int at = side == seat ? 0 : home;
            Names kit;
            if (side == rival) kit.push_back("Heirloom Blade");
            g.units[side].push_back({++g.next_id,at,"Namaki Warrior",kit});
            g.sightings[side].push_back({{at},{{"Namaki Warrior",kit}}});
        }
    } else {
        g.units[rival].push_back({++g.next_id,0,"Drifter"});
        g.arm[rival] = g.sh[rival] = 2;
    }
    Names row = {farm,sword,"Battle Axe","Altar of Sublimation"};
    for (auto& title : row) take(g.market,title);
    g.discard[seat] = std::move(g.market);
    g.market = row;
    Names supply = {master,"Brawler","Namaki Warleader","Namaki Warleader",master,"Brawler"};
    for (auto& name : supply) take(g.unit_decks[2],name);
    for (auto& deck : g.unit_decks) {
        g.discard[seat].insert(g.discard[seat].end(),deck.begin(),deck.end());
        deck.clear();
    }
    g.unit_decks[2] = supply;
    int own[] = {map::Mobilize,map::Shop,map::Produce,map::Shop};
    int other[] = {map::Mobilize,map::Produce,map::Produce,map::Shop};
    for (int i=0; i<4; ++i) {
        check(g.place_order(seat,own[i],i ? 1 : 0),"own prefix");
        check(g.place_order(rival,other[i],i == 0 ? 0 : i == 3 ? 1 : home),"rival prefix");
    }
    for (int site : {home,home,1}) {
        check(g.active == rival && g.reveal(site),"blocked prefix");
        if (g.phase == map::ShopVisit) finish(g);
    }
    check(g.active == seat && g.reveal(1) && !g.fallback && g.draw_pair(3) &&
          g.draw_pair(3) && g.water[seat] == 2 && ai::choices(g,true).size() == 5,"forward shop");
    return g;
}

static void reply(Game& g, int seat, bool rush) {
    check(g.active == 1-seat && g.reveal(0) && g.phase == map::Move,"reply");
    auto forces = g.origins(1-seat,0);
    check(forces.size() == size_t(rush),"invasion force");
    if (rush) check(g.move({forces.front().id}) && g.phase == map::Formation,"rush");
    else finish(g);
}

static void battle(Game& g) {
    if (g.phase == map::Formation)
        check(ai::settle(g,ai::formation(g,0),ai::formation(g,1)),"battle");
}

static void control(Game g, int seat, bool rush, const string& opening, bool sell = true) {
    if (opening != "pass") buy(g,opening);
    finish(g);
    reply(g,seat,rush);
    battle(g);
    check(g.reveal(1) && g.phase == map::Resolve,"production");
    int produced = g.water[seat];
    check(g.reveal(1) && !g.fallback && g.draw_pair(3) && g.draw_pair(3),"second shop");
    if (sell && !g.support[seat].empty()) check(g.sell_support(0,g.support[seat][0]),"liquidate");
    if (!g.recover[seat].empty()) check(g.sell(g.recover[seat][0].id),"sell casualty");
    int funds = g.water[seat];
    if (opening == farm) check(produced == 3 && funds == 3+sell+rush,"farm proceeds");
    if (g.control(0) != seat && funds >= 3) {
        buy(g,master);
        if (funds >= 4) buy(g,funds >= 5 ? sword : "Battle Axe");
    }
    finish(g);
    check(g.reveal(0) && g.phase == map::Move,"march");
    auto troops = g.origins(seat,0);
    auto it = std::find_if(troops.begin(),troops.end(),[](auto& u){ return u.name == master; });
    if (it == troops.end()) finish(g);
    else check(g.move({it->id}),"countermarch");
    battle(g);
    int winner = (rush ? opening == sword : opening == farm && sell) ? seat : 1-seat;
    check(g.phase == map::Score && g.winner == winner && g.scores[winner] == 11 &&
          g.scores[1-winner] == 10 && g.control(1) == seat,"investment outcome");
}

// godot/tests/map_ai_economy_test.gd. The reply is not known at purchase time.
static Game economy(int seat, int first) {
    Game g = base(239,first,8);
    g.round_number = 7;
    std::swap(g.field_names[1],g.field_names[2]);
    int rival = 1-seat;
    for (int s : {0,1}) {
        g.units[s].push_back({++g.next_id,s == seat ? 1 : 2,"Drifter"});
        g.units[s].push_back({++g.next_id,s == seat ? 3+s : 2,"Drifter"});
    }
    for (string name : {"Shieldbreaker","Outrider Drifter","Sellsword"}) {
        take(g.unit_decks[map::cards.at(name).cost-1],name);
        g.units[rival].push_back({++g.next_id,name == "Sellsword" ? 2 : 3+rival,name});
    }
    auto prepend = [](Names& pool, Names top) {
        for (auto& title : top) take(pool,title);
        pool.insert(pool.begin(),top.begin(),top.end());
    };
    prepend(g.market,{farm,"Altar of Sublimation","Heirloom Blade","Training Yard"});
    prepend(g.unit_decks[1],{"Shieldbreaker","Assassin","Fencer","Marksman"});
    prepend(g.unit_decks[2],{master,master,"Brawler","Brawler"});
    int sites[] = {1,3+seat,2,2};
    for (int i=0; i<4; ++i) for (int s : {first,1-first})
        check(g.place_order(s,i < 2 ? map::Shop : s == seat ? map::Mobilize : map::Produce,
                            s == seat ? sites[i] : 3+rival),"economy prefix");
    for (int i=0; i<8; ++i) {
        int at = g.active == rival ? 3+rival : i < 4 ? 2 : i < 6 ? 3+seat : 1;
        check(g.reveal(at),"prefix reveal");
        if (at == 1) break;
        if (g.phase == map::ShopVisit || g.phase == map::Move) finish(g);
    }
    check(g.active == seat && !g.fallback && g.draw_pair(2) && g.draw_pair(2),"economy shop");
    return g;
}

static void crossover(Game g, int seat, bool invest, bool rush) {
    int rival = 1-seat, first = g.first;
    buy(g,invest ? farm : "Shieldbreaker");
    finish(g);
    if (g.phase == map::Resolve) {
        check(g.active == rival && g.reveal(3+rival),"last shop");
        finish(g);
    }
    check(g.scores[0] == 9 && g.scores[1] == 9 && g.next_round() && g.first == 1-first,"rotation");
    int own[] = {map::Mobilize,map::Shop,map::Produce,map::Produce};
    int other[] = {map::Shop,map::Shop,map::Produce,map::Mobilize};
    for (int i=0; i<4; ++i) for (int s : {g.first,1-g.first}) {
        int at = s == seat ? (i ? 3+seat : 0) : (i == 3 ? int(rush) : 3+rival);
        check(g.place_order(s,s == seat ? own[i] : other[i],at),"second round");
    }
    int turns[] = {0,0};
    for (int i=0; i<8; ++i) {
        int s = g.active, n = turns[s]++;
        check(g.reveal(s == rival && !n ? int(rush) : s == seat && n == 3 ? 0 : 3+s),"response");
        if (g.phase == map::ShopVisit) {
            if (s == seat) {
                check(g.water[s] == (invest ? 6 : 2) && g.draw_pair(3) && g.draw_pair(3),"funding");
                if (invest) { buy(g,master); buy(g,master); }
            }
            finish(g);
        } else if (g.phase == map::Move) {
            std::vector<int> ids;
            for (auto& u : g.units[s])
                if (s == rival && rush ? u.at == 2 && u.name == "Sellsword" : u.at == 3+s)
                    ids.push_back(u.id);
            check(g.move(ids),"commit");
            if (g.phase == map::Formation) {
                ai::Lineup lines[2];
                for (int side : {0,1}) for (auto& u : g.strongest(g.battle.armies[side]))
                    lines[side].push_back({u.id,u.name,lines[side].empty() ? g.battle_bonuses(side).arm : 0,0,{}});
                check(ai::settle(g,lines[0],lines[1]),"crossover battle");
            }
        }
    }
    check(g.phase == map::Score && g.winner == (rush != invest ? seat : rival),"crossover outcome");
}

static ai::Challenger choose(const Game& g, int seat, int blocks) {
    return ai::Challenger(ai::decision_view(ai::observe(g,seat)),seat,blocks);
}

static string label(const Game& g, const ai::Action& a) {
    return a.kind == "buy" ? g.shop_offers().at(a.a) : a.kind;
}

static void diagnose(Game g, int seat, int blocks, bool play, bool rush = false) {
    Game twin = g;
    std::reverse(twin.unit_decks[2].begin(),twin.unit_decks[2].end());
    std::reverse(twin.market.begin()+twin.row_size,twin.market.end());
    ++twin.rng_state;
    auto bot = choose(g,seat,blocks), hidden = choose(twin,seat,blocks);
    check(bot.selected == hidden.selected && bot.rows.size() == hidden.rows.size(),"hidden choice");
    std::cout << (play ? rush ? "rush" : "safe" : "crossover") << " seat=" << seat
              << " first=" << g.first << " blocks=" << blocks;
    int found = 0;
    for (size_t i=0; i<bot.rows.size(); ++i) {
        auto& d = bot.rows[i];
        auto& t = hidden.rows[i];
        check(d.samples && d.tie == t.tie && d.wins == t.wins && d.samples == t.samples &&
              d.deep == t.deep && d.deep_wins == t.deep_wins && d.terminal == t.terminal,"hidden branch");
        string name = label(g,d.action);
        if (name == farm || name == (play ? sword : "Shieldbreaker")) {
            ++found;
            std::cout << " " << name << "=" << d.wins << "/" << d.samples << " deep=" << d.deep;
        }
    }
    check(found == 2,"missing alternatives");
    std::cout << " pick=" << label(g,bot.rows.at(bot.selected).action);
    if (play) {
        int unsupported = 0, unresolved = 0;
        for (int step=0; step<32 && g.phase != map::Score; ++step) {
            if (g.phase != map::Formation && g.active != seat) { reply(g,seat,rush); continue; }
            if (step) bot = choose(g,seat,blocks);
            auto& d = bot.rows.at(bot.selected);
            unsupported += bot.rows.size() > 1 && !d.wins;
            for (auto& row : bot.rows) unresolved += row.samples-row.terminal;
            if (step) std::cout << ">" << label(g,d.action);
            if (g.phase == map::Formation) {
                auto other = ai::formation(g,1-seat);
                check(seat ? ai::settle(g,other,d.lineup) : ai::settle(g,d.lineup,other),"formation");
            } else check(ai::apply(g,d.action),"illegal action");
        }
        check(g.phase == map::Score,"score timeout");
        std::cout << " won=" << (g.winner == seat) << " center=" << (g.control(1) == seat)
                  << " unsupported=" << unsupported << " unresolved=" << unresolved;
    }
    std::cout << std::endl;
}

int main() try {
    for (int seat : {0,1}) {
        for (bool rush : {false,true}) {
            Game g = investment(seat,rush);
            for (auto& item : Names{farm,sword,"Battle Axe","Moisture Harvester","pass"})
                control(g,seat,rush,item);
            control(g,seat,rush,farm,false);
            for (int blocks : {1,2,4}) diagnose(g,seat,blocks,true,rush);
        }
        for (int first : {0,1}) {
            Game g = economy(seat,first);
            for (bool rush : {false,true}) for (bool invest : {false,true}) crossover(g,seat,invest,rush);
            for (int blocks : {1,2,4}) diagnose(g,seat,blocks,false);
        }
    }
    std::cout << "PASS 24 investment and 16 crossover controls, 24 paired hidden root checks. Choices diagnostic only.\n";
    return 0;
} catch (const std::exception& e) {
    std::cerr << "FAIL " << e.what() << std::endl;
    return 1;
}
