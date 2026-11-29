import fs from 'node:fs';
import vm from 'node:vm';
import {availableParallelism} from 'node:os';
import {fileURLToPath} from 'node:url';
import {isMainThread, parentPort, Worker, workerData} from 'node:worker_threads';
import {parseArgs} from 'node:util';
import {engineSource} from './page-files.mjs';

const html = fileURLToPath(new URL('../index.html', import.meta.url));

// Frozen policies from artifact v95, used only as an audit opponent.
const legacy = String.raw`
function legacyRaidPosition(g, i, roster = g.players[i].raidRoster){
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

function legacyRaidShop(g, i){
  const me = g.players[i];
  const shops = Math.max(0, Math.min(6, (RAID.target - Math.max(...g.players.map(p => p.score))) / 2) - 1);
  if (altarWaiting(g, i)) altarPick(g, i, aiAltarPick(me, g.altarPend[i]));
  const position = legacyRaidPosition(g, i);
  let transfer = null, gain = .35;
  for (const name of Object.keys(me.raidRoster)) for (const to of RAID_ROLES){
    if (raidTransferReason(g, i, name, to)) continue;
    const delta = legacyRaidPosition(g, i, {...me.raidRoster, [name]:raidMovedAssignment(me, name, to)}) - position;
    if (delta > gain){ transfer = {name, to}; gain = delta; }
  }
  if (transfer && raidTransfer(g, i, transfer.name, transfer.to)) return true;
  if (bVal(me, 'Black Market') && !g.bmUsed[i]) useBM(g, i, aiBMKind(g, i, shops));

  const weights = me.genome || baseGenome(), before = legacyRaidPosition(g, i);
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
        try { value = aiValue(g, i, o.name, o.kind, shops); }
        finally { me.hand = originalHand; }
        const assignment = {...raidAssignment(me, o.name), [role]:raidCopies(me, o.name, role) + 1};
        value += 2.5 * (legacyRaidPosition(g, i, {...me.raidRoster, [o.name]:assignment}) - before);
      } else value = aiValue(g, i, o.name, o.kind, shops);
      const score = value - quote.price * weights.m * .65;
      if (score > bestScore){ bestScore = score; best = {...o, role}; }
    }
  }
  if (best && buy(g, i, best.src, best.idx, null, null, best.role)) return true;
  return pass(g, i);
}

// Lower levels sample fewer orders and consider fewer ways to split supplies.
const LEGACY_RAID_SEARCH = [
  {orders:1, guesses:1, budgets:[.5]},
  {orders:6, guesses:1, budgets:[.5, 1]},
  {orders:18, guesses:2, budgets:[0, .5, 1]},
  {orders:48, guesses:2, budgets:[0, .5, 1]},
  {orders:120, guesses:3, budgets:[0, .5, 1]},
];
function legacyRaidMobilize(g, i){
  const attacker = raidAttacker(g), me = raidBattlePlayer(g, i);
  const search = LEGACY_RAID_SEARCH[me.raidDifficulty] || LEGACY_RAID_SEARCH.at(-1);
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



`;

const scenarios = ['legacy', 'Field', 'Windmill', 'Altar of Blood', 'Armored Knight', 'sandbag', 'full'];
const titles = {
  legacy:'Three rounds vs legacy', Field:'Moisture Harvester first', Windmill:'Wind Farm first',
  'Altar of Blood':'Altar of Sublimation first', 'Armored Knight':'Namaki Warrior first', sandbag:'Economy sandbag', full:'Full vs three rounds',
  adaptive:'Adaptive sampling vs fixed sampling', speed:'Three-round self-play'
};
const setup = String.raw`
function auditOpportunity(g, i, name, role){
  return raidBuyMoves(g, i).filter(m => (!name || m.name === name) && (!role || m.role === role));
}
function auditBuy(g, i, moves){
  if (!moves.length) return false;
  if (moves.length === 1) return doMove(g, i, moves[0]);
  const view = raidSearchView(g, i, shopSeed(g, i)), cache = new Map(), stats = {evals:0};
  const G = g.players[i].genome;
  let best = null, chance = -1;
  for (const move of moves){
    const next = simClone(view); doMove(next, i, move);
    const v = evalState(next, i, G, {...DEPTH.fast.search, po:0}, cache, stats).v;
    if (v > chance){ best = move; chance = v; }
  }
  return doMove(g, i, best);
}
function auditGame(kind, seed, seat){
  const D = horizons.short, full = horizons.full, fixed = horizons.fixed;
  if (kind === 'speed'){
    const g = raidAIGame(genome, seed, D);
    return {score:0.5, rounds:g.round, capped:raidPointWinner(g.players.map(p => p.score)) === null};
  }
  const g = newGame({raid:true, genomes:[genome, genome], rnd:mulberry32(seed)});
  let scripted = 0;
  for (let round = 0; !g.over && round < 40; round++){
    startShop(g);
    let economy = false, forced = false;
    for (let t = 0; g.phase === 'shop' && t < 80; t++){
      const i = cur(g);
      if (kind === 'legacy' && i !== seat){ legacyRaidShop(g, i); continue; }
      if (kind === 'sandbag' && i === seat && round < 4){
        if (!economy && auditBuy(g, i, auditOpportunity(g, i, 'Windmill').concat(auditOpportunity(g, i, 'Field')))){
          economy = true; scripted++; continue;
        }
        if (auditBuy(g, i, auditOpportunity(g, i, null, 'defense'))) continue;
        pass(g, i); continue;
      }
      if (i === seat && !forced && !['legacy','full','adaptive','sandbag'].includes(kind) && auditBuy(g, i, auditOpportunity(g, i, kind))){
        forced = true; scripted++; continue;
      }
      aiShopTurn(g, i, kind === 'adaptive' && i !== seat ? fixed : i === seat && kind === 'full' ? full : D);
    }
    if (g.phase === 'shop'){ g.passed = [true, true]; endShop(g); }
    raidPlayRound(g, (game, i) => kind === 'legacy' && i !== seat ? legacyRaidMobilize(game, i)
      : aiMobilize(game, i, 1, kind === 'adaptive' && i !== seat ? fixed : D));
  }
  const a = g.players[seat].score, b = g.players[1-seat].score;
  const winner = g.over ? g.winner : a === b ? -1 : a > b ? seat : 1 - seat;
  return {score:scoreFor(winner, seat), won:g.over && winner === seat, rounds:g.round, capped:!g.over, scripted};
}
const horizons = {
  short:DEPTH.train,
  fixed:{...DEPTH.train, raidAdaptive:false, search:{...DEPTH.train.search, raidAdaptive:false}},
  full:{...DEPTH.train, search:{...DEPTH.train.search, raidHorizon:40, po:1}}
};
`;

function run({kind, seeds}){
  const page = fs.readFileSync(html, 'utf8');
  const snapshot = JSON.parse(page.match(/<script type="application\/json" id="snapshot">([\s\S]*?)<\/script>/)[1]);
  const context = vm.createContext({genome:snapshot.brain.champ, kind,
    progress:() => parentPort.postMessage({completed:1})});
  vm.runInContext(engineSource(html) + '\n' + legacy + '\n' + setup, context, {filename:'raid engine and audit'});
  const pair = new vm.Script("kind === 'speed' ? [auditGame(kind, seed, 0)] : [0, 1].map(seat => auditGame(kind, seed, seat))");
  const start = performance.now();
  const pairs = seeds.map(seed => {
    context.seed = seed;
    const result = pair.runInContext(context);
    context.progress();
    return result;
  });
  return {pairs, seconds:(performance.now() - start) / 1000};
}

function summarize(kind, results){
  const pairs = results.flatMap(r => r.pairs), games = pairs.flat();
  const averages = pairs.map(pair => pair.reduce((s, game) => s + game.score, 0) / pair.length);
  const mean = averages.reduce((s, x) => s + x, 0) / averages.length;
  // Paired-seed bootstrap. Resample whole pairs so the two seats remain linked.
  let state = 333;
  const bootstrap = Array.from({length:4000}, () => {
    let sum = 0;
    for (let k = 0; k < pairs.length; k++){
      state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
      sum += averages[Math.floor(state / 4294967296 * pairs.length)];
    }
    return sum / pairs.length;
  }).sort((a, b) => a - b);
  const pct = n => (n * 100).toFixed(1) + '%';
  const rounds = games.reduce((s, game) => s + game.rounds, 0) / games.length;
  const time = results.reduce((s, chunk) => s + chunk.seconds, 0) / games.length;
  const score = kind === 'speed' ? '—' : pct(mean);
  let low = bootstrap[100], high = bootstrap[3899];
  if (low === high){
    // An identical result on every seed gives a degenerate bootstrap. Give the
    // effective number of independent seeds the conservative Wilson interval.
    const n = pairs.length, z = 1.96, center = mean + z * z / (2 * n), scale = 1 + z * z / n;
    const margin = z * Math.sqrt((mean * (1 - mean) + z * z / (4 * n)) / n);
    low = (center - margin) / scale;
    high = (center + margin) / scale;
  }
  const interval = kind === 'speed' ? '—' : pct(low) + '–' + pct(high);
  const realWins = kind === 'speed' ? '—' : games.filter(g => g.won).length;
  const activations = ['legacy', 'full', 'adaptive', 'speed'].includes(kind) ? '—' : games.filter(g => g.scripted > 0).length;
  console.log('| ' + [titles[kind], games.length, score, interval, realWins, activations, rounds.toFixed(2), games.filter(g => g.capped).length, time.toFixed(2)].join(' | ') + ' |');
}

if (!isMainThread){
  parentPort.postMessage(run(workerData));
} else {
  const {values} = parseArgs({options:{scenario:{type:'string', default:'all'}, pairs:{type:'string'}, seed:{type:'string', default:'20261129'}, jobs:{type:'string', default:String(Math.min(6, availableParallelism()))}}});
  const kinds = values.scenario === 'all' ? [...scenarios, 'speed'] : [values.scenario];
  const seed = Number(values.seed), jobs = Number(values.jobs);
  if (!kinds.every(kind => scenarios.includes(kind) || kind === 'speed' || kind === 'adaptive') || !Number.isInteger(jobs) || jobs < 1 || !Number.isSafeInteger(seed)) throw new Error('Invalid scenario, seed or worker count');
  console.log('| Scenario | Games | Game score | Paired 95% CI | Wins under Raid rules | Games with scripted buys | Avg rounds | Round cap | Sec/game |');
  console.log('| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |');
  for (const kind of kinds){
    const n = Number(values.pairs ?? (kind === 'legacy' ? 100 : kind === 'speed' ? 20 : 50));
    if (!Number.isInteger(n) || n < 1) throw new Error('Sample size must be a positive integer');
    const workers = Math.min(n, kind === 'speed' ? 1 : jobs);
    const groups = Array.from({length:workers}, () => []);
    for (let k = 0; k < n; k++) groups[k % workers].push(seed + k);
    let done = 0;
    const output = await Promise.all(groups.map(seeds => new Promise((resolve, reject) => {
      const worker = new Worker(new URL(import.meta.url), {workerData:{kind, seeds}});
      worker.on('message', message => {
        if (message.completed){
          done += message.completed;
          if (n >= 20 && done % 10 === 0) process.stderr.write(titles[kind] + ' ' + done + '/' + n + '\n');
        } else resolve(message);
      });
      worker.once('error', reject);
      worker.once('exit', code => { if (code) reject(new Error('Audit worker exited with code ' + code)); });
    })));
    summarize(kind, output);
  }
}
