#pragma once
#include <string>
#include <vector>

namespace oasis::map {

struct Face {
    std::string name;
    std::vector<std::string> items;
};

struct Sighting {
    std::vector<int> places;
    std::vector<Face> faces;
    bool token = false;
};

} // namespace oasis::map
