// Untimed autonomous audit. Consume expectations only after the session acts.
#include "../map/session.hpp"
#include "../map/transcript.hpp"
namespace ai = oasis::ai;
using Writer = ai::gd::detail::Writer;

static void check(bool ok, const char* reason) {
    if (!ok) throw std::runtime_error(reason);
}
static void encode(Writer& w, const ai::Decision& row) {
    if (row.action.kind != "formation") return w.option(row.action);
    w.array_size(2); w.put("formation"); w.array_size(row.lineup.size());
    for (const auto& u : row.lineup) {
        w.dictionary(u.gear.empty() ? 4 : 6);
        w.fields("name",u.name,"map_id",u.map_id,"arm",u.arm,"sh",u.sh);
        if (u.gear.empty()) continue;
        w.property("gear"); w.put(u.gear.front());
        w.property("extra_gear"); w.array_size(u.gear.size()-1);
        for (std::size_t i = 1; i < u.gear.size(); ++i) w.put(u.gear[i]);
    }
}
int main(int argc, char** argv) {
    int calls[2]{}, work[2]{}, states = 0, battles = 0, automatic = 0, branches = 0;
    try {
        check(argc == 3 || argc == 4, "expected match.trace checkpoints.trace [dev-seed]");
        std::ifstream trace(argv[1]), oracle(argv[2]);
        for (auto* in : {&trace,&oracle}) in->exceptions(std::ios::badbit | std::ios::failbit);
    Session session(argc==4?std::stoi(argv[3]):538733,10,Session::HardPolicy::Reference);
        check(session.configure(0,"hard",false,true) && session.configure(1,"hard"),"policies");
        const Game& g=session.state();
        std::string tag;
        auto checkpoint = [&] {
            std::int64_t rng;
            int size;
            oracle >> tag >> rng >> size;
            auto values = extended(g);
            auto text = [&](const std::string& s) {
                values.push_back(int(s.size()));
                for(unsigned char ch : s) values.push_back(ch);
            };
            for(int i=0;i<3;++i) {
                text(g.field_names[i]);
                values.push_back(g.vp[i]);
            }
            values.push_back(int(g.round_points.size()));
            for(const auto& p:g.round_points) values.insert(values.end(),{p.at,p.seat,p.points});
            if(g.phase==Battle) {
                const auto& r=g.result;
                text(r.reason);
                for(int i:{0,1}) values.push_back(r.left[i]);
                auto equipment=[&](const auto& entries) {
                    values.push_back(int(entries.size()));
                    for(const auto& [id,names]:entries) {
                        values.insert(values.end(),{id,int(names.size())});
                        for(const auto& name:names) text(name);
                    }
                };
                equipment(r.defeated_gear);
                equipment(r.discarded);
            }
            check(tag == "S" && std::uint64_t(rng) == g.rng_state && size == int(values.size()), "state header");
            for (int i = 0; i < size; ++i) {
                int expected;
                oracle >> expected;
                if (values[i] != expected) throw std::runtime_error("state field " + std::to_string(i));
            }
            ++states;
        };
        auto choose = [&](int seat) {
            static const char* phases[]{"draft","planning","resolve","shop","move","score","produce_move","formation","battle"};
            const int before_round=g.round_number, before_phase=g.phase;
            Session::SearchReport report;
            check(session.step(&report) && report.seat==seat,"native decision");
            const auto& rows=report.rows;
            int actor, round, best, count;
            std::string phase, expected;
            trace >> tag >> actor >> round >> phase >> best >> count;
            check(tag=="R" && actor==seat && round==before_round && phase==phases[before_phase] &&
                  count==int(rows.size()) && best>=0 && best<count,"decision header");
            int selected;
            oracle >> tag >> actor >> selected >> expected;
            check(tag=="M" && actor==seat && selected==best && report.selected==best,"choice");
            Writer w;
            w.array_size(rows.size());
            for (const auto& row : rows) {
                std::array<std::int64_t,21> values;
                for (auto& value : values) trace >> value;
                check(values[0]==row.tie,"action tie");
                work[seat] += row.samples+row.probes;
                encode(w,row);
                ++branches;
            }
            const char* digits = "0123456789abcdef";
            std::string actual;
            for (int b : w.bytes) { actual += digits[b>>4]; actual += digits[b&15]; }
            check(actual == expected,"ordered menu bytes");
            ++calls[seat];
        };
        checkpoint();
        while (g.winner < 0) {
            if (g.phase == Formation) {
                choose(0);
                check(g.phase==Formation && session.formation_pending(0),"sealed lineup");
                choose(1);
                check(g.phase==Battle,"formation");
                checkpoint();
                check(session.step(),"battle");
                ++battles;
            } else if (g.phase == Score && g.first_chooser() < 0) {
                check(session.step(),"automatic starter");
                ++automatic;
            } else {
                const int actor=ai::decision_seat(g,-1);
                choose(actor);
            }
            checkpoint();
        }
        auto finish = [&](std::istream& in, std::initializer_list<int> values) {
            in >> tag;
            check(tag == "END","missing end");
            for (int value : values) { int x; in >> x; check(x==value,"totals"); }
            in >> std::ws;
            check(in.eof(),"trailing data");
        };
        finish(trace,{g.round_number,g.scores[0],g.scores[1],g.winner,calls[0],calls[1],work[0],work[1]});
        finish(oracle,{calls[0]+calls[1],states,battles});
        std::cout << "PASS " << calls[0]+calls[1] << " decisions, " << branches << " menu entries, "
                  << states << " states, " << battles << " battles, automatic starters " << automatic << "\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL after " << calls[0]+calls[1] << " decisions, " << states << " states: " << e.what() << "\n";
        return 1;
    }
}
