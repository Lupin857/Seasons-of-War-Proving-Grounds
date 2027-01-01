#include "../map/deal.hpp"
#include "hard.hpp"
#include <fstream>
#include <iostream>
#include <chrono>
using namespace oasis;
int main(int argc,char** argv)try{
    if(argc!=2)return 2;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit|std::ios::failbit);
    std::string tag;
    int total=0,failures=0,branches=0,cache_errors=0;
    auto start=std::chrono::steady_clock::now();
    map::Game g;
    while((in>>tag)&&tag=="R"){
        int seed,step,best,count;
        in>>seed>>step>>best>>count;
        if(!step)g=map::deal(seed);
        ai::Hard h(g);
        if(int(h.rows.size())!=count)throw std::runtime_error("row count");
        for(int i=0;i<count;++i){
            auto& d=h.rows[i];
            int field=0;
            std::int64_t values[]={d.tie,d.samples,d.wins,d.terminal,d.quick,d.loss,d.deep,d.deep_wins,d.probes,d.hits,d.replies,d.adaptations,d.follow};
            for(auto got:values){
                std::int64_t expected;
                in>>expected;
                if(expected!=got){
                    if(field==8||field==9)++cache_errors;
                    else if(++failures<=4)std::cerr<<"seed "<<seed<<" step "<<step<<" row "<<i<<" field "<<field<<" expected "<<expected<<" got "<<got<<"\n";
                }
                ++field;
            }
            ++branches;
        }
        if(best!=h.selected)++failures;
        if(!ai::apply(g,h.rows.at(best).action))throw std::runtime_error("illegal");
        ++total;
    }
    in>>std::ws;
    if(tag!="END"||total!=12||!in.eof())return 2;
    std::cout<<(failures||cache_errors?"FAIL":"PASS")<<" hard decisions "<<total<<" branches "<<branches<<" mismatches "<<failures<<" cache differences "<<cache_errors<<" seconds "<<std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count()<<"\n";
    return failures||cache_errors?1:0;
}catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
