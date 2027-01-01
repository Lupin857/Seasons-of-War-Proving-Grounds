#include "variant.hpp"
#include "pcg.hpp"
#include <fstream>
#include <iostream>
using namespace oasis::ai;
using namespace oasis::ai::gd;

int main(int argc, char** argv) {
    int count = 0, streams = 0;
    try {
        if (argc != 2) throw std::runtime_error("expected hash.trace");
        std::ifstream in(argv[1]);
        in.exceptions(std::ios::badbit | std::ios::failbit);
        auto verify = [&](Hash h) {
            Word expected;
            std::string hex;
            in >> expected >> hex;
            ++count;
            if (h.value != expected) throw std::runtime_error("hash " + std::to_string(h.value) +
                                                               " expected " + std::to_string(expected));
        };
        for (Hash h : std::vector<Hash>{false,true,0,1,-1,4294967295LL,4294967297LL,-2147483649LL,
             "","Formation","Namak River",u8"é🐪",array({}),array({1,true,"x"})}) verify(h);
        DictionaryHash d, other;
        verify(d.token());
        d.add("a",2); d.add("b",true); verify(d.token());
        other.add("b",true); other.add("a",2); verify(other.token());
        Bytes bytes{0,255,1,2,3,4,5,6};
        for (int n = 0; n <= 8; ++n) verify(Bytes(bytes.begin(),bytes.begin()+n));
        auto action = [&](Hash h) { verify(h); verify(array({1,5,h})); };
        for (const auto& a : std::vector<Action>{
            {"starter",0},{"draft",2},{"plan",1,2},{"reveal",1},{"deploy",-1},{"draw",1},
            {"shift",7,3},{"buy",3,-1},{"skip"},{"sell",4},{"sell_support",0,-1,"The Fence"},
            {"pass"},{"move",-1,-1,{},{3,5}},{"move",-1,-1,{},{2,3},{4,5,7,2,3}}}) action(a);
        action(formation_action({{-1,"Drifter",0,2,{}},
            {7,"Master Swordsman",3,0,{"Katana","Buckler","War Horn"}},{2,"Slinger",0,0,{"Katana"}}}));
        for (int viewer : {0,1}) for (int trial = 0; trial < 256; ++trial) for (int seat : {0,1}) {
            Word key, seed, first;
            int index;
            in >> key >> seed >> first >> index;
            Word root = hash_array({viewer,5,trial});
            Word stream = hash_array({root,seat});
            Pcg rng(stream);
            if (root != key || stream != seed || rng.next() != first || rng.index(17) != index)
                throw std::runtime_error("rollout stream");
            ++streams;
        }
        std::string tag;
        in >> tag >> std::ws;
        if (tag != "END" || !in.eof()) throw std::runtime_error("trailing records");
        std::cout << "PASS Godot hashes " << count << " values, " << streams << " streams\n";
    } catch (const std::exception& e) {
        std::cerr << "FAIL value " << count << " stream " << streams << ": " << e.what() << "\n";
        return 1;
    }
}
