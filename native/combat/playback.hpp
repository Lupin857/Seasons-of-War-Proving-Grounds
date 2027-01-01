#pragma once
#include <array>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

namespace oasis::combat {

// Map uses single-level fighters and no caravan miracles. The adapter can
// supply the constant level 1 and empty miracle slots for those legacy fields.
using Gear = std::vector<std::string>;
struct UnitSnapshot {
    int uid, map_id;
    std::string name, copy;
    std::int64_t pow, dmg, arm, sh;
    Gear gear;
};
struct Snapshot {
    std::optional<UnitSnapshot> charge;
    std::vector<UnitSnapshot> deck, grave;
};
struct Event {
    std::string kind;
    int from_uid, to_uid;
    std::int64_t value;
    std::string text;
};
struct Movement {
    int uid, seat;
    std::string kind, from, to;
    int index;
};
struct Note {
    std::string source;
    int uid, seat;
    std::vector<int> targets;
    std::string kind, copy;
};
struct Frame {
    std::string label, kind;
    std::vector<std::string> lines;
    std::vector<Event> events;
    std::vector<Movement> moves;
    std::vector<Note> notes;
    std::array<Snapshot,2> snap;
};
using Playback = std::vector<Frame>;

} // namespace oasis::combat
