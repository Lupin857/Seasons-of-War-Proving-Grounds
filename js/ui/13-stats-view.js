/* ===================== STATS VIEW ===================== */
// Standard (one set per game length) or Raid card stats; statView ('std' | 'raid') and raidStats live in 00-core.js.
const curStats = () => statView === 'raid' ? raidStats : stats;
let statSort = {k:'press', dir:-1};
let statFilter = {kind:'all', q:''};
// Card stats table columns, in groups. statHide[key] = true hides a column; statHide[group] = true collapses the
// whole group to a narrow stub you can click to open again. Remembered in this browser only.
const STAT_GROUPS = [
  {k:'g0', label:'Verdict', tip:'The balance call, from Pressure: how much the card swings games across every game it appears in.'},
  {k:'g3', label:'Real strength', tip:"Measures that try to separate the card's own effect from who buys it."},
  {k:'g1', label:'Popularity', tip:"How often the card gets bought. Popular isn't the same as strong."},
  {k:'g2', label:'Results', tip:'Raw win rates for players who bought or passed on the card. Skewed by who tends to buy it.'},
  {k:'g4', label:'Raid decks', tip:'Raid only: how decks with this unit did on each front, per raid.', raid:true},
];
const STAT_COLS = [
  {k:'verdict', g:'g0', label:'Verdict'}, {k:'press', g:'g0', label:'Pressure'},
  {k:'adj', g:'g3', label:'Adj. edge'}, {k:'imp', g:'g3', label:'Impact'},
  {k:'take', g:'g1', label:'Taken'}, {k:'n', g:'g1', label:'Bought'}, {k:'cost', g:'g1', label:'Cost'}, {k:'pick', g:'g1', label:'Armies'}, {k:'sold', g:'g1', label:'Sold'},
  {k:'wr', g:'g2', label:'Win % bought'}, {k:'pwr', g:'g2', label:'Win % passed'},
  {k:'ratk', g:'g4', label:'On Atk'}, {k:'ra', g:'g4', label:'Atk wins'}, {k:'rd', g:'g4', label:'Def holds'},
];
const STAT_HIDE_DEFAULT = {pick:true, sold:true, wr:true, pwr:true};
let statHide = LS.get('oasis-stat-hide-v2') || {...STAT_HIDE_DEFAULT}, statPickOpen = false;
const statGroups = () => STAT_GROUPS.filter(G => !G.raid || statView === 'raid');
const statColsShown = g => statHide[g] ? [] : STAT_COLS.filter(c => c.g === g && !statHide[c.k]);
const wrCell = (x, few) => x == null ? '<span class="dim">—</span>' : `<span class="${x >= 0.53 ? 'up' : x <= 0.47 ? 'down' : ''}">${pct(x)}</span>${few ? ' <span class="dim">few</span>' : ''}`;
const pts = x => x == null ? '<span class="dim">—</span>' : `<span class="pts ${x >= 0.03 ? 'up' : x <= -0.03 ? 'down' : ''}"><span class="bar ${x < 0 ? 'lo' : ''}" style="width:${Math.min(48, Math.round(Math.abs(x) * 160))}px"></span>${x >= 0 ? '+' : '−'}${Math.abs(Math.round(x * 100))}</span>`;
const tipMark = t => `<span class="tipmark" data-tip="${esc(t)}" tabindex="0" aria-hidden="false">?</span>`;

/* ---------- Verdict ----------
   From Pressure (Adj. edge × Taken), the balance rule: popular cards shouldn't also be the strongest. */
const VERDICTS = {
  hot:{t:'Too strong', rank:6}, strong:{t:'Strong', rank:5}, fine:{t:'Fine', rank:3}, weak:{t:'Weak', rank:2}, trap:{t:'Trap', rank:1}, na:{t:'Not enough data', rank:0},
};
function verdictOf(r){
  if (r.press == null) return 'na';
  if (r.press >= 0.025 && r.adj >= 0.05) return 'hot';
  if (r.take >= 0.4 && r.adj <= -0.04) return 'trap';
  if (r.press >= 0.01) return 'strong';
  if (r.press <= -0.01 || r.adj <= -0.05) return 'weak';
  return 'fine';
}
const o_ok = r => (r.n || 0) >= 50;

/* ---------- Pairs and counters: only relationships that are significant at 95% ---------- */
let pairView = {mode:'deck', card:'', sort:'lift'};
const PAIR_Z = 1.96, PAIR_MIN = 10;
function pairsHTML(S){
  const U = S.__units || {}, vs = pairView.mode === 'vs';
  const tbl = (pairView.mode === 'deck' ? S.__pairs : pairView.mode === 'adj' ? S.__adj : S.__vs) || {};
  const sep = pairView.mode === 'deck' ? '|' : pairView.mode === 'adj' ? '>' : '~';
  const uwr = n => U[n] && U[n].n ? U[n].w / U[n].n : 0.5;
  let tested = 0;
  let rows = Object.entries(tbl).map(([k, s]) => {
    const [a, b] = k.split(sep), wr = s.w / s.n;
    // compare with what you'd expect from A's own strength and B's own strength added together (each unit's edge over
    // 50% stacks), so two strong units in one deck, or a strong unit facing a weak one, doesn't read as a combo or counter
    const exp = Math.max(0.02, Math.min(0.98, vs ? uwr(a) - uwr(b) + 0.5 : uwr(a) + uwr(b) - 0.5));
    const z = (wr - exp) / Math.sqrt(exp * (1 - exp) / s.n);
    return {a, b, n:s.n, wr, lift:wr - exp, z};
  }).filter(r => r.n >= PAIR_MIN && (!pairView.card || r.a === pairView.card || (!vs && r.b === pairView.card)));
  tested = rows.length;
  rows = rows.filter(r => Math.abs(r.z) >= PAIR_Z);
  rows.sort((x, y) => pairView.sort === 'n' ? y.n - x.n : pairView.sort === 'low' ? x.lift - y.lift : y[pairView.sort] - x[pairView.sort]);
  const total = rows.length; rows = rows.slice(0, 40);
  const unitNames = Object.keys(DEFS).filter(n => n !== 'Recruit' && !DEFS[n].token).sort();
  const bldNames = pairView.mode === 'adj' ? [] : Object.keys(BDEFS).filter(n => n !== 'Field').sort();
  const nm = n => `<span class="cname">${esc(n)}</span>${BDEFS[n] ? '<span class="ckind">building</span>' : ''}`;
  const tip = `Measured per battle${statView === 'raid' ? ' (each raid is one battle)' : ''} from the decks the AIs fielded. ${vs
    ? 'Edge: how much better the first card\'s side does when the enemy has the second card, beyond what both cards\' own win rates predict. Positive = it counters it.'
    : 'Lift: the pair\'s win rate minus what both cards\' own win rates predict. Positive = better together.'}${pairView.mode === 'adj' ? ' Front → behind: the first unit fights directly before the second.' : ''} Only pairs whose difference is significant at 95% confidence (and seen in ${PAIR_MIN}+ battles) are listed; with many pairs tested, about 1 in 20 of the borderline ones can still be a fluke.`;
  return `<div class="panel"><h2>Card pairs and counters${tipMark(tip)}</h2>
    <div class="row">
      <label for="pv-mode">Show</label><select id="pv-mode"><option value="deck" ${pairView.mode==='deck'?'selected':''}>In the same deck</option><option value="adj" ${pairView.mode==='adj'?'selected':''}>Next to each other (front → behind)</option><option value="vs" ${pairView.mode==='vs'?'selected':''}>Against each other (counters)</option></select>
      <label for="pv-card">Card</label><select id="pv-card"><option value="">All cards</option><optgroup label="Units">${unitNames.map(n => `<option ${pairView.card===n?'selected':''}>${esc(n)}</option>`).join('')}</optgroup>${bldNames.length ? `<optgroup label="Buildings">${bldNames.map(n => `<option ${pairView.card===n?'selected':''}>${esc(n)}</option>`).join('')}</optgroup>` : ''}</select>
      <label for="pv-sort">Sort by</label><select id="pv-sort"><option value="lift" ${pairView.sort==='lift'?'selected':''}>${vs ? 'Strongest counters' : 'Best synergy'}</option><option value="low" ${pairView.sort==='low'?'selected':''}>${vs ? 'Worst matchups' : 'Worst synergy'}</option><option value="wr" ${pairView.sort==='wr'?'selected':''}>Win rate</option><option value="n" ${pairView.sort==='n'?'selected':''}>Most common</option></select>
    </div>
    ${rows.length ? `<div class="stickywrap"><table class="sticky"><thead><tr><th scope="col" class="first">${pairView.mode==='adj'?'Front':'Card'}</th><th scope="col">${pairView.mode==='adj'?'Behind it':vs?'Against':'With'}</th><th class="num" scope="col">Battles</th><th class="num" scope="col">Win rate</th><th class="num" scope="col">${vs ? 'Edge' : 'Lift'}</th></tr></thead><tbody>${
      rows.map(r => `<tr><th scope="row" class="first">${nm(r.a)}</th><td>${esc(r.b)}${BDEFS[r.b] ? ' <span class="note">(building)</span>' : ''}</td><td class="num">${r.n.toLocaleString()}</td><td class="num">${pct(r.wr)}</td><td class="num"><span class="bar ${r.lift < 0 ? 'lo' : ''}" style="width:${Math.min(120, Math.round(Math.abs(r.lift) * 300))}px"></span> ${r.lift >= 0 ? '+' : '−'}${Math.abs(Math.round(r.lift * 100))} pts</td></tr>`).join('')
    }</tbody></table></div><p class="note">${total > rows.length ? `Showing ${rows.length} of ` : ''}${total} significant of ${tested.toLocaleString()} pairs tested.</p>` : `<p class="note">No significant pairs yet (${tested.toLocaleString()} tested). Run more stat games.</p>`}
  </div>`;
}

/* ---------- AI habits: buys by round, unspent water, fight order (games recorded after Nov 28, 2026) ---------- */
let habitRound = null;
function habitsHTML(S){
  const H = S.__habits;
  if (!H || !H.games) return `<div class="panel"><h2>AI habits</h2><p class="note">No data yet: AI habits count stat and training games played from now on.</p></div>`;
  const rounds = Object.keys(H.buys).map(Number).filter(r => Object.values(H.buys[r]).reduce((a, b) => a + b, 0) >= 20).sort((a, b) => a - b);
  if (habitRound == null || !rounds.includes(habitRound)) habitRound = rounds[0] ?? null;
  let buys = '<p class="note">Not enough buys recorded yet.</p>';
  if (habitRound != null){
    const t = H.buys[habitRound], all = Object.values(t).reduce((a, b) => a + b, 0), shops = (H.left[habitRound] || {}).n || 1;
    const top = Object.entries(t).sort((a, b) => b[1] - a[1]).slice(0, 10);
    buys = `<div class="row"><span class="seg" role="group" aria-label="Round">${rounds.map(r => `<button type="button" data-act="hr" data-r="${r}" aria-pressed="${r === habitRound}">R${r}</button>`).join('')}</span><span class="note">${(all / shops).toFixed(1)} buys per player this round</span></div>
      <div class="tablewrap"><table><thead><tr><th>Card</th><th class="num">Share of buys</th><th class="num">Bought by</th></tr></thead><tbody>${top.map(([n, c]) =>
        `<tr><th scope="row">${esc(n)}</th><td class="num"><span class="bar" style="width:${Math.round(c / all * 200)}px"></span> ${pct(c / all)}</td><td class="num">${pct(Math.min(1, c / shops))} of players</td></tr>`).join('')}</tbody></table></div>`;
  }
  const lr = Object.keys(H.left).map(Number).filter(r => H.left[r].n >= 20).sort((a, b) => a - b);
  const left = lr.length ? `<div class="tablewrap"><table><thead><tr><th>Round</th><th class="num">Water left</th><th class="num">Spent it all</th><th class="num">Left $3+</th></tr></thead><tbody>${lr.map(r => { const q = H.left[r];
    return `<tr><th scope="row">${r}</th><td class="num">$${(q.s / q.n).toFixed(1)}</td><td class="num">${pct(q.z / q.n)}</td><td class="num"><span class="${q.big / q.n >= 0.25 ? 'down' : ''}">${pct(q.big / q.n)}</span></td></tr>`; }).join('')}</tbody></table></div>`
    : '<p class="note">Not enough Shops recorded yet.</p>';
  const pos = Object.entries(H.pos).filter(([, q]) => q.n >= 20).map(([n, q]) => ({n, c:q.n, first:q.first / q.n, last:q.last / q.n, rel:q.rel / q.n})).sort((a, b) => a.rel - b.rel);
  const order = pos.length ? `<div class="tablewrap" style="max-height:420px;overflow:auto"><table><thead><tr><th>Unit</th><th class="num">Fielded</th><th class="num">Fights first</th><th class="num">Fights last</th><th class="num">Average spot</th></tr></thead><tbody>${pos.map(p =>
    `<tr><th scope="row">${esc(p.n)}</th><td class="num">${p.c.toLocaleString()}</td><td class="num">${pct(p.first)}</td><td class="num">${pct(p.last)}</td><td class="num"><span class="spot"><i style="left:${(p.rel * 100).toFixed(0)}%"></i></span></td></tr>`).join('')}</tbody></table></div>`
    : '<p class="note">Not enough battles recorded yet.</p>';
  return `<div class="panel"><h2>AI habits · ${H.games.toLocaleString()} games${tipMark('From stat and training games played since this panel was added. Buys and fight order count both AIs.')}</h2>
    <div class="habits">
      <div><h3>What it buys${tipMark('Most bought cards in the chosen round, as a share of all buys that round. "Bought by" is the share of players who bought at least one copy (roughly).')}</h3>${buys}</div>
      <div><h3>Water left after the Shop${tipMark('Average water a player still has when the Shop ends (it carries over). A high "Left $3+" means it often found nothing worth buying.')}</h3>${left}</div>
      <div class="wide"><h3>Fight order${tipMark('Where each unit sits in Mobilize order: first fights first. The marker shows its average spot from front (left) to back (right). Drifters not counted.')}</h3>${order}</div>
    </div></div>`;
}

// first-turn advantage: AI games (S.__first) plus your own rated games (Standard only; ME.history entries note who shopped first)
function firstTurnHTML(S){
  const F = S.__first || {n:0, w:0, d:0, rounds:0};
  const tip = 'How often the player who shops first in round 1 wins the game (a coin flip in AI games, the dice roll in yours). 50% means going first doesn\'t matter. Draws count as half a win.';
  let ai;
  if (!F.n) ai = `<p class="note">No data yet.</p>`;
  else {
    const p = F.w / F.n, moe = 1.96 * Math.sqrt(Math.max(p * (1 - p), 0.0001) / F.n), lo = p - moe, hi = p + moe;
    const verdict = F.n < 200 ? 'Too few games to tell yet (aim for 1,000+).'
      : lo > 0.5 ? `Going first is an advantage: somewhere between ${pct(lo)} and ${pct(hi)}.`
      : hi < 0.5 ? `Going second is an advantage: the first shopper wins only ${pct(lo)}–${pct(hi)}.`
      : `No clear first-turn edge (likely ${pct(lo)}–${pct(hi)}).`;
    ai = `<div class="kpis">
        <div class="kpi"><div class="v">${(p * 100).toFixed(1)}%</div><div class="l">First shopper's win rate</div></div>
        <div class="kpi"><div class="v">±${(moe * 100).toFixed(1)}</div><div class="l">95% margin, in points</div></div>
        <div class="kpi"><div class="v">${F.n.toLocaleString()}</div><div class="l">Games counted${F.d ? ` · ${F.d.toLocaleString()} draws` : ''}</div></div>
        <div class="kpi"><div class="v">${(F.rounds / F.n).toFixed(1)}</div><div class="l">Average rounds per game</div></div>
      </div>
      <p><b>${verdict}</b></p>`;
  }
  let mine = '';
  if (statView !== 'raid'){
    let hist = []; try{ hist = ME.history || []; }catch(e){}
    const H = hist.filter(h => h.first === true || h.first === false);
    const split = side => { const a = H.filter(h => h.first === side); return a.length ? `${pct(a.reduce((s, h) => s + h.s, 0) / a.length)} of ${a.length}` : '—'; };
    if (H.length) mine = `<p class="note">Your rated games (last 50): shopped first <b>${split(true)}</b>; AI first <b>${split(false)}</b>.</p>`;
  }
  return `<div class="panel"><h2>First-turn win rate${tipMark(tip)}</h2>${ai}${mine}</div>`;
}
function raidKpisHTML(S){
  const B = S.__raidBase;
  if (!B || !B.a.n) return '';
  return `<div class="kpis"><div class="kpi"><div class="v">${pct(B.a.w / B.a.n)}</div><div class="l">Raids that succeed</div></div>
    <div class="kpi"><div class="v">${pct(B.d.w / B.d.n)}</div><div class="l">Defenses that hold</div></div>
    <div class="kpi"><div class="v">${(B.a.n / Math.max(1, S.__games || 0)).toFixed(1)}</div><div class="l">Raids per game</div></div></div>`;
}
const vsBase = (x, base, few) => x == null ? '<span class="dim">—</span>' : `<span class="${x >= base + 0.03 ? 'up' : x <= base - 0.03 ? 'down' : ''}">${pct(x)}</span>${few ? ' <span class="dim">few</span>' : ''}`;
function statCell(k, r, S){
  switch (k){
    case 'verdict': { const v = r.verdict; return `<span class="flag v-${v}">${VERDICTS[v].t}</span>`; }
    case 'n': return r.n ? r.n.toLocaleString() : '<span class="dim">0</span>';
    case 'pick': return pct(r.pick);
    case 'take': return r.take == null ? '<span class="dim">—</span>' : pct(r.take);
    case 'sold': return r.sold ? `${r.sold.toLocaleString()}${r.buys ? ` <span class="dim">(${pct(Math.min(1, r.sold / r.buys))})</span>` : ''}` : '<span class="dim">0</span>';
    case 'cost': return r.kind === 'Miracle' ? `<span class="dim">+$${r.cost}</span>` : `<span class="dim">${'$'.repeat(r.cost)}</span>`;
    case 'wr': return wrCell(r.wr, r.n < 50);
    case 'pwr': return wrCell(r.pwr);
    case 'imp': return pts(r.imp);
    case 'adj': return pts(r.adj);
    case 'press': return r.press == null ? '<span class="dim">—</span>' : `${r.press >= 0 ? '+' : '−'}${Math.abs(r.press * 100).toFixed(1)}`;
    case 'ratk': return r.ratk == null ? '<span class="dim">—</span>' : pct(r.ratk);
    case 'ra': { const B = S.__raidBase; return vsBase(r.ra, B && B.a.n ? B.a.w / B.a.n : 0.5, r.raN < 30); }
    case 'rd': { const B = S.__raidBase; return vsBase(r.rd, B && B.d.n ? B.d.w / B.d.n : 0.5, r.rdN < 30); }
  }
  return '';
}
function statPickerHTML(){
  const cols = STAT_COLS.filter(c => statGroups().some(G => G.k === c.g));
  const hidden = cols.filter(c => statHide[c.k] || statHide[c.g]).length;
  return `<details class="colpick"${statPickOpen ? ' open' : ''}><summary>Columns${hidden ? ` (${hidden} hidden)` : ''}</summary>
    <div class="cols">${statGroups().map(G => `<fieldset><legend>${G.label}</legend>${STAT_COLS.filter(c => c.g === G.k).map(c =>
      `<label><input type="checkbox" data-col="${c.k}" ${statHide[c.k] || statHide[G.k] ? '' : 'checked'}>${c.label}</label>`).join('')}</fieldset>`).join('')}
      <button type="button" class="small" data-act="sc-def">Default columns</button><button type="button" class="small" data-act="sc-all" ${hidden ? '' : 'disabled'}>Show all</button></div></details>`;
}
const saveStatHide = () => LS.set('oasis-stat-hide-v2', statHide);
function mirStatsHTML(S){
  const M = S.__mir || {}, games = M.__games || 0;
  if (!games || statView === 'raid') return '';
  const rows = Object.keys(MIRS).map(n => { const q = M[n] || {sh:0, n:0, w:0};
    return `<tr><th scope="row">${esc(n)}</th><td class="num">${MIRS[n].s ? '+$' + MIRS[n].s : '+$0'}</td><td class="num">${(q.sh / games).toFixed(2)}</td><td class="num">${(q.n / games).toFixed(2)}</td><td class="num">${q.n ? Math.round(100 * q.w / q.n) + '%' : '—'}</td></tr>`; }).join('');
  return `<div class="panel"><h2>Miracles · ${games.toLocaleString()} games${tipMark('Shown and bought are per game. Win % when bought is biased the same way as the card table.')}</h2>
    <div class="tablewrap"><table><thead><tr><th>Miracle</th><th class="num">Surcharge</th><th class="num">Shown / game</th><th class="num">Bought / game</th><th class="num">Win % when bought</th></tr></thead><tbody>${rows}</tbody></table></div></div>`;
}
function statModeHTML(){
  const dis = job || calState.busy ? 'disabled' : '';
  return `<div class="row lenrow"><span class="eyebrow">Mode</span><div class="seg" role="group" aria-label="Stats mode">
      <button type="button" data-act="sv" data-v="std" aria-pressed="${statView === 'std'}" ${dis}>Standard</button><button type="button" data-act="sv" data-v="raid" aria-pressed="${statView === 'raid'}" ${dis}>Raid</button></div>
    ${statView === 'raid' ? `<span class="note">First to ${RAID.target} · default setup · strongest Raid AI</span>` : ''}</div>
    ${statView === 'raid' ? '' : lenSegHTML()}`;
}
const TIPS = {
  c:'The card. Its type is shown under the name.',
  verdict:'From Pressure. Too strong: Pressure +2.5 or more with an Adj. edge of +5 or more. Strong: Pressure +1.0 or more. Trap: taken 40%+ of the time with an Adj. edge of −4 or worse. Weak: Pressure −1.0 or lower, or an Adj. edge of −5 or worse. Fine: everything else. Not enough data: under 50 purchases (or under 20 in the same score position).',
  press:'Pressure: Adj. edge × Taken, in points. How much the card swings games across every game it shows up in. A strong card that is rarely taken stays low; a popular strong card scores high.',
  adj:'Adjusted edge: how buyers did compared with players in the same position (behind, tied or ahead) when they bought it, in percentage points. Removes most of the "leaders buy it" effect.',
  imp:'Impact: Win % bought minus Win % passed, in percentage points. Needs 20+ purchases and 20+ passes.',
  take:'Of the Shops where a player could have bought this card on their turn, how often they did. Moisture Harvesters and Drifters (always available) count when the player could afford one and had room.',
  n:'How many armies bought this card at least once. Each game has two armies.',
  cost:'Shop price.',
  pick:'Share of all armies that bought this card at least once.',
  sold:'Copies sold back for $1, and roughly what share of purchases that is.',
  wr:'How often a player who bought this card went on to win the game. Biased by who buys it.',
  pwr:'How often players who could have bought this card, but took something else, went on to win.',
  ratk:'Of the raids this unit fought in, the share where it was in the attacking deck.',
  ra:'How often an attacking deck with this unit won its raid. Green/red compare with all attacks.',
  rd:'How often a defending deck with this unit held. Green/red compare with all defenses.',
};
// Redraws keep every scroll box where it was (keepScroll, js/ui/15-sync-roles-ratings.js).
function renderStats(){ return keepingScroll('view-stats', drawStats, this, arguments); }
function drawStats(){
  const S = curStats(), raid = statView === 'raid', games = S.__games || 0;
  if (raid && syncState.ready && typeof loadRaidStats === 'function') loadRaidStats();
  const R = S.__raid || {};
  const cards = ALL_CARDS.filter(c => !(BDEFS[c] && BDEFS[c].n === 0 && !BDEFS[c].always)).concat(raid ? [] : Object.keys(MIRS));
  const rows = cards.map(c => {
    const s = S[c] || {n:0, w:0}, kind = MIRS[c] ? 'Miracle' : DEFS[c] ? 'Unit' : 'Building', cost = MIRS[c] ? MIRS[c].s : (DEFS[c] || BDEFS[c]).c;
    const o = (S.__offer || {})[c], base = S.__base || {}, lead = (S.__lead || {})[c] || {};
    const pwr = o && o.pn ? o.pw / o.pn : null, bwr = o && o.bn ? o.bw / o.bn : null;
    // score-adjusted edge: compare each purchase with how players in the same position (behind / tied / ahead) usually finish
    let adjN = 0, adjS = 0;
    for (const z of ['b','t','a']){ const q = lead[z], bq = base[z]; if (!q || !bq || !bq.n) continue; adjN += q.n; adjS += q.w - q.n * (bq.w / bq.n); }
    const rr = R[c], an = rr ? rr.a.n : 0, dn = rr ? rr.d.n : 0;
    return {c, kind, cost, n:s.n, pick:games ? s.n / (games * 2) : 0, wr:s.n ? s.w / s.n : null,
            pwr, imp:(pwr != null && bwr != null && o.bn >= 20 && o.pn >= 20) ? bwr - pwr : null,
            adj:adjN >= 20 ? adjS / adjN : null, take: o && (o.bn + o.pn) ? o.bn / (o.bn + o.pn) : null,
            sold:((S.__sold || {})[c] || {}).n || 0, buys:o ? o.bn : 0, offered:!!o,
            ratk:an + dn ? an / (an + dn) : null, ra:an ? rr.a.w / an : null, rd:dn ? rr.d.w / dn : null, raN:an, rdN:dn};
  }).filter(r => !raid || r.offered || r.n);   // Raid leaves some cards out (Cathedral, Pack Beasts)
  // pressure: adjusted edge weighted by how often the card is taken — popular AND strong cards score high
  for (const r of rows){ r.press = (r.adj != null && r.take != null && o_ok(r)) ? r.adj * r.take : null; r.verdict = verdictOf(r); r.vrank = VERDICTS[r.verdict].rank; }
  const k = statSort.k === 'verdict' ? 'vrank' : statSort.k, dir = statSort.dir;
  rows.sort((a, b) => {
    const va = a[k] ?? -1, vb = b[k] ?? -1;
    const d = (typeof va === 'string' ? va.localeCompare(vb) : va - vb) * dir;
    return d || (k === 'vrank' ? ((b.press ?? -1) - (a.press ?? -1)) : 0);
  });
  const busy = !!job;
  const th = (key, label, num) => `<th class="${num?'num':''}" data-sort="${key}" scope="col" data-tip="${esc(TIPS[key] || '')}" tabindex="0">${label}<span class="tipmark" aria-hidden="true">?</span>${statSort.k===key ? (statSort.dir>0?' ↑':' ↓') : ''}</th>`;
  const groups = statGroups();
  const shownRows = rows.filter(r => (statFilter.kind === 'all' || r.kind === statFilter.kind) && (!statFilter.q || r.c.toLowerCase().includes(statFilter.q.toLowerCase())));
  const kinds = raid ? ['all','Unit','Building'] : ['all','Unit','Building','Miracle'];
  if (!kinds.includes(statFilter.kind)) statFilter.kind = 'all';
  const thisJob = busy && job.kind === 'sim' && !!job.raid === raid;
  $('view-stats').innerHTML = `<div style="display:flex;flex-direction:column;gap:14px">
    ${statsSaveFailed && !isPlayer() ? `<div class="panel"><p class="err">This browser refused to save the card stats (its storage for this page is full). They are still backed up on the server after each run, and the page restores them from there when it opens.</p></div>` : ''}
    <div class="panel">${statModeHTML()}
      <h2>Card stats · ${raid ? 'Raid' : `first to ${LEN}`}${tipMark(raid ? 'Raid stat games: the strongest Raid AI plays both sides with the default setup, on the exact Raid rules. Raid stats are kept apart from Standard and never train the AI.' : 'Every AI game adds to these numbers: training games and stat games (the champion playing itself). 50% is neutral throughout.')}</h2>
      ${raid ? raidKpisHTML(S) : ''}
      ${syncBarHTML()}
      <div class="row" ${isPlayer() ? 'hidden' : ''}><button type="button" class="primary" data-act="s200" ${busy?'disabled':''}>Run 200 ${raid ? 'Raid ' : ''}stat games</button><button type="button" data-act="s1000" ${busy?'disabled':''}>Run 1,000</button><button type="button" data-act="stop" ${thisJob?'':'disabled'}>Stop</button><span class="note">${thisJob ? `Working… ${job.done} of ${job.total}` : busy ? 'Busy with another job' : `${games.toLocaleString()} games recorded`}</span><span class="grow"></span><button type="button" data-act="clear" ${busy?'disabled':''}>Clear ${raid ? 'Raid ' : ''}stats</button></div>
      <div class="row" ${isPlayer() ? 'hidden' : ''}><label><input type="checkbox" data-act="record-stats" ${captureStatGames ? 'checked' : ''} ${busy ? 'disabled' : ''}> Record games</label>
        ${statGameArchives[statView] ? `<button type="button" data-act="download-stats">Download ${statGameArchives[statView].lines.length} game records</button>` : ''}</div>
    </div>
    <div class="panel">
      <div class="row"><span class="seg" role="group" aria-label="Show">${kinds.map(f => `<button type="button" data-act="sf" data-f="${f}" aria-pressed="${statFilter.kind===f}">${f === 'all' ? 'All cards' : f + 's'}</button>`).join('')}</span>
        <label for="sf-q">Find</label><input type="text" id="sf-q" value="${esc(statFilter.q)}" placeholder="Card name" style="width:12em;font-family:var(--f-body)">
        <span class="grow"></span>${statPickerHTML()}</div>
      <div class="stickywrap"><table class="sticky">
      <thead>
        <tr class="grp"><th scope="colgroup" class="first"></th>${groups.map(G => { const n = statColsShown(G.k).length;
          return `<th scope="colgroup" colspan="${n || 1}" class="${G.k}${n ? '' : ' gstub'}" data-tip="${esc(G.tip)}"><button type="button" class="grpbtn" data-act="sg" data-g="${G.k}" aria-expanded="${!!n}">${n ? '▾' : '▸'} ${G.label}</button><span class="tipmark" aria-hidden="true">?</span></th>`; }).join('')}</tr>
        <tr>${th('c','Card').replace('<th ', '<th class="first" ')}${groups.map(G => { const cs = statColsShown(G.k);
          return cs.length ? cs.map((c, j) => { const x = th(c.k, c.label, c.k !== 'verdict'); return j ? x : x.replace(/class="(num)?"/, `class="$1 ${G.k}"`); }).join('') : `<th scope="col" class="gstub"><span class="sr">${G.label} hidden</span></th>`; }).join('')}</tr></thead>
      <tbody>${shownRows.map(r => `<tr>
        <th scope="row" class="first"><span class="cname">${esc(r.c)}</span><span class="ckind">${r.kind}</span></th>${groups.map(G => { const cs = statColsShown(G.k);
          return cs.length ? cs.map((c, j) => `<td class="${c.k === 'verdict' ? '' : 'num'}${j ? '' : ' ' + G.k}" style="white-space:nowrap">${statCell(c.k, r, S)}</td>`).join('') : '<td class="gstub"></td>'; }).join('')}</tr>`).join('')}</tbody>
    </table></div></div>${pairsHTML(S)}${habitsHTML(S)}${firstTurnHTML(S)}${mirStatsHTML(S)}</div>`;
}
$('view-stats').addEventListener('input', e => {
  if (e.target.id !== 'sf-q') return;
  statFilter.q = e.target.value; const pos = e.target.selectionStart; renderStats();
  const q = $('sf-q'); q.focus(); q.setSelectionRange(pos, pos);
});
$('view-stats').addEventListener('change', e => {
  const id = e.target.id;
  if (id === 'pv-mode') pairView.mode = e.target.value;
  else if (id === 'pv-card') pairView.card = e.target.value;
  else if (id === 'pv-sort') pairView.sort = e.target.value;
  else if (e.target.dataset.col){
    const c = STAT_COLS.find(x => x.k === e.target.dataset.col); if (!c) return;
    if (e.target.checked){
      delete statHide[c.k];
      // ticking a column in a collapsed group opens the group, showing only the ticked columns
      if (statHide[c.g]){ delete statHide[c.g]; STAT_COLS.forEach(x => { if (x.g === c.g && x.k !== c.k && !statHide[x.k]) statHide[x.k] = true; }); }
    } else statHide[c.k] = true;
    saveStatHide();
  }
  else return;
  renderStats();
});
$('view-stats').addEventListener('toggle', e => { if (e.target.classList && e.target.classList.contains('colpick')) statPickOpen = e.target.open; }, true);
$('view-stats').addEventListener('click', e => {
  const s = e.target.closest('th[data-sort]');
  if (s){ const k = s.dataset.sort; statSort = {k, dir: statSort.k === k ? -statSort.dir : (k === 'c' ? 1 : -1)}; renderStats(); return; }
  const t = e.target.closest('[data-act]'); if (!t || t.disabled) return;
  const a = t.dataset.act;
  if (a === 'record-stats'){ captureStatGames = t.checked; return; }
  if (a === 'download-stats'){ downloadStatGames(statView); return; }
  if (a === 'sv'){ if (job || calState.busy) return; statView = t.dataset.v === 'raid' ? 'raid' : 'std'; LS.set('oasis-stat-view', statView); renderStats(); return; }
  if (a === 'hr'){ habitRound = +t.dataset.r; renderStats(); return; }
  if (a === 'sf'){ statFilter.kind = t.dataset.f; renderStats(); return; }
  if (a === 'sg'){
    const g = t.dataset.g;
    // collapsing hides the group; opening it shows its columns again (all of them, if every one had been unticked)
    if (statColsShown(g).length) statHide[g] = true;
    else { delete statHide[g]; if (!statColsShown(g).length) STAT_COLS.forEach(c => { if (c.g === g) delete statHide[c.k]; }); }
    saveStatHide(); renderStats(); return;
  }
  if (a === 'sc-all'){ statHide = {}; saveStatHide(); renderStats(); return; }
  if (a === 'sc-def'){ statHide = {...STAT_HIDE_DEFAULT}; saveStatHide(); renderStats(); return; }
  if (a === 's200') startSim(200);
  if (a === 's1000') startSim(1000);
  if (a === 'stop') stopJob();
  if (a === 'clear'){
    if (t.dataset.confirm !== '1'){ t.dataset.confirm = '1'; t.textContent = 'Click again to clear'; return; }
    if (statView === 'raid'){ raidStats = {}; saveRaidStats(); LS.set('sow-stats-raid-cleared', Date.now()); }
    else { stats = {}; saveStats(); LS.set(lenKey('sow-stats-cleared', statsLen), Date.now()); }
    renderStats();
  }
});
