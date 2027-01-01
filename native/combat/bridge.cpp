// Offline Godot 4.6.2 Windows x64 bridge. Both formations have already
// committed. No sampling, legal choices, scoring or combat logic lives here.
#include "resolver.hpp"
#define OASIS_PACKET_LIMIT (2+2*5*(5+3))
#define OASIS_ENTRY oasis_combat_init
#define OASIS_CLASS "OasisCombat"
#include "../packed_bridge.hpp"
namespace {
namespace combat = oasis::combat;
struct Reader {
    const Word* data;
    Int remaining;
    Word next() {
        if(remaining<=0) throw std::invalid_argument("truncated packet");
        --remaining;
        return *data++;
    }
    int bounded(int max) {
        int n=next();
        if(n<0 || n>max) throw std::invalid_argument("out of range");
        return n;
    }
    const char* card(bool gear) {
        const auto& c=combat::catalog[bounded(static_cast<int>(std::size(combat::catalog))-1)];
        if(c.gear!=gear) throw std::invalid_argument("wrong card type");
        return c.name;
    }
};

Packet simulate(const Word* data,Int count) {
    Reader reader{data,count};
    combat::Input input;
    for(auto& side:input.formations) {
        const int n=reader.bounded(5);
        side.reserve(n);
        for(int i=0;i<n;++i) {
            auto& unit=side.emplace_back();
            unit.map_id=reader.next();
            unit.name=reader.card(false);
            unit.arm=reader.next();
            unit.sh=reader.next();
            for(int j=reader.bounded(3);j>0;--j) unit.gear.emplace_back(reader.card(true));
        }
    }
    if(reader.remaining!=0) throw std::invalid_argument("extra input");
    const auto result=combat::resolve(input);
    Packet out{result.winner,result.left[0],result.left[1],result.water[0],result.water[1],
        result.losses[0],result.losses[1]};
    out.reserve(64);
    auto append=[&](int id,const combat::Gear& gear) {
        out.push_back(id);
        out.push_back(static_cast<Word>(gear.size()));
        for(const auto& slot:gear) out.push_back(combat::detail::id(slot));
    };
    for(const auto& side:result.map_survivors) {
        out.push_back(static_cast<Word>(side.size()));
        for(const auto& unit:side) append(unit.map_id,unit.gear);
    }
    for(const auto* group:{&result.defeated_gear,&result.discarded}) {
        out.push_back(static_cast<Word>(group->size()));
        for(const auto& entry:*group) append(entry.first,entry.second);
    }
    return out;
}

}
