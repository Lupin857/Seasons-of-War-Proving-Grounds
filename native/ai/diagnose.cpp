#include "../map/deal.hpp"
#include "tree.hpp"
#include <fstream>
using namespace oasis;
int main(int argc,char** argv){
    if(argc!=4)return 2;
    auto g=map::deal(538733);
    int target=std::stoi(argv[1]);
    std::ifstream log(argv[2]);
    std::ofstream out(argv[3]);
    std::string line;
    ai::Lineup first;
    for(int j=0;j<=target;++j){
        if(g.phase==map::Score&&g.first_chooser()<0&&!g.next_round(-1,-1,ai::recovery_choices(g)))return 3;
        int seat,round,best,n;std::string tag,phase;
        if(!(log>>tag>>seat>>round>>phase>>best>>n)||tag!="R"||g.round_number!=round)return 4;
        if(j==target){
            if(seat!=0)return 5;
            ai::Tree check(g,seat,1,&out);
            return 0;
        }
        for(int i=0;i<=n;++i)std::getline(log,line);
        auto options=ai::menu(g,seat,std::max(1,round),seat==0);
        if(int(options.size())!=n)return 6;
        if(g.phase==map::Formation){
            if(seat==0)first=options.at(best).lineup;
            else if(!ai::settle(g,first,options.at(best).lineup))return 7;
        }else if(!ai::apply(g,options.at(best).action))return 8;
    }
}
