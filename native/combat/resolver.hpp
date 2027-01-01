#pragma once

// The caller supplies both already-formed armies, including
// spent tokens and equipment. Map owns setup, Altar rewards and board changes.
#include "catalog.hpp"
#include "playback.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <deque>
#include <iterator>
#include <limits>
#include <map>
#include <stdexcept>
#include <string>
#include <string_view>
#include <type_traits>
#include <utility>
#include <vector>

namespace oasis::combat {

struct Entry {
    int map_id = -1;
    std::string name;
    int arm = 0;
    int sh = 0;
    Gear gear;  // Primary first, followed by any extra slots.
};

struct Input {
    std::array<std::vector<Entry>, 2> formations;
};

struct Survivor {
    int map_id;
    Gear gear;
};

struct Result {
    int winner = -1;
    std::string reason;
    std::array<int, 2> left{}, water{}, losses{};
    std::array<std::vector<Survivor>, 2> map_survivors;
    std::map<int, Gear> defeated_gear, discarded;
};

namespace detail {

using Amount = std::int64_t;

// Combat values can grow through repeated buffs. Fail an out-of-range
// simulation explicitly instead of invoking signed integer overflow.
inline Amount add(Amount a, Amount b) {
    if (b > (std::numeric_limits<Amount>::max)() - a)
        throw std::overflow_error("Map combat value too large");
    return a + b;
}

// The generated catalog is the authority for card names, Power and values.
// Ability dispatch uses its indices, including for copied units.
static_assert([] {
    for (std::size_t i = 1; i < std::size(catalog); ++i)
        if (std::string_view(catalog[i-1].name) >= catalog[i].name) return false;
    return true;
}(), "Map combat catalog must have unique names in ascending order");

constexpr int id(std::string_view name) {
    std::size_t lo = 0, hi = std::size(catalog);
    while (lo < hi) {
        const auto i = lo + (hi - lo) / 2;
        const int order = name.compare(catalog[i].name);
        if (!order) return static_cast<int>(i);
        if (order < 0) hi = i;
        else lo = i + 1;
    }
    throw std::invalid_argument("Unknown Map combat card");
}

// C++17 constexpr calls can still run at runtime. A template argument forces
// lookup at compile time and makes misspelled ability names a build error.
#define OASIS_CARD_ID(literal) std::integral_constant<int, ::oasis::combat::detail::id(literal)>::value

struct Equipment {
    std::array<int, 3> slots{};
    int size = 0;

    int count(int item) const {
        return static_cast<int>(std::count(slots.begin(), slots.begin() + size, item));
    }

    int bonus() const {
        int power = 0;
        for (int i = 0; i < size; ++i) power += catalog[slots[i]].bonus;
        return power;
    }

    Gear names() const {
        Gear gear;
        for (int i = 0; i < size; ++i) gear.emplace_back(catalog[slots[i]].name);
        return gear;
    }

    void pass_blade(Equipment& recipient) {
        constexpr int blade = OASIS_CARD_ID("Heirloom Blade");
        auto end = slots.begin() + size;
        auto it = std::find(slots.begin(), end, blade);
        std::move(it + 1, end, it);
        --size;
        recipient.slots[recipient.size++] = blade;
    }
};

struct Unit {
    int name, owner, map_id;
    int uid = 0;
    int copy = -1;
    bool silenced = false, failed = false, lethal = false, dying = false;
    int saves = 0, balm = 0;
    Unit* killer = nullptr;
    Amount arm = 0, sh = 0, damage = 0;
    Equipment gear{};

    Unit(int name_, int owner_, int map_id_) : name(name_), owner(owner_), map_id(map_id_) {}

    int key() const { return silenced ? -1 : (copy == -1 ? name : copy); }
    int capacity() const { return name == OASIS_CARD_ID("Master Swordsman") ? 3 : 1; }
    int value() const { return catalog[key()].value; }
    Amount power() const {
        return add(arm, catalog[silenced ? name : key()].power + gear.bonus());
    }
    bool dead() const { return damage >= power(); }
};

template<bool Capture> class Battle;

}  // namespace detail

class Prepared {
    template<bool> friend class detail::Battle;
    std::array<std::vector<detail::Unit>, 2> formations;

public:
    explicit Prepared(const Input& input) {
        using detail::id;
        for (int p = 0; p < 2; ++p) {
            if (input.formations[p].size() > 5)
                throw std::invalid_argument("Map formation exceeds five units");
            for (const Entry& e : input.formations[p]) {
                detail::Unit u(id(e.name), p, e.map_id);
                if (catalog[u.name].gear || e.arm < 0 || e.sh < 0)
                    throw std::invalid_argument("Invalid Map formation entry");
                if (e.gear.size() > static_cast<std::size_t>(u.capacity()))
                    throw std::invalid_argument("Too many gear items for unit");
                for (const auto& name : e.gear) {
                    int item = id(name);
                    if (!catalog[item].gear) throw std::invalid_argument("Expected Map gear");
                    u.gear.slots[u.gear.size++] = item;
                }
                if (!u.gear.count(OASIS_CARD_ID("Zweihander"))) {
                    u.arm = e.arm;
                    u.sh = e.sh;
                }
                formations[p].push_back(u);
            }
        }
    }
};

inline Prepared prepare(const Input& input) { return Prepared(input); }

namespace detail {

using Pair = std::array<Unit*, 2>;

struct Side {
    Unit* charge = nullptr;
    Unit* revealed = nullptr;
    std::vector<Unit*> deck;

    Unit* top() const { return deck.empty() ? nullptr : deck.front(); }
    Unit* ahead() const { return charge ? charge : top(); }
    Unit* back() const { return top() ? top() : charge; }
    bool in_deck(Unit* u) const { return std::find(deck.begin(), deck.end(), u) != deck.end(); }
    template<class F> void in_play(F visit) const {
        if (charge) visit(charge);
        for (Unit* u : deck) visit(u);
    }
};

struct Hit {
    Unit* target;
    Unit* actor;
    Amount amount;
    bool attack, shieldbreak;
    Unit* spill;
    std::size_t order;
};

// The simulation instantiation compiles out recorder calls. Pointers here
// only refer to this battle's stable unit deque and never leave the battle.
struct Recorder {
    Playback& out;
    Frame pending{};
    std::string prefix;
    std::array<std::vector<Unit*>,2> graves{};
    std::map<Unit*,Unit*> lethal_sources{};

    explicit Recorder(Playback& target) : out(target) { out.clear(); }

    static std::string title(const Unit* u) {
        return std::string(u->owner ? "Rival\xE2\x80\x99s " : "You\xE2\x80\x99s ") + catalog[u->name].name;
    }
    static std::string copied(const Unit* u) {
        return u->copy < 0 ? "" : catalog[u->copy].name;
    }
    static UnitSnapshot snapshot(const Unit* u) {
        return {u->uid,u->map_id,catalog[u->name].name,copied(u),u->power(),u->damage,
                u->arm,u->sh,u->gear.names()};
    }
    void line(std::string text) { pending.lines.push_back(std::move(text)); }
    void move(const Unit* u, const char* kind, const char* from, const char* to, int index = 0) {
        pending.moves.push_back({u->uid,u->owner,kind,from,to,index});
    }
    void note(const Unit* source, const Unit* target, const char* item = nullptr) {
        const char* name = item ? item : catalog[source->name].name;
        for (auto& n : pending.notes) {
            if (n.uid != source->uid || n.source != name) continue;
            if (target && std::find(n.targets.begin(),n.targets.end(),target->uid) == n.targets.end())
                n.targets.push_back(target->uid);
            return;
        }
        const char* kind = !item ? "unit" : std::string_view(item) == "Shield" ? "shield" : "gear";
        pending.notes.push_back({name,source->uid,source->owner,{},kind,item ? "" : copied(source)});
        if (target) pending.notes.back().targets.push_back(target->uid);
    }
    void grant(Unit* u, Amount amount, bool armor, Unit* source, const char* caption) {
        if (!u || amount <= 0) return;
        if (u->gear.count(OASIS_CARD_ID("Zweihander"))) {
            if (u->gear.slots[0] == OASIS_CARD_ID("Zweihander")) {
                note(u,u,"Zweihander");
                line(title(u)+" cannot receive tokens while holding Zweihander.");
            }
            return;
        }
        if (!source) source = u;
        note(source,u);
        const auto text = std::to_string(amount) + (armor ? " Shield" : " Might");
        pending.events.push_back({"buff",source->uid,u->uid,amount,"+"+text});
        line((caption ? std::string(caption) : title(source))+" gives "+title(u)+" "+text+".");
    }
    void damage(const Hit& h, const std::array<Side,2>& sides, int overrun,
                bool broken, Amount amount) {
        Unit* actor = h.actor;
        Unit* u = h.target;
        const auto key = actor->key();
        const auto caption = title(actor) + (overrun ? " (Overrun)" : "");
        const int from = overrun ? overrun : actor->uid;
        if (overrun && h.attack && actor->gear.size && actor->gear.slots[0] == OASIS_CARD_ID("Lance") &&
            key != OASIS_CARD_ID("Mounted Lancer")) note(actor,u,"Lance");
        else if (!h.attack || overrun || key == OASIS_CARD_ID("Executioner") ||
                 (key == OASIS_CARD_ID("Marksman") && actor != sides[actor->owner].charge) ||
                 (key == OASIS_CARD_ID("Sump Underdog") && h.amount > actor->power()) ||
                 (key == OASIS_CARD_ID("Assassin") && u != sides[u->owner].charge)) note(actor,u);
        if (broken && u->sh) {
            if (actor->gear.size && actor->gear.slots[0] == OASIS_CARD_ID("Battle Axe"))
                note(actor,u,"Battle Axe");
            line(caption+" breaks "+title(u)+"\xE2\x80\x99s Shields.");
        }
        if (u->sh && !broken) {
            note(u,u,"Shield");
            pending.events.push_back({"shield",from,u->uid,h.amount,"Blocked "+std::to_string(h.amount)});
            line(title(u)+"\xE2\x80\x99s Shield blocks "+caption+".");
        } else {
            pending.events.push_back({"hit",from,u->uid,amount,"\xE2\x88\x92"+std::to_string(amount)});
            line(caption+" deals "+std::to_string(amount)+" damage to "+title(u)+".");
        }
    }
    void frame(const char* kind, const std::array<Side,2>& sides, bool force = false) {
        if (!force && pending.lines.empty() && pending.notes.empty() && pending.moves.empty()) return;
        pending.kind = kind;
        pending.label = prefix + kind;
        for (int p : {0,1}) {
            auto& s = pending.snap[p];
            if (sides[p].charge) s.charge = snapshot(sides[p].charge);
            for (auto* u : sides[p].deck) s.deck.push_back(snapshot(u));
            for (auto* u : graves[p]) {
                s.grave.push_back(snapshot(u));
                s.grave.back().dmg = 0;
            }
        }
        out.push_back(std::move(pending));
        pending = {};
    }
};

template<bool Capture>
class Battle {
    Recorder* log;
    // Stable addresses keep summoned Drifters distinct even when their map_id
    // is shared. Defeated units can still be the source of a delayed overrun.
    std::deque<Unit> units;
    std::array<Side, 2> sides;
    std::vector<Hit> hits, spills;
    std::vector<Unit*> dying;
    Result result;

    Unit* spawn(Unit u) {
        u.uid = static_cast<int>(units.size()) + 1;
        units.push_back(u);
        return &units.back();
    }

    void might(Unit* u, Amount count, Unit* source = nullptr, const char* caption = nullptr) {
        if constexpr (Capture) log->grant(u,count,false,source,caption);
        if (u && count > 0 && !u->gear.count(OASIS_CARD_ID("Zweihander"))) u->arm = add(u->arm, count);
    }

    void shield(Unit* u, int count, Unit* source = nullptr, const char* caption = nullptr) {
        if constexpr (Capture) log->grant(u,count,true,source,caption);
        if (u && count > 0 && !u->gear.count(OASIS_CARD_ID("Zweihander"))) u->sh = add(u->sh, count);
    }

    void hit(Unit* target, Amount amount, Unit* actor, bool attack = false,
             bool shieldbreak = false, Unit* spill = nullptr) {
        if (target && amount > 0)
            hits.push_back({target, actor, amount, attack, shieldbreak, spill, hits.size()});
    }

    Amount damage(const Hit& h, int overrun = 0) {
        Unit& u = *h.target;
        Unit& actor = *h.actor;
        const bool broken = h.shieldbreak || actor.gear.count(OASIS_CARD_ID("Battle Axe"));
        Amount amount = h.amount;
        if (u.key() == OASIS_CARD_ID("Namaki Warrior")) amount -= u.value();
        if constexpr (Capture) log->damage(h,sides,overrun,broken,(std::max)(Amount{0},amount));
        if (broken) u.sh = 0;
        if (u.sh) {
            --u.sh;
            return 0;
        }
        if (amount <= 0) return 0;
        const Amount previous = u.damage;
        u.damage = add(previous, amount);
        if (u.dead()) {
            if (previous < u.power()) u.killer = &actor;
        } else {
            if (actor.key() == OASIS_CARD_ID("Executioner") || actor.gear.count(OASIS_CARD_ID("Poison Oil"))) {
                if constexpr (Capture)
                    if (!u.lethal || actor.gear.count(OASIS_CARD_ID("Poison Oil"))) log->lethal_sources[&u] = &actor;
                u.lethal = true;
            }
            if (h.attack)
                u.balm = 2 * ((u.key() == OASIS_CARD_ID("Brawler")) + u.gear.count(OASIS_CARD_ID("Healing Balm")));
        }
        return amount;
    }

    void flush() {
        std::sort(hits.begin(), hits.end(), [](const Hit& a, const Hit& b) {
            if (a.target != b.target) return a.target->uid < b.target->uid;
            if (a.amount != b.amount) return a.amount > b.amount;
            if (a.shieldbreak != b.shieldbreak) return a.shieldbreak;
            return a.order < b.order;
        });
        for (const Hit& h : hits) {
            Amount remaining = h.target->power() - h.target->damage;
            Amount dealt = damage(h);
            if (h.spill && remaining >= 0 && dealt > remaining) {
                Hit spill = h;
                spill.target = h.spill;
                // Sorting is complete. An overrun's visual origin is the
                // first recipient, while the rules still credit the actor.
                if constexpr (Capture) spill.order = h.target->uid;
                spill.amount = dealt - remaining;
                spills.push_back(spill);
            }
        }
        hits.clear();
    }

    Pair mark_reveals(bool vanguard = false) {
        Pair pair{};
        for (int p = 0; p < 2; ++p) {
            auto& side = sides[p];
            if (side.top() && side.top() != side.revealed)
                pair[p] = side.revealed = side.top();
            if constexpr (Capture)
                if (pair[p]) log->line(log->title(pair[p]) + (vanguard ?
                    " is revealed as the Vanguard." : " is revealed."));
        }
        return pair;
    }

    void hush(Pair pair) {
        // An Interceptor on each side still triggers in the same window.
        constexpr int interceptor = OASIS_CARD_ID("Namaki Interceptor");
        bool silence[] = {pair[0] && pair[0]->key() == interceptor,
                          pair[1] && pair[1]->key() == interceptor};
        for (int p = 0; p < 2; ++p) {
            if (!silence[p]) continue;
            Side& enemy = sides[1-p];
            if (enemy.charge) enemy.charge->silenced = true;
            if (enemy.top()) enemy.top()->silenced = true;
            if constexpr (Capture) for (auto* target : {enemy.charge,enemy.top()}) {
                if (!target) continue;
                log->note(pair[p],target);
                log->line(log->title(pair[p])+" silences "+log->title(target)+".");
            }
        }
    }

    void reveal(Unit* u) {
        if (u->silenced) return;
        Side& side = sides[u->owner];
        Side& enemy = sides[1-u->owner];
        Unit* front = side.charge;
        if (u->name == OASIS_CARD_ID("Foolish Wanderer") && u->copy == -1) {
            if (!front) {
                if constexpr (Capture) if (!u->failed) {
                    log->note(u,nullptr);
                    log->line(log->title(u)+" finds nothing to copy.");
                }
                u->failed = true;
            } else if (front->silenced) {
                u->copy = front->name;
                u->silenced = true;
                return;
            } else {
                u->copy = front->key();
                if constexpr (Capture) log->note(u,front);
            }
        }
        switch (u->key()) {
        case OASIS_CARD_ID("Dowser Initiate"): might(front, u->power(),u); break;
        case OASIS_CARD_ID("Arsonist"):
            hit(enemy.charge, u->power(), u);
            hit(enemy.top(), u->power(), u);
            break;
        case OASIS_CARD_ID("Namaki Spearfisher"): hit(enemy.ahead(), u->power(), u, false, true); break;
        case OASIS_CARD_ID("Novice Soldier"):
            if (front) might(u, front->power() - u->power());
            break;
        case OASIS_CARD_ID("Outrider Drifter"):
            if (front && front != u && side.top() == u) {
                side.deck.front() = side.revealed = front;
                side.charge = u;
                if constexpr (Capture) {
                    log->move(front,"back","charge","deck");
                    log->move(u,"charge","deck","charge");
                }
            }
            break;
        case OASIS_CARD_ID("Sand Sailor"): hit(enemy.ahead(), 3, u); break;
        default:
            // A failed Wanderer can acquire a later copy, but the inherited
            // battle_rules.gd triggers retain their original failure guard.
            if (u->failed) break;
            switch (u->key()) {
            case OASIS_CARD_ID("Slinger"): hit(enemy.back(), u->power(), u); break;
            case OASIS_CARD_ID("Namaki Fishmonger"): hit(front, u->value(), u); break;
            case OASIS_CARD_ID("Scrap Cannon"):
                hit(enemy.ahead(), u->value(), u, false, false,
                    enemy.charge ? enemy.top() : (enemy.deck.size() > 1 ? enemy.deck[1] : nullptr));
                break;
            case OASIS_CARD_ID("Dowser Oracle"): shield(front, u->value(),u); break;
            }
        }
        for (int i = 0; i < u->gear.size; ++i) {
            if (u->gear.slots[i] == OASIS_CARD_ID("War Banner")) might(front,2,u,"War Banner");
            if (u->gear.slots[i] == OASIS_CARD_ID("Buckler")) shield(u,1,u,"Buckler");
        }
    }

    void reveal_round(Pair pair) {
        if (!result.losses[0] && !result.losses[1] && !sides[0].charge && !sides[1].charge)
            hush(pair);
        for (int p = 0; p < 2; ++p) {
            Unit* u = pair[p];
            if (!u || !sides[p].in_deck(u) || u->silenced) continue;
            int times = 1 + u->gear.count(OASIS_CARD_ID("Dowser's Blessing"));
            if (sides[p].charge) times += sides[p].charge->gear.count(OASIS_CARD_ID("War Horn"));
            for (int i = 0; i < times; ++i) reveal(u);
        }
        flush();
    }

    void charge(Unit* u, Amount opposing_power) {
        Side& side = sides[u->owner];
        Unit* other = side.top();
        switch (u->key()) {
        case OASIS_CARD_ID("Dowser Oracle"): shield(other, 1,u); break;
        case OASIS_CARD_ID("Dowser Evangelist"): might(other, u->power(),u); break;
        case OASIS_CARD_ID("Skeleton"): might(u, result.losses[u->owner]); break;
        case OASIS_CARD_ID("Challenger"): might(u, opposing_power); break;
        case OASIS_CARD_ID("Warden"): shield(u, 2); break;
        case OASIS_CARD_ID("Twin Drifters"): {
            Unit* token = spawn(Unit(OASIS_CARD_ID("Drifter"), u->owner, -1));
            token->arm = u->arm;
            side.deck.insert(side.deck.begin(), token);
            if constexpr (Capture) log->move(token,"arrive","new","deck");
            break;
        }
        default:
            if (u->failed) break;
            switch (u->key()) {
            case OASIS_CARD_ID("Ambusher"): might(u, u->value()); break;
            case OASIS_CARD_ID("Namaki Fishmonger"): hit(other, u->value(), u); break;
            case OASIS_CARD_ID("Man-at-arms"):
            case OASIS_CARD_ID("Sump Guardsman"): shield(u, u->value()); break;
            case OASIS_CARD_ID("Namaki Warleader"):
                if (other) might(other, u->power() - other->power(),u);
                break;
            }
        }
        might(u, 2 * u->gear.count(OASIS_CARD_ID("Katana")),u,"Katana");
    }

    void advance() {
        Pair chargers{};
        for (int p = 0; p < 2; ++p) {
            Side& side = sides[p];
            if (!side.charge && side.top()) {
                chargers[p] = side.charge = side.top();
                side.deck.erase(side.deck.begin());
                if constexpr (Capture) {
                    log->move(side.charge,"charge","deck","charge");
                    log->line(log->title(side.charge)+" charges.");
                }
            }
        }
        // A summon can displace the newly revealed unit. Keep its trigger.
        Pair reveals = mark_reveals();
        if constexpr (Capture) log->frame("Charge",sides);
        hush(reveals);
        Amount opposing[2]{};
        for (int p = 0; p < 2; ++p) {
            Unit* foe = sides[1-p].charge;
            if (chargers[p] && chargers[p]->key() == OASIS_CARD_ID("Challenger") && foe)
                opposing[p] = foe->power();
        }
        for (int p = 0; p < 2; ++p) {
            Unit* u = chargers[p];
            if (!u || u->silenced) continue;
            int times = 1 + u->gear.count(OASIS_CARD_ID("Dowser's Blessing"));
            if (sides[p].top()) times += sides[p].top()->gear.count(OASIS_CARD_ID("War Drums"));
            for (int i = 0; i < times; ++i) charge(u, opposing[p]);
        }
        flush();
        reveal_round(reveals);
        if constexpr (Capture) log->frame("Charge & Reveal abilities",sides);
    }

    void fight() {
        Pair pair{sides[0].charge, sides[1].charge};
        Amount powers[] = {pair[0]->power(), pair[1]->power()};
        Pair gains{}, defeated_front{}, defeated_rear{};
        // Lock conditional outcomes before Fencer strips gear or a unit moves.
        for (int p = 0; p < 2; ++p) {
            Unit* u = pair[p];
            if (u->key() == OASIS_CARD_ID("Sump Underdog") && powers[p] < powers[1-p])
                gains[p] = u;
            if (u->key() == OASIS_CARD_ID("Dread-Mount")) {
                if (powers[1-p] < powers[p]) defeated_front[p] = pair[1-p];
                Unit* next = sides[1-p].top();
                if (next && next->power() < powers[p]) defeated_rear[p] = next;
            }
        }
        for (int p = 0; p < 2; ++p) {
            Unit* u = pair[p];
            Unit* target = pair[1-p];
            auto& deck = sides[p].deck;
            switch (u->key()) {
            case OASIS_CARD_ID("Fencer"):
                target->arm = 0;
                if (target->gear.size) {
                    result.discarded[target->map_id] = target->gear.names();
                    target->gear.size = 0;
                }
                if constexpr (Capture) log->note(u,target);
                break;
            case OASIS_CARD_ID("Shieldbreaker"): target->sh = 0; break;
            case OASIS_CARD_ID("Tactician"):
                if (deck.size() > 1) {
                    if constexpr (Capture) log->move(deck.front(),"back","deck","deck_bottom");
                    std::rotate(deck.begin(), deck.begin() + 1, deck.end());
                }
                break;
            case OASIS_CARD_ID("Sand Sailor"):
                if (std::any_of(deck.begin(), deck.end(), [](Unit* member) {
                        return member->key() != OASIS_CARD_ID("Sand Sailor");
                    })) {
                    deck.push_back(u);
                    sides[p].charge = nullptr;
                    if constexpr (Capture) log->move(u,"back","charge","deck_bottom");
                }
                break;
            }
        }
        for (Unit* u : gains) might(u, 2);
        for (int p = 0; p < 2; ++p)
            for (Unit* u : {defeated_front[p], defeated_rear[p]})
                if (u) {
                    u->damage = u->power();
                    if constexpr (Capture) log->note(pair[p],u);
                }
        if constexpr (Capture) log->frame("Before the fight",sides);
        if (!sides[0].charge || !sides[1].charge || pair[0]->dead() || pair[1]->dead()) return;

        for (int p = 0; p < 2; ++p) {
            Unit* u = pair[p];
            Side& enemy = sides[1-p];
            Unit* target = u->key() == OASIS_CARD_ID("Assassin") ? enemy.back() : enemy.charge;
            bool overrun = target == enemy.charge &&
                           (u->key() == OASIS_CARD_ID("Mounted Lancer") || u->gear.count(OASIS_CARD_ID("Lance")));
            hit(target, u->power(), u, true, u->gear.count(OASIS_CARD_ID("Battle Axe")) != 0,
                overrun ? enemy.top() : nullptr);
            Unit* other = sides[p].top();
            if (other && other->key() == OASIS_CARD_ID("Marksman"))
                hit(enemy.back(), other->power(), other, true);
        }
        flush();
        if constexpr (Capture) log->frame("Fight",sides);
    }

    void pass_blades(Unit* u) {
        if (u->key() == OASIS_CARD_ID("Spineless Recruit")) return;
        int blades = u->gear.count(OASIS_CARD_ID("Heirloom Blade"));
        if (!blades) return;
        Side& side = sides[u->owner];
        auto first = side.deck.begin();
        if (side.charge != u) first = std::find(first, side.deck.end(), u) + 1;
        for (auto it = first; blades && it != side.deck.end(); ++it) {
            Unit* ally = *it;
            if (ally->dying) continue;
            while (blades && ally->gear.size < ally->capacity()) {
                u->gear.pass_blade(ally->gear);
                if constexpr (Capture) log->note(u,ally,"Heirloom Blade");
                --blades;
            }
        }
    }

    Unit* replacement(Unit* u, const char* where, int index) {
        if (!u || !u->dying) return u;
        if (u->key() != OASIS_CARD_ID("Spineless Recruit")) return nullptr;
        Unit* token = spawn(Unit(OASIS_CARD_ID("Drifter"), u->owner, -1));
        token->arm = u->arm;
        token->sh = u->sh;
        token->gear = u->gear;
        u->gear.size = 0;
        if constexpr (Capture) {
            log->note(u,token);
            log->line(log->title(u)+" is replaced by 1 Drifter(s).");
            log->move(token,"arrive","new",where,index);
        }
        return token;
    }

    void defeats() {
        // All deaths are known before any transfer. A recipient must survive
        // this batch and be behind the original bearer, prior to replacements.
        for (Unit* u : dying) {
            ++result.losses[u->owner];
            Unit* killer = u->killer;
            if (killer && killer->owner != u->owner && killer->key() == OASIS_CARD_ID("Sellsword"))
                ++result.water[killer->owner];
            pass_blades(u);
        }
        Pair looters{};
        if constexpr (Capture) for (auto* u : dying) {
            const auto& side = sides[u->owner];
            const bool front = side.charge == u;
            int index = front ? 0 : int(std::find(side.deck.begin(),side.deck.end(),u)-side.deck.begin());
            log->move(u,"defeat",front ? "charge" : "deck","grave",index);
            log->line(log->title(u)+" is defeated.");
        }
        for (int p = 0; p < 2; ++p) {
            Side& side = sides[p];
            Unit* rear = side.top();
            if (rear && !rear->dying && rear->key() == OASIS_CARD_ID("Corpse Looter")) looters[p] = rear;
            side.charge = replacement(side.charge,"charge",0);
            int index = 0;
            for (Unit*& u : side.deck) {
                u = replacement(u,"deck",index);
                if (u) ++index;
            }
            auto& deck = side.deck;
            deck.erase(std::remove(deck.begin(), deck.end(), nullptr), deck.end());
        }
        if constexpr (Capture) {
            for (auto* u : dying) log->graves[u->owner].push_back(u);
            log->frame("Casualties",sides);
        }
        for (Unit* u : dying) {
            if (u->map_id >= 0) result.defeated_gear[u->map_id] = u->gear.names();
        }
        for (auto* looter : looters) if (looter) {
            Amount total = 0;
            for (auto* u : dying) total = add(total,u->arm);
            might(looter,total);
        }
        if constexpr (Capture) log->frame("When-defeated abilities",sides);
    }

    void casualties() {
        // These phases run once per boundary. Hits from a cascade of further
        // reveals can leave overrun or lethal damage for the next boundary.
        for (const Hit& h : spills) {
            Side& side = sides[h.target->owner];
            if (side.charge == h.target || side.in_deck(h.target)) damage(h,int(h.order));
        }
        spills.clear();
        if constexpr (Capture) log->frame("Overrun",sides);
        for (const Side& side : sides) {
            side.in_play([&](Unit* u) {
                if (u->lethal && !u->dead()) {
                    if constexpr (Capture) {
                        auto* source = log->lethal_sources.at(u);
                        log->note(source,u,source->key() == OASIS_CARD_ID("Executioner") ? nullptr : "Poison Oil");
                        log->line("Lethal defeats "+log->title(u)+".");
                    }
                    u->damage = u->power();
                }
                u->lethal = false;
            });
        }
        if constexpr (Capture) log->frame("Lethal",sides);
        for (const Side& side : sides) {
            side.in_play([&](Unit* u) {
                if (u->balm && !u->dead()) {
                    if constexpr (Capture) {
                        log->note(u,u,u->key() == OASIS_CARD_ID("Brawler") ? nullptr : "Healing Balm");
                        log->line(log->title(u)+" heals after surviving an attack.");
                    }
                    u->damage = (std::max)(Amount{0}, u->damage - u->balm);
                }
                u->balm = 0;
            });
        }
        if constexpr (Capture) log->frame("Survival heals",sides);
        for (int guard = 0; guard < 200; ++guard) {
            dying.clear();
            for (Side& side : sides) {
                Unit* c = side.charge;
                Unit* t = side.top();
                // A Medic can save its charger even if both were defeated.
                if (c && c->dead() && t && t->key() == OASIS_CARD_ID("Field Medic") && t->saves < t->value()) {
                    ++t->saves;
                    if constexpr (Capture) {
                        log->note(t,c);
                        log->move(c,"save","charge","deck_bottom");
                        log->line(log->title(t)+" saves "+log->title(c)+" and sends it to the back.");
                    }
                    side.charge = nullptr;
                    side.deck.push_back(c);
                    c->damage = 0;
                }
                side.in_play([this](Unit* u) {
                    if (u->dead()) {
                        u->dying = true;
                        dying.push_back(u);
                    }
                });
            }
            if (!dying.empty()) {
                defeats();
                continue;
            }
            if constexpr (Capture) log->frame("Saves",sides);
            Pair reveals = mark_reveals();
            if (!reveals[0] && !reveals[1]) break;
            hush(reveals);
            reveal_round(reveals);
            if constexpr (Capture) log->frame("Reveal abilities",sides);
        }
    }

    Result finish() {
        for (int p = 0; p < 2; ++p) {
            sides[p].in_play([this, p](Unit* u) {
                result.map_survivors[p].push_back({u->map_id, u->gear.names()});
            });
            result.left[p] = static_cast<int>(result.map_survivors[p].size());
        }
        if (result.left[0] && !result.left[1]) result.winner = 0;
        if (result.left[1] && !result.left[0]) result.winner = 1;
        if (result.winner >= 0) {
            result.reason = result.winner == 0 ? "You" : "Rival";
            result.reason += " won with " + std::to_string(result.left[result.winner]) + " units remaining.";
        } else {
            result.reason = result.left[0] ? "Stalemate after 300 steps."
                                           : "Both armies ran out at the same time.";
        }
        if constexpr (Capture) {
            log->prefix.clear();
            log->line(result.reason);
            log->frame("Result",sides,true);
        }
        return std::move(result);
    }

public:
    explicit Battle(Recorder* recorder) : log(recorder) {}
    Result run(const Prepared& input) {
        for (int p = 0; p < 2; ++p)
            for (const Unit& u : input.formations[p]) sides[p].deck.push_back(spawn(u));
        auto first = mark_reveals(true);
        if constexpr (Capture) log->frame("Battle start",sides,true);
        reveal_round(first);
        if constexpr (Capture) {
            log->frame("Battle start abilities",sides);
            log->prefix = "Start \xC2\xB7 ";
        }
        casualties();
        for (int step = 0; step < 300; ++step) {
            if (!sides[0].ahead() || !sides[1].ahead()) break;
            if constexpr (Capture) log->prefix = "Step "+std::to_string(step+1)+" \xC2\xB7 ";
            advance();
            casualties();
            if (sides[0].charge && sides[1].charge) {
                fight();
                casualties();
            }
        }
        return finish();
    }
};

}  // namespace detail

inline Result resolve(const Prepared& input) { return detail::Battle<false>{nullptr}.run(input); }
inline Result resolve(const Input& input) { return resolve(prepare(input)); }

inline Result resolve(const Input& input, Playback& frames) {
    detail::Recorder recording(frames);
    return detail::Battle<true>{&recording}.run(prepare(input));
}

}  // namespace oasis::combat
#undef OASIS_CARD_ID
