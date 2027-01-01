// Private offline records for tools/map_balance_insights.py. Feed only the
// default Session to both policies. Emit after the match, never into a view.
#include "../../native/map/session.hpp"
#include <charconv>
#include <chrono>
#include <iostream>
#include <sstream>
#include <stdexcept>

using namespace oasis;
using Clock = std::chrono::steady_clock;
using std::string;
using std::to_string;
using Rows = std::vector<string>;
using Report = map::Session::SearchReport;

static void require(bool value, const char* error) {
    if (!value) throw std::runtime_error(error);
}

static string quote(const string& value) {
    string out = "\"";
    for (unsigned char c : value) {
        require(c >= 32,"invalid control in catalog");
        if (c == '"' || c == '\\') out += '\\';
        out += char(c);
    }
    return out + '"';
}

template<typename Range, typename Encode>
static string array(const Range& values, Encode encode) {
    string out = "[";
    for (const auto& item : values) {
        if (out.size() > 1) out += ',';
        out += encode(item);
    }
    return out + ']';
}

static string rows(const Rows& values) {
    return array(values,[](const string& item) -> const string& {return item;});
}

template<typename Range>
static string numbers(const Range& values) {
    return array(values,[](auto n){return to_string(n);});
}

static string object(std::initializer_list<std::pair<string,string>> fields) {
    string out = "{";
    for (const auto& field : fields) {
        if (out.size() > 1) out += ',';
        out += quote(field.first) + ':' + field.second;
    }
    return out + '}';
}

static string lineup(const ai::Lineup& units) {
    return array(units,[](const combat::Entry& unit) {
        Rows extra;
        if (unit.gear.size()>1) extra.assign(unit.gear.begin()+1,unit.gear.end());
        return object({{"name",quote(unit.name)},{"map_id",to_string(unit.map_id)},
            {"arm",to_string(unit.arm)},{"sh",to_string(unit.sh)},
            {"gear",quote(unit.gear.empty() ? "" : unit.gear.front())},
            {"extra_gear",array(extra,quote)}});
    });
}

static const std::array<string,3> orders = {"Shop","Mobilize","Produce"};
static const std::array<string,8> phases = {"draft","planning","resolve","shop","move","score","produce_move","formation"};

static string command(const ai::Action& a) {
    Rows parts = {quote(a.kind)};
    if (a.kind == "move") {
        parts.push_back(numbers(a.ids));
        parts.push_back(numbers(a.keep));
    } else if (a.kind == "plan") {
        parts.push_back(quote(orders.at(a.a)));
        parts.push_back(to_string(a.b));
    } else if (a.kind != "pass" && a.kind != "skip") {
        parts.push_back(to_string(a.a));
        if (a.kind == "buy" || a.kind == "sell" || a.kind == "shift") parts.push_back(to_string(a.b));
        if (a.kind == "sell_support") parts.push_back(quote(a.title));
    }
    return rows(parts);
}

struct Cost {
    std::vector<long long> us;
    long long samples=0, probes=0, unresolved=0, branches=0;
    void add(const Report& r, long long micros) {
        us.push_back(micros);
        branches += r.rows.size();
        for (auto& d : r.rows) {
            samples += d.samples;
            probes += d.probes;
            unresolved += d.samples-d.terminal;
        }
    }
    string json() const {
        return object({{"decisions",to_string(us.size())},{"branches",to_string(branches)},
                       {"samples",to_string(samples)},{"probes",to_string(probes)},
                       {"unresolved",to_string(unresolved)},{"us",numbers(us)}});
    }
};

// Snapshot only what a decision can change before Session::step returns.
// Shop refills and triggered offers can overwrite the selected slot.
struct Before {
    map::Phase phase;
    int round, seat, at, water;
    std::array<int,2> scores;
    Rows offers, legal;
    std::vector<int> prices;
    explicit Before(const map::Game& g) : phase(g.phase), round(g.round_number), seat(g.active),
        at(g.order.at), water(g.water.at(g.active)), scores(g.scores) {
        if (phase == map::Draft) offers = g.draft;
        else if (phase == map::ShopVisit) offers = g.shop_offers();
        for (int i=0;i<int(offers.size());++i) {
            if (phase == map::ShopVisit) prices.push_back(g.shop_price(offers[i]));
            legal.push_back(phase == map::Draft || g.can_start_purchase(seat,i) ? "true" : "false");
        }
    }
};

struct Record {
    Rows actions, choices, purchases, draft, plans, battles, scoring;
    Cost costs[2];
    ai::Lineup first_commit;
    void decision(const Before& b, const ai::Action& a) {
        auto r = to_string(b.round), seat = to_string(b.seat), phase = quote(phases.at(b.phase));
        auto cmd = command(a);
        actions.push_back(rows({r,phase,seat,cmd}));
        if (a.kind == "plan")
            plans.push_back(object({{"round",r},{"seat",seat},{"action",quote(orders.at(a.a))},{"at",to_string(a.b)}}));
        bool pick = a.kind == "draft" || a.kind == "buy";
        if (pick) {
            require(b.legal.at(a.a) == "true","illegal pick");
            auto card = quote(b.offers.at(a.a));
            if (a.kind == "draft") draft.push_back(object({{"seat",seat},{"card",card}}));
            else purchases.push_back(object({{"seat",seat},{"card",card},{"round",r},
                {"price",to_string(b.prices.at(a.a))},{"at",to_string(b.at)}}));
        }
        if (pick || (!b.offers.empty() && (a.kind == "pass" || a.kind == "skip" ||
                                           a.kind == "sell" || a.kind == "sell_support")))
            choices.push_back(object({{"seat",seat},{"round",r},{"phase",phase},{"offers",array(b.offers,quote)},
                {"prices",numbers(b.prices)},{"water",to_string(b.water)},{"scores",numbers(b.scores)},
                {"legal",rows(b.legal)},{"action",cmd}}));
    }

    void step(map::Session& session) {
        const auto& g = session.state();
        Before b(g);
        bool starter = b.phase == map::Score;
        int actor = starter ? g.first_chooser() : b.phase == map::Battle ? -1 :
            b.phase == map::Formation ? int(session.formation_pending(0)) : b.seat;
        if (starter) actions.push_back(rows({to_string(b.round),quote("recover"),numbers(ai::recovery_choices(g))}));
        Report report;
        auto start = Clock::now();
        require(session.step(&report),"rejected step");
        auto micros = std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count();
        require(report.seat == actor,"incorrect actor");
        if (actor >= 0) {
            const auto& d = report.rows.at(report.selected);
            costs[actor].add(report,micros);
            if (b.phase == map::Formation) {
                if (actor == 0) first_commit = d.lineup;
                else {
                    require(!first_commit.empty() && !d.lineup.empty() && g.phase == map::Battle,"formation mismatch");
                    actions.push_back(rows({to_string(b.round),quote("formation"),rows({lineup(first_commit),lineup(d.lineup)})}));
                    first_commit.clear();
                    battles.push_back(object({{"round",to_string(b.round)},{"at",to_string(g.battle.at)},
                        {"attacker",to_string(g.battle.attacker)},{"winner",to_string(g.result.winner)}}));
                }
            } else if (!starter) decision(b,d.action);
        }
        if (starter) actions.push_back(rows({to_string(b.round),quote("starter"),to_string(actor),to_string(g.first)}));
        if (g.phase == map::Score && !starter) {
            string awards = array(g.round_points,[](const map::RoundPoint& p) {
                return object({{"at",to_string(p.at)},{"seat",to_string(p.seat)},{"points",to_string(p.points)}});
            });
            scoring.push_back(object({{"round",to_string(g.round_number)},{"first",to_string(g.first)},
                {"scores",numbers(g.scores)},{"water",numbers(g.water)},{"fields",awards}}));
        }
    }

    string json(int seed, const map::Game& g, int steps, double seconds) const {
        require(g.phase == map::Score && g.winner >= 0 && g.winner < 2 &&
                g.scores[g.winner] >= g.target && g.scores[g.winner] > g.scores[1-g.winner] &&
                int(scoring.size()) == g.round_number && first_commit.empty(),"incomplete match");
        return object({{"policy",quote(ai::ActiveHard::policy_id)},{"seed",to_string(seed)},{"goal",to_string(g.target)},{"swap","false"},
            {"seats",rows({quote("hard"),quote("hard")})},{"budgets","[1,1]"},{"error",quote("")},
            {"winner",to_string(g.winner)},{"scores",numbers(g.scores)},{"rounds",to_string(g.round_number)},
            {"margin",to_string(g.scores[g.winner]-g.scores[1-g.winner])},{"fields",array(g.field_names,quote)},
            {"draft",rows(draft)},{"orders",rows(plans)},{"purchases",rows(purchases)},
            {"choices",rows(choices)},{"scoring",rows(scoring)},{"battles",rows(battles)},{"actions",rows(actions)},
            {"steps",to_string(steps)},{"decisions",to_string(costs[0].us.size()+costs[1].us.size())},
            {"costs",rows({costs[0].json(),costs[1].json()})},{"seconds",to_string(seconds)}});
    }
};

int main(int argc,char** argv) try {
    if (argc != 2) return 2;
    if (string(argv[1])=="--policy") { std::cout << ai::ActiveHard::policy_id << "\n"; return 0; }
    int seed = 0;
    string input = argv[1];
    auto last = input.data()+input.size();
    auto parsed = std::from_chars(input.data(),last,seed);
    if (parsed.ec != std::errc{} || parsed.ptr != last || seed <= 0) return 2;
    map::Session session(seed,10);
    Record record;
    int steps = 0;
    auto start = Clock::now();
    while (session.state().winner < 0) {
        require(++steps <= 4000 && session.state().round_number <= 100,"match limit");
        record.step(session);
    }
    double seconds = std::chrono::duration<double>(Clock::now()-start).count();
    std::cout << record.json(seed,session.state(),steps,seconds) << '\n';
    return std::cout ? 0 : 1;
} catch (const std::exception& e) {
    std::cerr << e.what() << '\n';
    return 1;
}
