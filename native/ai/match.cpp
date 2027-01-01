#include "../map/session.hpp"
#include <fstream>
#include <iostream>
#include <chrono>
using namespace oasis;
using namespace oasis::ai;
struct Record{
    int seat,round,phase,best;
    std::vector<Decision> rows;
};
static const char* phases[]={"draft","planning","resolve","shop","move","score","produce_move","formation","battle"};
int main(int argc,char** argv)try{
    if(argc<2||argc>3)return 2;
    const bool tree_only=std::string(argv[1])=="--tree";
    const bool hard_only=std::string(argv[1])=="--hard";
    const bool compare=!tree_only&&!hard_only;
    const auto seed=argc==3?std::stoi(argv[2]):538733;
    map::Session game(seed,10,compare?map::Session::HardPolicy::Reference:map::Session::HardPolicy::Current);
    if(!game.configure(0,"hard",false,!hard_only)||!game.configure(1,"hard",false,tree_only))return 2;
    const auto& g=game.state();
    int calls[2]={},work[2]={},battles=0;
    std::vector<Record> records;
    std::array<std::vector<double>,2> times;
    const auto start=std::chrono::steady_clock::now();
    int steps=0;
    while(g.winner<0){
        if(++steps>4000||g.round_number>100)throw std::runtime_error("match limit");
        const int phase=g.phase,round=g.round_number;
        const bool automatic=phase==map::Battle||(phase==map::Score&&g.first_chooser()<0);
        map::Session::SearchReport report;
        const auto tick=std::chrono::steady_clock::now();
        if(!game.step(&report))throw std::runtime_error("session rejected action");
        const auto elapsed=std::chrono::duration<double>(std::chrono::steady_clock::now()-tick).count();
        if(phase==map::Battle)++battles;
        if(automatic){
            if(report.seat!=-1)throw std::runtime_error("unexpected search");
            continue;
        }
        const int actor=report.seat;
        if(actor<0||actor>1||report.selected<0||report.selected>=int(report.rows.size()))
            throw std::runtime_error("invalid decision report");
        times[actor].push_back(elapsed);
        for(auto& d:report.rows)work[actor]+=d.samples+d.probes;
        ++calls[actor];
        records.push_back({actor,round,phase,report.selected,std::move(report.rows)});
    }
    const double seconds=std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count();
    for(int i:{0,1}){
        auto& series=times[i];
        if(series.empty())return 2;
        std::sort(series.begin(),series.end());
        std::cout<<"SEAT "<<i<<" seconds "<<std::accumulate(series.begin(),series.end(),0.)
                 <<" p95_ms "<<1000*series.at(size_t(std::ceil(.95*series.size()))-1)<<"\n";
    }
    std::cout<<"NATIVE seed "<<seed<<" seconds "<<seconds<<" rounds "<<g.round_number<<" scores "<<g.scores[0]<<" "<<g.scores[1]<<" battles "<<battles<<" calls "<<calls[0]<<" "<<calls[1]<<" work "<<work[0]<<" "<<work[1]<<"\n";
    // The transcript is opened only after native play has finished.
    if(!compare)return 0;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit|std::ios::failbit);
    int j=0,branches=0;
    for(auto& rec:records){
        std::string tag,phase;
        int seat,round,best,n;
        in>>tag>>seat>>round>>phase>>best>>n;
        if(tag!="R"||seat!=rec.seat||round!=rec.round||phase!=phases[rec.phase]||int(rec.rows.size())!=n){
            std::cerr<<"header divergence at decision "<<j<<" phase "<<phase<<" native "<<phases[rec.phase]<<"\n";return 1;
        }
        for(int i=0;i<n;++i){
            auto& d=rec.rows[i];
            std::int64_t values[]={d.tie,d.samples,d.wins,d.terminal,d.quick,d.loss,d.deep,d.deep_wins,d.probes,d.hits,d.replies,d.adaptations,d.follow,d.tree_steps,d.tree_depth,d.tree_reserve,d.work,d.pass_probes,d.gear_combats,d.deep_quick,d.deep_loss};
            int f=0;
            for(auto value:values){
                std::int64_t expected;in>>expected;
                if(expected!=value){
                    std::cerr<<"decision "<<j<<" seat "<<seat<<" phase "<<phase<<" row "<<i<<" field "<<f<<" expected "<<expected<<" got "<<value<<" best "<<best<<" native "<<rec.best<<"\n";return 1;
                }
                ++f;
            }
            ++branches;
        }
        if(best!=rec.best)throw std::runtime_error("choice at "+std::to_string(j));
        ++j;
    }
    std::string tag;in>>tag;
    if(tag!="END")return 2;
    for(int value:{g.round_number,g.scores[0],g.scores[1],g.winner,calls[0],calls[1],work[0],work[1]}){
        int expected;in>>expected;if(expected!=value)return 1;
    }
    in>>std::ws;
    if(!in.eof())return 2;
    std::cout<<"PASS autonomous match "<<j<<" decisions "<<branches<<" branches\n";
}catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<"\n";return 1;}
