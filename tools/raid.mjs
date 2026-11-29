import assert from 'node:assert/strict';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import { engineSource } from './page-files.mjs';

const html = fileURLToPath(new URL('../index.html', import.meta.url));
const context = vm.createContext({assert});
vm.runInContext(engineSource(html), context, {filename:'engine'});
vm.runInContext(`
  const makeRaid = () => {
    const game = newGame({raid:true, miracles:true, rnd:mulberry32(12)});
    game.firstOverride = 0;
    startShop(game);
    return game;
  };
  const own = (g, i, name, role) => {
    g.players[i].hand[name] = 1;
    g.players[i].raidRoster[name] = role;
  };
  const fightRaid = (g, specs) => {
    for (const [i, spec] of specs.entries()){
      assert.equal(validateDeck(g, i, spec), null);
      setDeck(g, i, spec);
    }
    finishMobilize(g);
    return doBattle(g, true);
  };

  for (const raid of [false, true]){
    const opening = newGame({raid, refill:true, rnd:mulberry32(4)});
    opening.firstOverride = 0;
    opening.uDeck = ['Brawler', 'Recruiter', 'Man-at-arms', 'Slinger', 'Lancer', 'Pikeman', 'Knight', 'Hired Blade', 'Cannon'];
    startShop(opening);
    assert.equal(opening.disp.u.map(card => card.name).join(), 'Hired Blade,Knight,Pikeman,Slinger,Recruiter');
    assert.equal(opening.uDeck.join(), 'Man-at-arms,Lancer,Cannon,Brawler', 'skipped units go to the bottom in deal order');
    assert.equal(opening.muster.length, 0);
    for (const [i, player] of opening.players.entries()){
      assert.equal(player.money, 3);
      assert.equal(income(player), 3);
      assert.equal(Object.keys(player.city).length, 0);
      assert.equal(baseLeft(opening.buys[i]), 4);
    }
    assert.equal(buy(opening, 0, 'du', 0, null, null, raid ? 'attack' : undefined), true);
    assert.equal(opening.disp.u[0].name, 'Brawler', 'refills draw high-cost units normally');
  }
  const miracles = newGame({miracles:true, rnd:mulberry32(4)});
  miracles.uDeck = ['Cannon', 'Pikeman', 'Lancer', 'Knight', 'Covenant'];
  startShop(miracles);
  assert.equal(miracles.disp.u[0].pair.join(), 'Pikeman', 'Covenant also draws a cheap opening unit');
  assert.equal(miracles.disp.u.length, 1, 'an exhausted cheap pool leaves empty slots');
  assert.equal(miracles.uDeck.join(), 'Cannon,Lancer');

  const shop = makeRaid();
  assert.equal(shop.target, 8);
  assert.equal(shop.players[0].score, 0);
  assert.equal(shop.miracles, false);
  assert.ok(!shop.bDeck.includes('Cathedral') && !shop.bDeck.includes('Reserve Encampment'));
  const me = shop.players[0];
  me.money = 30;
  shop.disp.u = [{name:'Fencer', at:0}, {name:'Fencer', at:1}];
  assert.equal(buy(shop, 0, 'du', 0), false, 'a new unit requires a deck');
  assert.equal(me.money, 30);
  assert.equal(buy(shop, 0, 'du', 0, null, null, 'defense'), true);
  assert.equal(pass(shop, 1), true);
  const copy = shop.disp.u.findIndex(c => c.name === 'Fencer');
  assert.equal(buy(shop, 0, 'du', copy, null, null, 'attack'), true);
  assert.equal(me.hand.Fencer, 2);
  assert.equal(raidCopies(me, 'Fencer', 'attack'), 1);
  assert.equal(raidCopies(me, 'Fencer', 'defense'), 1);
  assert.equal(raidBattlePlayer(shop, 0, 'attack').hand.Fencer, 1, 'each deck has its own level');
  assert.equal(raidBattlePlayer(shop, 0, 'defense').hand.Fencer, 1);
  const beforeTransfer = [me.money, baseLeft(shop.buys[0])];
  assert.equal(raidTransfer(shop, 0, 'Fencer', 'attack'), true);
  assert.equal(raidCopies(me, 'Fencer', 'attack'), 2, 'a transfer joins the receiving stack');
  assert.equal(raidCopies(me, 'Fencer', 'defense'), 0);
  assert.equal(cur(shop), 0, 'an opponent who passed does not take another turn');
  assert.deepEqual([me.money, baseLeft(shop.buys[0])], beforeTransfer, 'a transfer spends neither Water nor a buy');
  assert.equal(raidTransfer(shop, 0, 'Fencer', 'defense'), false);
  assert.equal(cur(shop), 0, 'the transfer cap leaves the current turn intact');
  startShop(shop);
  assert.equal(raidAttacker(shop), 1);
  assert.equal(me.raidTransfer, false);
  assert.equal(pass(shop, 1), true);
  assert.equal(raidTransfer(shop, 0, 'Fencer', 'defense'), true, 'the transfer resets each Shop');

  const limits = makeRaid();
  const units = Object.keys(DEFS).filter(n => !exemptUnit(n) && DEFS[n].n > 0);
  units.slice(0, 7).forEach((n, i) => own(limits, 0, n, i < 5 ? 'attack' : 'defense'));
  const roster = limits.players[0];
  roster.money = 30;
  assert.equal(raidDeckSize(roster, 'attack'), 5);
  assert.equal(raidChoices(roster, units[7]).join(), 'defense');
  assert.match(raidTransferReason(limits, 0, units[5], 'attack'), /full/);
  assert.equal(raidTransfer(limits, 0, units[5], 'attack'), false);
  assert.equal(cur(limits), 0, 'a rejected transfer leaves the current turn intact');
  assert.equal(raidTransfer(limits, 0, units[0], 'defense'), true);
  assert.equal(cur(limits), 1, 'a successful transfer hands the turn to the other player');
  assert.equal(pass(limits, 1), true);
  limits.disp.u = units.slice(7, 11).map((name, at) => ({name, at}));
  assert.equal(buy(limits, 0, 'du', 0, null, null, 'attack'), true);
  for (const name of units.slice(8, 10)){
    const index = limits.disp.u.findIndex(card => card.name === name);
    assert.equal(buy(limits, 0, 'du', index, null, null, 'defense'), true);
  }
  assert.equal(raidDeckSize(roster, 'attack'), 5);
  assert.equal(raidDeckSize(roster, 'defense'), 5);
  assert.equal(raidChoices(roster, units[10]).length, 0);
  assert.equal(raidChoices(roster, units[0]).join(), 'defense', 'a full deck can still upgrade an existing unit');

  const split = makeRaid();
  split.refill = false;
  const splitPlayer = split.players[0];
  own(split, 0, 'Fencer', 'attack');
  splitPlayer.hand.Fencer = uMax('Fencer');
  splitPlayer.money = 9;
  split.disp.u = [{name:'Marksman', at:0}, {name:'Fencer', at:1}, {name:'Fencer', at:2}];
  assert.equal(raidChoices(splitPlayer, 'Fencer').join(), 'defense', 'an old max-level stack can buy for the other deck');
  assert.equal(buy(split, 0, 'du', 0, null, null, 'attack'), true);
  assert.equal(pass(split, 1), true);
  assert.equal(buy(split, 0, 'du', 0, null, null, 'defense'), true);
  assert.equal(splitPlayer.raidRecent.attack.at(-1), 'Marksman', 'buying for Defense keeps the Offense top card');
  assert.equal(buy(split, 0, 'du', 0, null, null, 'defense'), true, 'a same-deck duplicate upgrades there');
  assert.match(raidTransferReason(split, 0, 'Fencer', 'attack'), /highest level/);
  endShop(split);
  setDeck(split, 0, [{name:'Fencer'}, {name:'Marksman'}]);
  setDeck(split, 1, []);
  assert.equal(split.decks[0][0].copies, 3);
  finishMobilize(split); doBattle(split, false);
  assert.equal(raidNextFight(split), true);
  setDeck(split, 0, [{name:'Fencer'}]);
  assert.equal(split.decks[0][0].copies, 2, 'the battle loads the selected deck’s copy count');
  setDeck(split, 1, []);
  finishMobilize(split); doBattle(split, false);
  startShop(split);
  split.order = [0, 1];
  assert.equal(sell(split, 0, 'u', 'Fencer', 'defense'), true);
  assert.equal(raidCopies(splitPlayer, 'Fencer', 'defense'), 1);
  assert.equal(raidCopies(splitPlayer, 'Fencer', 'attack'), 3, 'the sale only touches the selected deck');

  const searchShop = makeRaid();
  const searchPlayer = searchShop.players[0];
  searchPlayer.city.Field = 1;
  own(searchShop, 0, 'Fencer', 'attack');
  raidAddCopy(searchPlayer, 'Fencer', 'defense');
  own(searchShop, 0, 'Brawler', 'attack');
  searchShop.disp.u = [{name:'Pikeman'}, {name:'Armored Knight'}];
  searchShop.refill = false;
  const moves = shopMoves(searchShop, 0, baseGenome(), 1, true);
  const roles = (act, name) => moves.filter(m => m.act === act && m.name === name).map(m => m.role).sort().join();
  assert.equal(roles('buy', 'Pikeman'), 'attack,defense');
  assert.equal(roles('sell', 'Fencer'), 'attack,defense');
  assert.equal(roles('transfer', 'Brawler'), 'defense');
  assert.ok(moves.some(m => m.act === 'pass'));
  assert.ok(moves.some(m => m.act === 'sellbuy' && m.sn === 'Fencer' && m.sellRole === 'defense' && m.name === 'Armored Knight' && m.role === 'attack'));
  assert.ok(!moves.some(m => m.act === 'sellbuy' && m.sn === 'Field' && m.name === 'Field'), 'exclude a sale followed by buying back the same card');
  doMove(searchShop, 0, moves.find(m => m.act === 'sell' && m.name === 'Fencer' && m.role === 'defense'));
  assert.equal(raidCopies(searchPlayer, 'Fencer', 'attack'), 1);
  assert.equal(raidCopies(searchPlayer, 'Fencer', 'defense'), 0);
  assert.equal(cur(searchShop), 0, 'selling is free');

  const searchBattle = makeRaid();
  own(searchBattle, 0, 'Fencer', 'attack');
  searchBattle.players[0].score = 7;
  endShop(searchBattle);
  const searchResult = evalState(searchBattle, 0, baseGenome(), DEPTH.fast.search, new Map(), {evals:0});
  assert.equal(searchResult.v, 1, 'a winning Raid is scored after both fights');
  assert.equal(searchBattle.players[0].score, 7, 'estimation does not play the live game');
  const sampleCache = new Map(), sampleStats = {evals:0};
  evalState(searchBattle, 0, baseGenome(), {...DEPTH.train.search, po:1}, sampleCache, sampleStats);
  const extended = evalState(searchBattle, 0, baseGenome(), {...DEPTH.train.search, po:2}, sampleCache, sampleStats);
  assert.equal(sampleStats.raidSamples, 2, 'extending a shortlist reuses its original market sample');
  assert.deepEqual(extended, evalState(searchBattle, 0, baseGenome(), {...DEPTH.train.search, po:2}, new Map(), {evals:0}));
  const openingGenome = baseGenome();
  const openingSearch = newGame({raid:true, genomes:[openingGenome, openingGenome], rnd:mulberry32(1)});
  openingSearch.firstOverride = 0;
  startShop(openingSearch);
  ENGINE_STATE.searchEvalCache.clear();
  const adaptiveShop = planShop(openingSearch, 0, openingGenome, DEPTH.train.search);
  ENGINE_STATE.searchEvalCache.clear();
  const fixedShop = planShop(openingSearch, 0, openingGenome, {...DEPTH.train.search, raidAdaptive:false});
  const topMove = plan => [plan.opts[0].act, plan.opts[0].name, plan.opts[0].role];
  assert.deepEqual(topMove(adaptiveShop), topMove(fixedShop));
  assert.ok(adaptiveShop.stats.raidSamples < fixedShop.stats.raidSamples, 'clear Shop alternatives use fewer market samples');
  const hidden = makeRaid();
  hidden.peek[1] = [{by:'bm', k:'u', cards:[hidden.uDeck.pop()]}];
  const hiddenView = raidSearchView(hidden, 0, 11);
  hidden.uDeck.reverse();
  assert.equal(raidSearchView(hidden, 0, 11).uDeck.join(), hiddenView.uDeck.join());
  assert.equal(hiddenView.peek[1][0].cards.length, 1, 'the public peek count is still modeled');
  hidden.uDeck.unshift(...hidden.peek[1][0].cards);
  hidden.peek[1][0].cards = [hidden.uDeck.pop()];
  assert.deepEqual(raidSearchView(hidden, 0, 11).peek[1], hiddenView.peek[1], 'private peek identities do not affect the samples');
  const hiddenPlan = planShop(hidden, 0, baseGenome(), DEPTH.s1.search).opts;
  hidden.uDeck.reverse();
  assert.deepEqual(planShop(hidden, 0, baseGenome(), DEPTH.s1.search).opts, hiddenPlan, 'the live market order cannot change a fair decision');
  hidden.players[0].raidDifficulty = 0;
  assert.equal(raidSearchDepth(hidden, 0), DEPTH.s1);
  hidden.players[0].raidDifficulty = 4;
  assert.equal(raidSearchDepth(hidden, 0), DEPTH.master);
  const searchLineup = newGame({raid:true, rnd:mulberry32(21)});
  searchLineup.firstOverride = 0;
  startShop(searchLineup);
  const lineups = [
    [['Grave-Robber','Desperate Infantry','Arsonist','Armored Knight'], ['Strong Villager','Sleepy Guard','Pikeman']],
    [['Hired Blade','Dowser Oracle','Marksman','Arsonist'], ['Strong Villager','Recruiter','Dark Knight']]
  ];
  for (const [i, player] of searchLineup.players.entries()){
    for (const [r, names] of lineups[i].entries()) for (const name of names) own(searchLineup, i, name, RAID_ROLES[r]);
    Object.assign(player.city, {Smithy:1, Barracks:1, Study:1});
    player.gear['Battle Axe'] = 1;
    player.score = 7;
  }
  endShop(searchLineup);
  const line = mobilizeSearch(searchLineup, 0, DEPTH.train, 1);
  const controlLine = mobilizeSearch(searchLineup, 0, {...DEPTH.train, raidAdaptive:false}, 1);
  assert.equal(validateDeck(searchLineup, 0, line.cands[0].d), null, 'shared search uses the active Raid front');
  assert.deepEqual(line.cands[0], controlLine.cands[0], 'the better lineup survives a misleading early sample');
  assert.ok(line.ctx.matchups < controlLine.ctx.matchups, 'clear leading orders use fewer opponent samples');
  fightRaid(searchLineup, [line.cands[0].d, raidQuickDeck(searchLineup, 1)]);
  assert.equal(raidNextFight(searchLineup), true);
  const counterLine = mobilizeSearch(searchLineup, 0, DEPTH.train, 1);
  assert.equal(validateDeck(searchLineup, 0, counterLine.cands[0].d), null, 'adaptive counterattack honors remaining supplies');

  const aiTransfer = makeRaid();
  own(aiTransfer, 0, 'Brawler', 'attack');
  own(aiTransfer, 0, 'Fencer', 'attack');
  own(aiTransfer, 0, 'Marksman', 'attack');
  own(aiTransfer, 1, 'Executioner', 'attack');
  aiTransfer.passed[1] = true;
  aiTransfer.players[0].money = 30;
  const ai = aiTransfer.players[0], aiMoney = ai.money, aiBuys = baseLeft(aiTransfer.buys[0]);
  const transferChoice = shopMoves(aiTransfer, 0, baseGenome(), 1, true).find(m => m.act === 'transfer');
  assert.equal(doMove(aiTransfer, 0, transferChoice), true);
  assert.equal(ai.raidTransfer, true, 'the AI can choose a transfer for its action');
  assert.equal(aiTransfer.passed[0], false, 'the AI does not pass after transferring');
  assert.deepEqual([ai.money, baseLeft(aiTransfer.buys[0])], [aiMoney, aiBuys], 'the AI does not also buy after transferring');

  const g = makeRaid();
  own(g, 0, 'Fencer', 'attack');
  own(g, 0, 'Marksman', 'defense');
  own(g, 1, 'Brawler', 'attack');
  g.players[0].gear['Battle Axe'] = 1;
  g.players[0].city.Smithy = 1;
  g.players[0].hand.Recruit = 1;
  g.players[1].hand.Recruit = 1;
  g.players[0].score = g.players[1].score = 7;
  endShop(g);
  assert.match(validateDeck(g, 0, [{name:'Marksman'}]), /assigned/);
  assert.match(validateDeck(g, 0, []), /Include every/);
  const opening = fightRaid(g, [[{name:'Fencer', gear:'Battle Axe', arm:1}, {name:'Recruit'}], [{name:'Recruit'}]]);
  assert.equal(opening.raid.points, 2);
  assert.match(opening.result.why, /2 raid points pending/);
  assert.equal(g.players[0].score, 7, 'points wait for the counterattack');
  assert.equal(g.over, false);
  assert.equal(raidNextFight(g), true);
  assert.equal(raidAttacker(g), 1);
  assert.match(validateDeck(g, 0, [{name:'Marksman', gear:'Battle Axe'}]), /another/);
  assert.match(validateDeck(g, 0, [{name:'Marksman', arm:1}]), /Too many Armaments/);
  assert.match(validateDeck(g, 0, [{name:'Marksman'}, {name:'Recruit'}]), /Too many Recruits/);
  // Clear the defense so the counterattack can also cross the threshold.
  delete g.players[0].hand.Marksman;
  const counter = fightRaid(g, [[], [{name:'Brawler'}]]);
  assert.equal(counter.raid.points, 1);
  assert.equal(g.players[0].score, 7 + opening.raid.points);
  assert.equal(g.players[1].score, 8);
  assert.equal(g.winner, 0, 'the higher score wins when both players cross eight');
  assert.equal(raidPointWinner([8, 8]), null);

  const overtime = makeRaid();
  overtime.players[0].score = overtime.players[1].score = 8;
  own(overtime, 0, 'Fencer', 'attack');
  own(overtime, 1, 'Brawler', 'attack');
  overtime.round = RULES.maxRounds + 1;
  endShop(overtime);
  const duel = (bothAttack = true) => {
    const attack = () => raidAttacker(overtime) === 0 ? [[{name:'Fencer'}], []] : [[], [{name:'Brawler'}]];
    fightRaid(overtime, attack());
    assert.equal(overtime.over, false, 'both fights must resolve');
    assert.equal(raidNextFight(overtime), true);
    return fightRaid(overtime, bothAttack ? attack() : [[], []]);
  };
  duel();
  assert.equal(overtime.players.map(p => p.score).join(), '9,9');
  assert.equal(overtime.over, false, 'a tie above eight continues past the standard round limit');
  startShop(overtime);
  endShop(overtime);
  const nextAttacker = raidAttacker(overtime);
  delete overtime.players[1 - nextAttacker].hand[nextAttacker ? 'Fencer' : 'Brawler'];
  duel(false);
  assert.equal(overtime.winner, nextAttacker);
  assert.equal(overtime.phase, 'over');

  const defense = makeRaid();
  own(defense, 0, 'Fencer', 'attack');
  own(defense, 1, 'Fencer', 'defense');
  defense.players[1].hand.Fencer = uMax('Fencer');
  endShop(defense);
  const held = fightRaid(defense, [[{name:'Fencer'}], [{name:'Fencer'}]]);
  assert.equal(held.result.w, 1);
  assert.equal(held.raid.points, 0, 'defenders do not score raid points');
  assert.equal(raidNextFight(defense), true);
  const tie = fightRaid(defense, [[], []]);
  assert.equal(tie.result.w, -1);
  assert.equal(tie.raid.points, 0);
  assert.equal(defense.players[0].score, 0);
  assert.equal(defense.players[1].score, 0);

  for (const raid of [false, true]){
    const create = statSeed => newGame({raid, rnd:mulberry32(31), statSeed, genomes:[baseGenome(), baseGenome()]});
    const traced = create(31), ordinary = create();
    for (const game of [traced, ordinary]){
      if (!raid){ autoRound(game, 8, DEPTH.s1); continue; }
      startShop(game);
      while (game.phase === 'shop') aiShopTurn(game, cur(game), DEPTH.s1);
      raidPlayRound(game, raidQuickDeck);
    }
    assert.deepEqual(traced.battles, ordinary.battles);
    assert.deepEqual(traced.players.map(p => p.score), ordinary.players.map(p => p.score));
    assert.equal(simClone(traced).statTrace, undefined);
    const line = statGameLine(traced), rec = JSON.parse(line), round = rec.rounds[0];
    assert.equal(line.split(String.fromCharCode(10)).length, 2, 'one compact line per game, with a newline');
    assert.equal(rec.seed, 31);
    assert.equal(round.market.length, 5);
    assert.ok(round.actions.some(a => a.action === 'pass'));
    assert.equal(round.fights.length, raid ? 2 : 1);
    for (const f of round.fights){
      assert.equal(f.cfg.length, 2);
      assert.ok(f.events.length > 0);
      assert.equal(f.frames, undefined);
      if (raid){
        assert.equal(f.raid.points, f.winner === f.raid.attacker ? f.left[f.raid.attacker] : 0);
      }
    }
    if (raid) assert.notEqual(round.fights[0].raid.attacker, round.fights[1].raid.attacker);
  }

  for (const seed of [2, 7, 19, 41, 71, 99]){
    const game = newGame({raid:true, rnd:mulberry32(seed), genomes:[baseGenome(), baseGenome()]});
    game.players[0].raidDifficulty = seed % AI_DIFFICULTY_RUNGS.length;
    game.players[1].raidDifficulty = (seed + 1) % AI_DIFFICULTY_RUNGS.length;
    let bought = 0;
    // A legal Raid can keep going if neither side pulls ahead at eight, so bound the simulation here.
    while (!game.over && game.round < 30){
      startShop(game);
      for (let turns = 0; game.phase === 'shop'; turns++){
        assert.ok(turns < 20, 'Raid shop must end');
        const i = cur(game), player = game.players[i], before = player.bought.length;
        assert.equal(aiShopTurn(game, i, DEPTH.s1), true);
        bought += player.bought.length - before;
        assert.ok(RAID_ROLES.every(role => raidDeckSize(player, role) <= RAID.deck));
      }
      for (let bout = 0; bout < 2; bout++){
        const specs = [0, 1].map(i => aiMobilize(game, i, 1, DEPTH.s1));
        fightRaid(game, specs);
        if (bout === 0) assert.equal(raidNextFight(game), true);
      }
    }
    assert.ok(bought > 0, 'Raid AI should buy cards');
    const leader = raidPointWinner(game.players.map(p => p.score));
    assert.equal(game.winner, leader);
    assert.equal(game.over, leader !== null);
  }
`, context, {filename:'raid scenarios'});

console.log('PASS: Standard and Raid opening Shops, Raid transfers, deck caps, supplies, scoring, overtime, and seeded AI matches');
