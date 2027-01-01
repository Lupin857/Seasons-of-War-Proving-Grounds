#include "../../native/map/session.hpp"
#include "../../native/ai/challenger.hpp"
#ifdef OASIS_NEXT
#include "../../native/ai/next.hpp"
#endif
#include <chrono>
#include <iostream>
#include <iomanip>
using namespace oasis;
using Clock=std::chrono::steady_clock;
using Report=map::Session::SearchReport;
static Report challenger(const map::Game& view,int seat) {
#ifdef OASIS_NEXT
    ai::Next bot(view,seat);
#else
    ai::Challenger bot(view,seat);
#endif
    return {seat,bot.selected,std::move(bot.rows)};
}
struct Cost {
    std::vector<long long> us;
    long long samples=0,probes=0,unresolved=0;
    void add(const Report& r,Clock::time_point start){
        us.push_back(std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count());
        for(const auto& d:r.rows){
            samples+=d.samples;
            probes+=d.probes;
            unresolved+=d.samples-d.terminal;
        }
    }
    void print(){
        std::cout<<"{\"samples\":"<<samples<<",\"probes\":"<<probes<<",\"unresolved\":"<<unresolved<<",\"us\":[";
        for(size_t i=0;i<us.size();++i)std::cout<<(i?",":"")<<us[i];
        std::cout<<"]}";
    }
};
int main(int argc,char** argv) try {
#ifdef OASIS_NEXT
    const char* matchup="next-vs-promoted";
#else
    const char* matchup="promoted-vs-reference";
#endif
    if(argc==2&&std::string(argv[1])=="--matchup"){std::cout<<matchup<<"\n";return 0;}
    if(argc!=3)return 2;
    const int seed=std::stoi(argv[1]),seat=std::stoi(argv[2]);
    if(seed<=0||seat< -1||seat>1)return 2;
#ifdef OASIS_NEXT
    map::Session game(seed,10,map::Session::HardPolicy::Promoted);
#else
    map::Session game(seed,10,map::Session::HardPolicy::Reference);
#endif
    const auto& g=game.state();
    Cost costs[2];
    int steps=0;
    const auto start=Clock::now();
    while(g.winner<0){
        if(++steps>4000||g.round_number>100)throw std::runtime_error("match limit");
        Report r;
        const bool automatic=g.phase==map::Battle||(g.phase==map::Score&&g.first_chooser()<0);
        const auto tick=Clock::now();
        if(!game.step(&r,seat,seat<0?nullptr:challenger))throw std::runtime_error("illegal move");
        if(automatic){
            if(r.seat!=-1)throw std::runtime_error("automatic action searched");
            continue;
        }
        if(r.seat<0||r.seat>1||r.selected<0||r.selected>=int(r.rows.size()))throw std::runtime_error("invalid report");
        costs[r.seat].add(r,tick);
    }
    auto elapsed=std::chrono::duration<double>(Clock::now()-start).count();
    if(g.winner>1||g.scores[g.winner]<10||costs[0].us.empty()||costs[1].us.empty())return 3;
    std::cout<<std::setprecision(10)<<"{\"seed\":"<<seed<<",\"candidateSeat\":"<<seat<<",\"goal\":10,\"winner\":"<<g.winner
             <<",\"matchup\":\""<<matchup<<"\",\"seconds\":"<<elapsed<<",\"rounds\":"<<g.round_number<<",\"scores\":["<<g.scores[0]<<","<<g.scores[1]<<"],\"costs\":[";
    costs[0].print();std::cout<<",";costs[1].print();std::cout<<"]}\n";
    return 0;
}catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
