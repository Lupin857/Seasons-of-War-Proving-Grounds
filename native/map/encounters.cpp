#include "transcript.hpp"

#include "../ai/actions.hpp"
#include "../ai/formation.hpp"
#include "../ai/position.hpp"
namespace bot=oasis::ai;
Vec encode(const bot::Action& a){
    static const std::vector<std::string> kinds{"starter","draft","plan","reveal","shift","deploy","draw","buy","pass","skip","sell","sell_support","move"};
    Vec v{int(std::find(kinds.begin(),kinds.end(),a.kind)-kinds.begin())};
    if(a.kind=="move"){
        v.push_back(int(a.ids.size()));
        v.insert(v.end(),a.ids.begin(),a.ids.end());
        v.insert(v.end(),a.keep.begin(),a.keep.end());
    }else if(a.kind!="pass"&&a.kind!="skip"){
        v.push_back(a.a);
        if(a.kind=="sell_support")v.push_back(int(std::find(card_order.begin(),card_order.end(),a.title)-card_order.begin()));
        else if(a.kind=="plan"||a.kind=="buy"||a.kind=="shift")v.push_back(a.b);
    }
    return v;
}

int main(int argc,char** argv) try {
    if(argc!=2)return 2;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit|std::ios::failbit);
    std::string line;std::getline(in,line);
    std::string header="T ";
    for(auto& n:card_order)header+=n+"|";
    header.pop_back();
    if(line!=header)return 2;
    auto count=[&](int max){int i;in>>i;if(i<0||i>max)throw std::runtime_error("length");return i;};
    int steps=0,battles=0,menus=0,worlds=0,lineups=0;
    for(int seed=1;seed<=24;seed++){
        Game g;
        int key;
        read_deal(in,g,&key);
        if(key!=seed)return 2;
        char tag;
        for(int step=0;(in>>tag)&&tag!='E';step++){
            if(tag=='M'){
                auto menu=bot::choices(g,count(1));
                int n=count(100000);
                if(int(menu.size())!=n){std::cerr<<"menu count "<<seed<<" step "<<step<<" got "<<menu.size()<<" expected "<<n<<"\n";return 1;}
                for(const auto& a:menu){
                    Vec expected(count(100)); for(auto& x:expected)in>>x;
                    if(encode(a)!=expected){std::cerr<<"menu "<<seed<<" step "<<step<<" "<<a.kind<<"\n";return 1;}
                    Game copy=g;
                    if(!bot::apply(copy,a)){std::cerr<<"invalid "<<a.kind<<" seed "<<seed<<" step "<<step<<"\n";return 1;}
                }
                ++menus;continue;
            }
            if(tag=='W'){
                int seat,key;std::int64_t rng;
                in>>seat>>key>>rng;
                Vec expected(count(8192));for(auto& x:expected)in>>x;
                auto world=bot::sample_game(bot::observe(g,seat),key);
                auto got=extended(world);
                if(world.rng_state!=std::uint64_t(rng)||got!=expected){
                    auto pos=std::mismatch(got.begin(),got.end(),expected.begin(),expected.end()).first-got.begin();
                    std::cerr<<"sample seed "<<seed<<" step "<<step<<" seat "<<seat<<" phase "<<g.phase<<" field "<<pos<<"\n";return 1;
                }
                ++worlds;continue;
            }
            if(tag=='L'){
                int seat=count(1);
                auto options=bot::formations(g,seat);
                if(int(options.size())!=count(10000)){std::cerr<<"formation menu size seed "<<seed<<" step "<<step<<"\n";return 1;}
                for(const auto& team:options){
                    if(int(team.size())!=count(5))return 1;
                    for(const auto& u:team){
                        int id,at,a,b;in>>id>>at>>a>>b;
                        std::vector<std::string> gear;
                        for(int i=count(3);i>0;i--){int card;in>>card;gear.push_back(card_order.at(card));}
                        if(u.map_id!=id||u.name!=card_order.at(at)||u.arm!=a||u.sh!=b||u.gear!=gear){
                            std::cerr<<"formation seed "<<seed<<" step "<<step<<" seat "<<seat<<"\n";return 1;
                        }
                    }
                }
                ++lineups;continue;
            }
            bool ok=false;
            if(tag=='S'){
                Command c{};bool expected;
                in>>c.op>>c.a>>c.b>>c.c>>expected;
                ok=c.apply(g)==expected;
            }else if(tag=='B'){
                oasis::combat::Input input;
                for(auto& army:input.formations){
                    army.resize(count(5));
                    for(auto& u:army){
                        int id;in>>u.map_id>>id>>u.arm>>u.sh;u.name=card_order.at(id);
                        for(int j=count(3);j>0;--j){in>>id;u.gear.push_back(card_order.at(id));}
                    }
                }
                ok=g.enter_battle(input);++battles;
            }else if(tag=='F')ok=g.finish_battle();
            else if(tag=='N'){
                int chooser,starter;in>>chooser>>starter;
                Vec keep(count(5));for(auto& x:keep)in>>x;
                ok=g.next_round(chooser,starter,keep);
            }else return 2;
            ++steps;
            Vec expected(count(8192));for(auto& x:expected)in>>x;
            auto got=extended(g);
            if(!ok||got!=expected){
                auto k=size_t(std::mismatch(got.begin(),got.end(),expected.begin(),expected.end()).first-got.begin());
                std::cerr<<"seed "<<seed<<" step "<<step<<" op "<<tag<<" success "<<ok<<" field "<<k
                    <<" values "<<(k<got.size()?got[k]:-999)<<" expected "<<(k<expected.size()?expected[k]:-999)<<"\n";
                return 1;
            }
        }
        if(g.winner<0)return 1;
    }
    in>>std::ws;
    if(!in.eof()||!battles||lineups!=2*battles||worlds<lineups||menus<steps)return 1;
    std::cout<<"PASS contested games 24 battles "<<battles<<" steps "<<steps<<" menus "<<menus<<" samples "<<worlds<<" lineups "<<lineups<<"\n";
}catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
