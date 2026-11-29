/* Raid uses the standard Shop and battle engine with persistent, public deck assignments. */
const RAID = Object.freeze({target:8, deck:5});
const RAID_ROLES = ['attack', 'defense'];
const raidRoleName = role => role === 'attack' ? 'Attack' : 'Defense';

function raidInit(g){
  g.target = RAID.target;
  g.raid = {bout:0, points:[0, 0]};
  g.bDeck = g.bDeck.filter(n => n !== 'Cathedral' && n !== 'Reserve Encampment');
  for (const p of g.players){
    p.raidRoster = {};
  }
}

function raidResetRound(g){
  g.raid.bout = 0;
  g.raid.points = [0, 0];
  for (const p of g.players){
    p.raidTransfer = false;
    p.raidSpent = {gear:{}, arm:0, sh:0, tr:0, rec:0};
  }
}

const raidAttacker = g => (g.first1 ?? g.order[0]) ^ ((g.round - 1 + g.raid.bout) % 2);
const raidRole = (g, i) => i === raidAttacker(g) ? 'attack' : 'defense';
const raidOtherRole = role => role === 'attack' ? 'defense' : 'attack';

// Older saves assigned every owned copy to a single role. New purchases store counts per role.
function raidAssignment(p, n){
  const assignment = p.raidRoster[n];
  return typeof assignment === 'string' ? {[assignment]:p.hand[n] || 0} : assignment || {};
}
const raidCopies = (p, n, role) => raidAssignment(p, n)[role] || 0;
const raidNames = (p, role) => Object.keys(p.raidRoster).filter(n => raidCopies(p, n, role) > 0);
const raidHand = (p, role) => Object.fromEntries(raidNames(p, role).map(n => [n, raidCopies(p, n, role)]));
const raidDeckSize = (p, role) => raidNames(p, role).filter(n => !exemptUnit(n)).length;
function raidChoices(p, name){
  return RAID_ROLES.filter(role => {
    const copies = raidCopies(p, name, role);
    return copies ? copies < uMax(name) : raidDeckSize(p, role) < RAID.deck;
  });
}

function raidNoteTop(p, name, role){
  const recent = (p.raidRecent ||= {});
  const prior = recent[role] || p.bought.filter(n => raidCopies(p, n, role));
  recent[role] = prior.filter(n => n !== name).concat(name);
}

function raidAddCopy(p, name, role){
  raidNoteTop(p, name, role);
  p.raidRoster[name] = {...raidAssignment(p, name), [role]:raidCopies(p, name, role) + 1};
  p.hand[name] = (p.hand[name] || 0) + 1;
}

function raidRemoveCopy(p, name, role){
  const assignment = {...raidAssignment(p, name)};
  role ||= RAID_ROLES.find(role => assignment[role] > 0);
  if (role && !--assignment[role]) delete assignment[role];
  if (!--p.hand[name]){ delete p.hand[name]; delete p.raidRoster[name]; }
  else p.raidRoster[name] = assignment;
}

function raidMovedAssignment(p, name, to){
  return {[to]:raidCopies(p, name, to) + raidCopies(p, name, raidOtherRole(to))};
}

function raidTransferReason(g, i, n, role){
  const p = g.players[i];
  if (!g.raid || g.phase !== 'shop' || cur(g) !== i || g.passed[i]) return 'Transfer during your Shop turn.';
  if (!RAID_ROLES.includes(role) || !raidCopies(p, n, raidOtherRole(role))) return 'Choose a unit in the other deck.';
  if (p.raidTransfer) return 'You already transferred a unit this Shop.';
  const copies = raidCopies(p, n, role);
  if (copies && copies + raidCopies(p, n, raidOtherRole(role)) > uMax(n)) return 'The merged unit would exceed its highest level.';
  if (!copies && !exemptUnit(n) && raidDeckSize(p, role) >= RAID.deck) return `The ${raidRoleName(role)} deck is full.`;
  return '';
}

function raidTransfer(g, i, ...a){ return shopAct('raidTransfer', raidTransferRule, g, i, a); }
function raidTransferRule(g, i, n, role){
  if (raidTransferReason(g, i, n, role)) return false;
  noteSeen(g, i);
  const p = g.players[i];
  raidNoteTop(p, n, role);
  p.raidRoster[n] = raidMovedAssignment(p, n, role);
  p.raidTransfer = true;
  g.log.push({t:`${g.labels[i]} transfers ${n} to ${raidRoleName(role)}.`, side:i});
  nextTurn(g);
  return true;
}

function raidBattlePlayer(g, i, role = raidRole(g, i)){
  const p = g.players[i];
  const hand = raidHand(p, role);
  if (p.hand.Recruit) hand.Recruit = p.hand.Recruit;
  const gear = {...p.gear};
  for (const [n, count] of Object.entries(p.raidSpent.gear)) gear[n] = Math.max(0, (gear[n] || 0) - count);
  return {...p, hand, gear};
}

function raidValidate(g, i, spec){
  const names = raidNames(g.players[i], raidRole(g, i));
  if (spec.some(u => u.name !== 'Recruit' && !names.includes(u.name))) return 'Only units assigned to this deck can fight.';
  if (names.some(n => !spec.some(u => u.name === n))) return 'Include every assigned unit in this lineup.';
  return null;
}

function raidSpend(p, deck){
  for (const u of deck){
    if (u.name === 'Recruit') p.raidSpent.rec++;
    for (const k of ['arm', 'sh', 'tr']) p.raidSpent[k] += u[k] || 0;
    if (u.gear) p.raidSpent.gear[u.gear] = (p.raidSpent.gear[u.gear] || 0) + 1;
  }
}

function raidBattleCfg(g, i, role = raidRole(g, i)){
  const cfg = battleCfg(g, i);
  if (role === 'attack'){
    cfg.yard = 0;
    cfg.drill = 0;
    cfg.infirmary = false;
  } else cfg.treb = 0;
  return cfg;
}

function raidPointWinner(scores){
  const [a, b] = scores;
  return Math.max(a, b) < RAID.target || a === b ? null : a > b ? 0 : 1;
}

function raidPointsText(name, points, pending){
  if (!points) return 'No raid points.';
  const quantity = `${points} raid ${plural(points, 'point')}`;
  if (pending) return `${quantity} pending for ${name === 'You' ? 'you' : name}.`;
  return `${name} ${name === 'You' ? 'score' : 'scores'} ${quantity}.`;
}

function raidDoBattle(g, record){
  const attacker = raidAttacker(g);
  const cfgs = [0, 1].map(i => raidBattleCfg(g, i));
  const res = runBattle(cfgs, record, {raidAttacker:attacker, raidPending:g.raid.bout === 0});
  const points = res.result.w === attacker ? res.left[attacker] : 0;
  res.raid = {attacker, points, bout:g.raid.bout};
  g.lastBattle = {w:res.result.w};
  // card stats: each raid is one battle for the pairs, counters and fight-order tables, marked with who attacked
  (g.battles || (g.battles = [])).push({w:res.result.w, raid:attacker, d:[0, 1].map(i => g.decks[i].filter(u => u.name !== 'Recruit').map(u => u.name)),
    c:[0, 1].map(i => Object.keys(g.players[i].city || {}).filter(n => n !== 'Field' && g.players[i].city[n] > 0))});
  g.raid.points[attacker] = points;
  for (const [i, p] of g.players.entries()) raidSpend(p, g.decks[i]);
  g.log.push({t:raidPointsText(g.labels[attacker], points, g.raid.bout === 0), side:attacker});

  if (g.raid.bout === 0) return res;
  res.raid.roundPoints = g.raid.points.slice();
  for (const [i, p] of g.players.entries()){
    p.score += g.raid.points[i];
    delete p.hand.Recruit;
    delete p.hand.Mercenary;
  }
  g.winner = raidPointWinner(g.players.map(p => p.score));
  g.over = g.winner !== null;
  g.phase = g.over ? 'over' : 'battle';
  return res;
}

function raidNextFight(g){
  if (!g.raid || g.phase !== 'battle' || g.raid.bout !== 0) return false;
  g.raid.bout = 1;
  g.phase = 'mobilize';
  g.decks = [null, null];
  return true;
}

/* Reuse standard card valuation and army assembly. Raid judges the two fronts by raid points. */
function raidAiPosition(g, i, roster = g.players[i].raidRoster){
  const [me, foe] = [g.players[i], g.players[1 - i]];
  const strength = (p, role) => Object.entries(raidHand(p, role))
    .reduce((sum, [name, copies]) => sum + strengthU(name, uLvl(name, copies)), 0);
  const own = {...me, raidRoster:roster};
  const attack = strength(own, 'attack'), defense = strength(own, 'defense');
  const theirAttack = strength(foe, 'attack'), theirDefense = strength(foe, 'defense');
  const contest = (a, b) => Math.tanh((a - b) / (4 + b * .3));
  return (2 + 3 / Math.max(1, RAID.target - me.score)) * contest(attack, theirDefense)
    + (2 + 4 / Math.max(1, RAID.target - foe.score)) * contest(defense, theirAttack)
    + (attack > 0 ? .7 : 0);
}

function raidAiShop(g, i){
  const me = g.players[i];
  if (altarWaiting(g, i)) altarPick(g, i, aiAltarPick(me, g.altarPend[i]));
  const position = raidAiPosition(g, i);
  let transfer = null, gain = .35;
  for (const name of Object.keys(me.raidRoster)) for (const to of RAID_ROLES){
    if (raidTransferReason(g, i, name, to)) continue;
    const delta = raidAiPosition(g, i, {...me.raidRoster, [name]:raidMovedAssignment(me, name, to)}) - position;
    if (delta > gain){ transfer = {name, to}; gain = delta; }
  }
  if (transfer && raidTransfer(g, i, transfer.name, transfer.to)) return true;
  if (bVal(me, 'Black Market') && !g.bmUsed[i]) useBM(g, i, aiBMKind(g, i));

  const weights = me.genome || baseGenome(), before = raidAiPosition(g, i);
  let best = null, bestScore = 0;
  for (const o of aiShopOptions(g, i)){
    const quote = buyInfo(g, i, o.name, o.kind, o.src, o.idx);
    if (!quote.ok) continue;
    const assigned = o.kind === 'u' && o.name !== 'Recruit';
    for (const role of assigned ? raidChoices(me, o.name) : [null]){
      const originalHand = me.hand;
      let value;
      if (assigned){
        // Card synergies are local to the deck. Keep the full hand for the separate position estimate.
        me.hand = raidBattlePlayer(g, i, role).hand;
        try { value = aiValue(g, i, o.name, o.kind); }
        finally { me.hand = originalHand; }
        const assignment = {...raidAssignment(me, o.name), [role]:raidCopies(me, o.name, role) + 1};
        value += 2.5 * (raidAiPosition(g, i, {...me.raidRoster, [o.name]:assignment}) - before);
      } else value = aiValue(g, i, o.name, o.kind);
      const score = value - quote.price * weights.m * .65;
      if (score > bestScore){ bestScore = score; best = {...o, role}; }
    }
  }
  if (best && buy(g, i, best.src, best.idx, null, null, best.role)) return true;
  return pass(g, i);
}

// Lower levels sample fewer orders and consider fewer ways to split supplies.
const RAID_AI_SEARCH = [
  {orders:1, guesses:1, budgets:[.5]},
  {orders:6, guesses:1, budgets:[.5, 1]},
  {orders:18, guesses:2, budgets:[0, .5, 1]},
  {orders:48, guesses:2, budgets:[0, .5, 1]},
  {orders:120, guesses:3, budgets:[0, .5, 1]},
];
function raidAiMobilize(g, i){
  const attacker = raidAttacker(g), me = raidBattlePlayer(g, i);
  const search = RAID_AI_SEARCH[me.raidDifficulty] || RAID_AI_SEARCH.at(-1);
  const myArmy = buildArmy(me), rival = raidBattlePlayer(g, 1 - i), theirArmy = buildArmy(rival);
  const full = a => assemble(a.core, a.recs, a.arm, false, false, a.sh, a.gear);
  // These guesses use the public roster and remaining supply only.
  const guesses = [full(theirArmy)];
  if (search.guesses > 1 && theirArmy.core.length > 1) guesses.push(assemble(theirArmy.core.slice().reverse(),
    theirArmy.recs, theirArmy.arm, false, true, theirArmy.sh, theirArmy.gear));
  if (search.guesses > 2 && theirArmy.core.length > 2){
    const [lead, ...rest] = theirArmy.core;
    guesses.push(assemble([...rest, lead], theirArmy.recs, theirArmy.arm, true, false, theirArmy.sh, theirArmy.gear));
  }
  const cfgs = [0, 1].map(j => raidBattleCfg(g, j));
  const first = g.raid.bout === 0;
  const scarce = myArmy.gear.length + myArmy.arm + myArmy.sh + myArmy.recs + myArmy.core.reduce((n, u) => n + u.tr, 0);
  const budgets = first && scarce > 0 ? search.budgets : [1];
  const pending = g.players.map((p, j) => p.score + g.raid.points[j]);
  let best = [], bestScore = -Infinity;
  for (const budget of budgets){
    const take = n => Math.ceil(n * budget);
    const core = myArmy.core.map(u => ({...u, tr:take(u.tr)}));
    let train = take(myArmy.core.reduce((n, u) => n + u.tr, 0));
    // Respect the aggregate budget when Training is spread across several units.
    for (const u of core){ u.tr = Math.min(u.tr, train); train -= u.tr; }
    const orders = permutations(core), sample = Math.min(orders.length, search.orders);
    for (let k = 0; k < sample; k++){
      const order = orders[Math.floor(k * orders.length / sample)];
      const deck = assemble(order, take(myArmy.recs), take(myArmy.arm), false, budget === .5,
        take(myArmy.sh), myArmy.gear.slice(0, take(myArmy.gear.length)));
      const spent = deck.reduce((n, u) => n + (u.name === 'Recruit') + !!u.gear + u.arm + u.sh + u.tr, 0);
      let score = 0;
      for (const guess of guesses){
        const res = runBattle(cfgs.map((cfg, j) => ({...cfg, units:j === i ? deck : guess})), false);
        const points = res.result.w === attacker ? res.left[attacker] : 0;
        const totals = pending.slice();
        totals[attacker] += points;
        const winner = raidPointWinner(totals);
        score += (i === attacker ? points : -points)
          + (winner === null ? 0 : winner === i ? 12 : -12);
      }
      score = score / guesses.length - spent * (first ? .18 : .001);
      if (score > bestScore){ bestScore = score; best = deck; }
    }
  }
  return best;
}

/* Stat games: one whole Raid between two AIs with the default setup, played exactly as a Raid game on the Play tab
   (same Shop, opening deal, battles and scoring); both seats use the Raid AI at its strongest. */
function raidAIGame(genome, seed){
  const g = newGame({raid:true, genomes:[genome, genome], rnd: seed != null ? mulberry32(seed) : undefined});
  for (let guard = 0; !g.over && guard < 40; guard++){
    startShop(g);
    for (let t = 0; g.phase === 'shop' && t < 80; t++) raidAiShop(g, cur(g));
    if (g.phase === 'shop'){ g.passed = [true, true]; endShop(g); }
    for (let bout = 0; bout < 2 && !g.over; bout++){
      const decks = [0, 1].map(i => raidAiMobilize(g, i) || []);
      for (const i of [0, 1]) setDeck(g, i, decks[i]);
      finishMobilize(g);
      doBattle(g, false);
      if (!raidNextFight(g)) break;
    }
  }
  if (!g.over){ g.over = true; const [a, b] = g.players.map(p => p.score); g.winner = a === b ? -1 : a > b ? 0 : 1; }
  return g;
}
