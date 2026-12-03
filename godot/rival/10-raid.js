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
  return {...p, hand, gear, prevDeck:p.raidPrevDeck?.[role]};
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

function raidBattlePoints(result, attacker){
  return result.result.w === attacker ? result.left[attacker] : 0;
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
  const points = raidBattlePoints(res, attacker);
  res.raid = {attacker, points, bout:g.raid.bout};
  g.lastBattle = {w:res.result.w};
  // card stats: each raid is one battle for the pairs, counters and fight-order tables, marked with who attacked
  (g.battles || (g.battles = [])).push({w:res.result.w, raid:attacker, d:[0, 1].map(i => g.decks[i].filter(u => u.name !== 'Recruit').map(u => u.name)),
    c:[0, 1].map(i => Object.keys(g.players[i].city || {}).filter(n => n !== 'Field' && g.players[i].city[n] > 0))});
  g.raid.points[attacker] = points;
  for (const [i, p] of g.players.entries()){
    raidSpend(p, g.decks[i]);
    (p.raidPrevDeck ||= {})[raidRole(g, i)] = g.decks[i].map(u => ({name:u.name}));
  }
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

function raidSearchDepth(g, i, depth){
  if (depth?.search) return depth;
  const id = AI_DIFFICULTY_RUNGS[g.players[i].raidDifficulty];
  const rung = RUNGS.find(r => r.id === id);
  if (!rung) return DEPTH.train;
  const D = rungDepth(rung);
  if (D === DEPTH.fast) return {...D, search:{...D.search, maxDepth:2, width:4, raidHorizon:2}};
  return D;
}

/* Stat games use the same rules and search as the Play tab, with a fixed training budget. */
function raidAIGame(genome, seed, depth = DEPTH.train, capture = false){
  const g = newGame({raid:true, genomes:[genome, genome], rnd: seed != null ? mulberry32(seed) : undefined, statSeed:capture ? seed : undefined});
  for (let guard = 0; !g.over && guard < 40; guard++){
    startShop(g);
    for (let t = 0; g.phase === 'shop' && t < 80; t++) aiShopTurn(g, cur(g), depth);
    if (g.phase === 'shop'){ g.passed = [true, true]; endShop(g); }
    raidPlayRound(g, (game, i) => aiMobilize(game, i, 1, depth));
  }
  if (!g.over){
    if (g.statTrace) g.statTrace.capped = true;
    g.over = true; const [a, b] = g.players.map(p => p.score); g.winner = a === b ? -1 : a > b ? 0 : 1;
  }
  return g;
}
