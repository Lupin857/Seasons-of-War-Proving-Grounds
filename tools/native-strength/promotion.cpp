// Compare activation with the original offline winner. Run with -DFROZEN
// against the archived plan headers to regenerate the independent control.
#include "native/map/session.hpp"
#ifdef FROZEN
#include "tools/native-strength/next.hpp"
#else
#include "native/ai/next.hpp"
#endif
#include <iostream>
using namespace oasis;
using Session=map::Session;
static Session::SearchReport winner(const map::Game& view,int seat) {
    ai::Next bot(view,seat);
    return {seat,bot.selected,std::move(bot.rows)};
}
int main() try {
    for(bool replay:{true,false}){
#ifdef FROZEN
        Session s(538733,10,replay?Session::HardPolicy::Reference:Session::HardPolicy::Current);
#else
        Session s(538733,10,replay?Session::HardPolicy::Reference:Session::HardPolicy::Current);
#endif
        if(!s.configure(0,"hard",false,true)||!s.configure(1,"hard"))return 1;
        const auto& g=s.state();
        int calls[2]{},steps=0,battles=0;
        while(g.winner<0){
            if(++steps>1000)return 2;
            if(g.phase==map::Battle)++battles;
            if(!replay && g.phase==map::Score)std::cout<<"score "<<g.round_number<<" "<<g.first_chooser()<<"\n";
            Session::SearchReport r;
            if(replay && g.phase!=map::Battle &&
                ai::decision_seat(g,s.formation_pending(0)?1:0)==1){
                Session::SearchReport check;
                s.choose(1,&check,winner);
                std::cout<<"M "<<check.rows.at(check.selected).tie<<"\n";
            }
#ifdef FROZEN
            if(!s.step(&r,replay?-1:1,replay?nullptr:winner))return 3;
#else
            if(!s.step(&r))return 3;
#endif
            if(r.seat>=0){
                ++calls[r.seat];
                std::cout<<(replay?"R ":"P ")<<r.seat<<" "<<r.rows.at(r.selected).tie<<"\n";
            }
            if(!replay && g.phase==map::Planning && g.first==g.active && g.stacks[0].empty())
                std::cout<<"planning "<<g.round_number<<" "<<g.active<<"\n";
        }
        std::cout<<"END "<<steps<<" "<<calls[0]<<" "<<calls[1]<<" "<<g.round_number<<" "<<battles<<" "<<g.scores[0]<<" "<<g.scores[1]<<"\n";
    }
    return 0;
}catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
