// Private native Map session bridge. Static ABI, per-match ownership.
#include "session.hpp"
#include "view.hpp"
#include "queries.hpp"
#include <mutex>
#include <cstring>
#define OASIS_PACKET_LIMIT 256
#define OASIS_CLASS "OasisMap"
#define OASIS_ENTRY oasis_map_init
#include "../packed_bridge.hpp"

namespace {
using namespace oasis;
struct Slot { map::Session session; int revision=0; };
std::mutex gate;
std::map<int,Slot> sessions;
int counter=0;
Packet response(int id,int revision,const ai::gd::Bytes& bytes={}){
    if(bytes.size()%4)throw std::logic_error("unaligned view");
    Packet p(2+bytes.size()/4);
    p[0]=id;p[1]=revision;
    if(!bytes.empty())std::memcpy(p.data()+2,bytes.data(),bytes.size());
    return p;
}
struct Input {
    const Word* words;
    Int left;
    int take(){
        if(left<=0)throw std::invalid_argument("truncated");
        --left;
        return *words++;
    }
    std::vector<int> ids(){
        int n=take();
        if(n<0||n>5||n>left)throw std::invalid_argument("ids");
        std::vector<int> out(words,words+n);
        words+=n;left-=n;
        return out;
    }
    ai::Lineup read_team(){
        int n=take();
        if(n<1||n>5)throw std::invalid_argument("lineup");
        ai::Lineup team;
        for(int i=0;i<n;i++){
            combat::Entry u;
            u.map_id=take();u.name=map::card_order.at(take());
            u.arm=take();u.sh=take();
            if(u.arm<0||u.arm>1000000||u.sh<0||u.sh>1000000)throw std::invalid_argument("tokens");
            for(auto item:ids())u.gear.push_back(map::card_order.at(item));
            team.push_back(std::move(u));
        }
        return team;
    }
};
Packet simulate(const Word* data,Int count){
    Input in{data,count};
    if(in.take()!=1)return {};
    int op=in.take();
    std::unique_lock<std::mutex> guard(gate);
    if(op==0){
        if(in.left!=3||sessions.size()>=64||counter>=INT32_MAX)return {};
        std::uint64_t seed=std::uint32_t(in.take());
        seed|=std::uint64_t(std::uint32_t(in.take()))<<32;
        int target=in.take();
        if(!seed||target<1||target>10000)return {};
        auto id=++counter;
        sessions.emplace(id,Slot{map::Session(seed,target)});
        return response(id,0);
    }
    int id=in.take(),revision=in.take();
    auto owner=sessions.find(id);
    if(owner==sessions.end())return {};
    auto& slot=owner->second;
    if(revision!=slot.revision)return {};
    if(op==1&&in.left==0){sessions.erase(owner);return response(id,revision);}
    if(revision==INT32_MAX)return {};
    if(op==2&&in.left==0)return response(id,revision,map::view_bytes(slot.session.state(),slot.session.frames(),slot.session.note()));
    if(op==12){
        const int kind=in.take(),a=in.take(),b=in.take(),c=in.take();
        auto ids=in.ids();
        if(in.left||kind<0||kind>15)return {};
        ai::gd::detail::Writer w;
        map::write_query(w,slot.session.state(),kind,a,b,c,ids);
        return response(id,revision,w.bytes);
    }
    if(op==13){
        ai::Lineup team;
        auto reason=map::EditReason::Invalid;
        try {
            const int source=in.take(),target=in.take(),item=in.take();
            team=in.read_team();
            if(!in.left&&!slot.session.formation_pending(0))
                reason=slot.session.state().edit_formation(team,source,target,item);
        } catch(const std::invalid_argument&) {
            // Truncated or malformed team.
        } catch(const std::out_of_range&) {
            // Unknown catalog index.
        }
        ai::gd::detail::Writer w;
        if(reason!=map::EditReason::Ok)w.put(int(reason));
        else{
            w.array_size(team.size());
            for(const auto& u:team){
                w.array_size(4);w.fields(u.map_id,u.arm,u.sh);w.list(u.gear);
            }
        }
        return response(id,revision,w.bytes);
    }
    // Work on a value copy outside the lock. A released or advanced match
    // discards the late result, even if it is still the same player's turn.
    auto trial=slot.session;
    guard.unlock();
    bool ok=false;
    if(op==3&&in.left==5){
        int seat=in.take(),level=in.take(),fast=in.take(),tree=in.take(),blocks=in.take();
        const char* levels[]={"easy","normal","hard"};
        if(level<0||level>2||(fast&~1)||(tree&~1))return {};
        ok=trial.configure(seat,levels[level],fast,tree,blocks);
    }else if(op==4&&in.left==0){
        ok=trial.step();
    }else if(op==5&&in.left==1){
        int seat=in.take();
        auto d=trial.choose(seat);
        if(d.action.kind.empty())return {};
        ai::gd::detail::Writer w;
        if(d.action.kind=="formation"){
            w.array_size(2);w.put("formation");w.array_size(d.lineup.size());
            for(auto& u:d.lineup){
                w.dictionary(u.gear.empty()?4:6);
                w.fields("name",u.name,"map_id",u.map_id,"arm",u.arm,"sh",u.sh);
                if(!u.gear.empty()){
                    w.put("gear");w.put(u.gear[0]);w.property("extra_gear");
                    w.array_size(u.gear.size()-1);
                    for(size_t j=1;j<u.gear.size();++j)w.put(u.gear[j]);
                }
            }
        }else w.option(d.action);
        guard.lock();
        auto live=sessions.find(id);
        if(live==sessions.end()||live->second.revision!=revision)return {};
        return response(id,revision,w.bytes);
    }else if(op==6){
        const char* kinds[]={"draft","plan","reveal","draw","buy","sell","sell_support","shift","move","pass","skip","deploy"};
        int seat=in.take(),kind=in.take();
        if(kind<0||kind>=int(std::size(kinds)))return {};
        ai::Action a{kinds[kind],in.take(),in.take()};
        if(kind==6)a.title=map::card_order.at(a.b);
        if(kind==8){a.ids=in.ids();a.keep=in.ids();}
        if(in.left||trial.state().phase==map::Score)return {};
        ok=trial.apply(seat,a);
    }else if(op==7){
        int chooser=in.take(),starter=in.take();
        auto ids=in.ids();
        if(in.left)return {};
        ok=trial.next_round(chooser,starter,ids);
    }else if(op==8||op==10){
        if(op==8){
            int seat=in.take();
            ok=trial.submit_formation(seat,in.read_team());
        }else{
            combat::Input teams;
            for(auto& team:teams.formations)team=in.read_team();
            if(in.left==1){
                int flag=in.take();
                if(flag&~1)return {};
                trial.set_capture(flag!=0);
            }
            ok=trial.enter_battle(teams);
        }
        if(in.left)return {};
    }else if(op==11&&in.left==1){
        int flag=in.take();
        if((flag&~1)||trial.state().phase==map::Battle)return {};
        trial.set_capture(flag!=0);
        ok=true;
    }else if(op==9&&in.left==3){
        int seat=in.take(),from=in.take(),to=in.take();
        ok=trial.reorder_support(seat,from,to);
    }
    if(!ok)return {};
    guard.lock();
    auto live=sessions.find(id);
    if(live==sessions.end()||live->second.revision!=revision)return {};
    live->second.session=std::move(trial);
    return response(id,++live->second.revision);
}
}
