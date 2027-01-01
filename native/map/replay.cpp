#include "transcript.hpp"
int main(int argc,char** argv) try {
    bool shop=argc==3 && std::string(argv[2])=="--shop";
    if(argc!=2&&!shop)return 2;
    std::ifstream in(argv[1]);
    in.exceptions(std::ios::badbit|std::ios::failbit);
    std::string line;
    std::getline(in,line);
    if(line.substr(0,2)!="T ")return 2;
    std::istringstream names(line.substr(2));
    std::vector<std::string> titles;
    while(std::getline(names,line,'|'))titles.push_back(line);
    if(titles!=card_order)throw std::runtime_error("catalog mismatch");
    std::vector<Replay> cases;
    int count=0,rejected=0;
    for(int n=0;n<(shop?32:16);n++){
        char tag;
        int seed,len;
        Replay r;
        read_deal(in,r.start,&seed);
        Game g=r.start;
        while((in>>tag)&&tag=='S'){
            Command cmd{};
            bool ok;
            in>>cmd.op>>cmd.a>>cmd.b>>cmd.c>>ok>>len;
            if(len<0||len>8192)return 2;
            Vec expected(len);
            for(auto& x:expected)in>>x;
            bool actual=cmd.apply(g);
            auto v=snapshot(g,titles);
            if(actual!=ok||v!=expected){
                auto k=std::mismatch(v.begin(),v.end(),expected.begin(),expected.end()).first-v.begin();
                std::cerr<<"Mismatch seed "<<seed<<" step "<<r.commands.size()<<" op "<<cmd.op<<" field "<<k
                         <<" got "<<(size_t(k)<v.size()?v[k]:-999)<<" expected "<<(size_t(k)<expected.size()?expected[k]:-999)<<"\n";
                return 1;
            }
            ++count;
            rejected+=!ok;
            r.commands.push_back(cmd);
        }
        if(tag!='E'||(!shop && g.winner!=n%2)||(shop && g.round_number!=6 && g.winner<0))return 1;
        cases.push_back(std::move(r));
    }
    in>>std::ws;
    if(!in.eof())return 2;
    if(shop){
        std::cout<<"PASS Shop scenarios "<<cases.size()<<" steps "<<count<<" rejected "<<rejected<<"\n";
        return 0;
    }
    using Clock=std::chrono::steady_clock;
    for(int t=0;t<6;t++){
        Clock::duration elapsed{};
        for(int repeat=0;repeat<100;repeat++)for(auto& r:cases){
            Game g=r.start;
            auto start=Clock::now();
            for(auto& c:r.commands)c.apply(g);
            elapsed+=Clock::now()-start;
            if(g.winner<0)return 1;
        }
        std::cout<<"CPP_US "<<std::chrono::duration<double,std::micro>(elapsed).count()/100<<"\n";
    }
    std::cout<<"PASS games "<<cases.size()<<" steps "<<count<<" rejected "<<rejected<<"\n";
} catch(const std::exception& e){std::cerr<<e.what()<<"\n";return 1;}
