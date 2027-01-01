#pragma once
#include "marches.hpp"

namespace oasis::ai {
struct Action {
    std::string kind;
    int a = -1, b = -1;
    std::string title{};
    std::vector<int> ids{}, keep{};
};

inline void append_draws(const map::Game& g, std::vector<Action>& actions) {
    for (int cost : {1,2,3}) if (g.can_draw(cost)) actions.push_back({"draw", cost});
}

inline void append_offer(const map::Game& g, int index, const std::string& title,
                         std::vector<Action>& actions) {
    const int seat = g.active;
    if (!g.can_start_purchase(seat, index)) return;
    const auto& kind = map::cards.at(title).kind;
    if (kind == "unit") {
        std::vector<int> local;
        for (const auto& u : g.units[seat]) if (u.at == g.order.at) local.push_back(u.id);
        if (local.size() >= 5) {
            for (int id : local) actions.push_back({"buy", index, id});
            return;
        }
    } else if (kind == "support" && g.support[seat].size() >= 5) {
        for (int i = 0; i < 5; ++i) actions.push_back({"buy", index, i});
        return;
    }
    actions.push_back({"buy", index});
}

inline void append_sales(const map::Game& g, std::vector<Action>& actions) {
    for (const auto& u : g.recovering(g.active))
        if (g.sale_cost(u.id) > 0) actions.push_back({"sell", u.id});
    const auto& supports = g.support[g.active];
    for (int i = 0; i < int(supports.size()); ++i)
        if (g.can_sell_support(i, supports[i])) actions.push_back({"sell_support", i, -1, supports[i]});
}

// Pass a sampled game or the acting viewer's decision only. Formation is a
// simultaneous choice with its own menu. An automatic round has no starter.
inline std::vector<Action> choices(const map::Game& g, bool early = false) {
    std::vector<Action> actions;
    int seat = g.active;
    switch (g.phase) {
        case map::Score: {
            int chooser = g.first_chooser();
            if (chooser >= 0) actions = {{"starter", chooser}, {"starter", 1-chooser}};
            break;
        }
        case map::Draft:
            for (int i = 0; i < int(g.draft.size()); ++i) actions.push_back({"draft", i});
            break;
        case map::Planning:
            for (int a : {map::Shop, map::Mobilize, map::Produce})
                for (int at = 0; at < int(g.stacks.size()); ++at)
                    if (g.can_place_order(seat, a, at)) actions.push_back({"plan", a, at});
            break;
        case map::Resolve:
            for (int at = 0; at < int(g.stacks.size()); ++at)
                if (!g.stacks[at].empty() && g.stacks[at].back().seat == seat)
                    actions.push_back({"reveal", at});
            break;
        case map::Move:
            for (auto& march : marches(g))
                actions.push_back({"move", -1, -1, {}, std::move(march.ids), std::move(march.keep)});
            actions.push_back({"pass"});
            break;
        case map::ProduceMove:
            for (const auto& u : g.units[seat])
                for (int at = 0; at < int(g.stacks.size()); ++at)
                    if (g.can_produce_shift(u.id, at)) actions.push_back({"shift", u.id, at});
            actions.push_back({"pass"});
            break;
        case map::ShopVisit:
            if (g.deployment >= 0) {
                for (int at : g.deployment_options) actions.push_back({"deploy", at});
                actions.push_back({"deploy"});
            } else if (!g.ready()) {
                append_draws(g, actions);
                if (early && g.order.action == map::Shop && g.fence_offers.empty()) actions.push_back({"pass"});
            } else {
                const auto offers = g.shop_offers();
                for (int i = 0; i < int(offers.size()); ++i) append_offer(g, i, offers[i], actions);
                actions.push_back({g.fence_offers.empty() ? "pass" : "skip"});
            }
            append_sales(g, actions);
            break;
        case map::Formation:
        case map::Battle:
            break;
    }
    return actions;
}

inline std::vector<int> recovery_choices(const map::Game& g) {
    std::vector<int> ids;
    auto home = g.recovering(0);
    if (home.size() > 5)
        for (const auto& u : g.strongest(std::move(home))) ids.push_back(u.id);
    return ids;
}

inline bool apply(map::Game& g, const Action& action, std::string* note = nullptr) {
    int a = action.a, b = action.b;
    const auto& kind = action.kind;
    if (kind == "starter") return g.next_round(g.first_chooser(), a, recovery_choices(g));
    if (kind == "draft") return g.pick_draft(g.active, a);
    if (kind == "plan") return g.place_order(g.active, a, b);
    if (kind == "reveal") return g.reveal(a,note);
    if (kind == "deploy") return g.deploy_pipewalker(a);
    if (kind == "draw") return g.draw_pair(a);
    if (kind == "shift") return g.produce_shift(a, b);
    if (kind == "buy") return g.buy(a, b,note);
    if (kind == "skip") return g.skip_fence();
    if (kind == "sell") return g.sell(a,b,note); // AI omits the deck and defaults b to -1.
    if (kind == "sell_support") return g.sell_support(a, action.title,note);
    if (kind == "pass") return g.finish_order();
    if (kind == "move") return g.move(action.ids, action.keep,note);
    return false;
}
}
