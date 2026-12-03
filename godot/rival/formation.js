// The browser engine uses original card IDs. Godot saves the printed names.
function rivalDecision(input) {
  const {catalog, match, seat, seed} = input;
  const ids = new Map();
  const printed = new Map();
  for (const group of ['units','buildings','miracles']) {
    for (const [id, card] of Object.entries(catalog[group])) {
      printed.set(id, card.name);
      if (!ids.has(card.name) || card.n > 0) ids.set(card.name, id);
    }
  }
  const id = name => ids.get(name) || name;
  const counts = bag => Object.fromEntries(Object.entries(bag || {}).map(([name,n]) => [id(name),n]));
  const unit = ({name,gear,...stats},translate) => ({...stats,name:translate(name),...(gear ? {gear:translate(gear)} : {})});
  const rnd = mulberry32(seed);
  applyOverrides({units:catalog.units,bldgs:catalog.buildings,mirs:catalog.miracles,rules:catalog.rules});
  const g = newGame({rnd,target:match.target,raid:match.raid,miracles:match.miracles,battleMir:match.battle_miracles,refill:match.refill});
  g.round = match.round;
  g.phase = input.shop ? 'shop' : 'mobilize';
  g.first1 = match.first_attacker ?? match.first;
  g.order = [match.first,1-match.first];
  g.passed = [true,true];
  // Forecast later shops from remaining stock, without revealing future draw order.
  [g.uDeck,g.bDeck] = match.decks.map(deck=>shuffle(deck.map(id).sort(),rnd));
  g.muster = match.discard.map(id).filter(n=>!isMir(n));
  g.salvMir = match.discard.map(id).filter(isMir);
  for (const offer of match.market) {
    if (offer.source !== 'display') continue;
    g.disp[offer.row ? 'b':'u'].push({name:id(offer.name),id:offer.id,at:offer.slot,side:offer.side,mir:offer.miracles.map(id),pair:offer.pair.map(id)});
  }
  if (g.raid) {
    g.raid.bout = match.bout || 0;
    g.raid.points = match.raid_points || [0,0];
  }
  for (const [i,p] of g.players.entries()) {
    const from = match.players[i];
    p.score = (match.scores || [0,0])[i];
    p.money = from.water;
    p.hand = {};
    p.city = counts(from.caravan);
    for (const [name,count] of Object.entries(counts(from.owned))) {
      if (DEFS[name]) p.hand[name]=count;
      else if (isGear(name)) p.gear[name]=count;
    }
    p.mir = from.miracles.map(id);
    const previous = from.formations || {};
    p.prevDeck = previous['']?.map(u=>unit(u,id)) || null;
    for (const u of p.prevDeck || []) if (u.gear) p.equip[u.name]=u.gear;
    if (g.raid) {
      p.raidPrevDeck = {};
      for (const [role,key] of [['Offense','attack'],['Defense','defense']]) {
        for (const [name,n] of Object.entries(counts(from.roster[role]))) {
          (p.raidRoster[name] ||= {})[key]=n;
        }
        if (previous[role]) p.raidPrevDeck[key]=previous[role].map(u=>unit(u,id));
      }
      p.raidSpent = {rec:0,arm:0,sh:0,tr:0,...from.raid_spent,gear:counts(from.raid_spent?.gear)};
    }
  }
  const rival = g.players[seat];
  const rung = RUNGS.find(r=>r.id===match.rival_strength && !r.random) || RUNGS.find(r=>r.id==='f100');
  rival.genome = input.genome;
  rival.skill = {lo:rung};
  const memory = match.rival_memory || {};
  if (memory.persona) rival._nov=memory.persona;
  if (rung.novice && !g.raid) novicePersona(g,seat);
  g.om[seat]=memory.orderModel || null;
  // Observe the last revealed formation only after the battle has finished.
  if (!g.raid && memory.prediction && g.players[1-seat].prevDeck) {
    g.omPending[seat]=memory.prediction;
    g.decks[1-seat]=g.players[1-seat].prevDeck;
    omObserve(g);
    g.decks[1-seat]=null;
  }
  const depth=rungDepth(rung);
  let decision;
  if (input.shop) decision=shopDecision(g,match,seat,id,printed,depth);
  else {
    const deck=aiMobilize(g,seat,60,depth) || [];
    const invalid=validateDeck(g,seat,deck);
    if (invalid) throw new Error(invalid);
    decision=deck.map(u=>unit(u,name=>printed.get(name) || name));
  }
  return {decision,memory:{persona:rival._nov,orderModel:g.om[seat],prediction:g.omPending[seat]}};

}

// Return the next decision against the live offers. Godot animates and commits it,
// then searches the new position, including the actual cards exposed by a peek.
function shopDecision(g,match,seat,id,printed,depth) {
  const name = n=>printed.get(n) || n;
  const role = r=>r==='attack'?'Offense':r==='defense'?'Defense':'';
  const players=match.players;
  const p=players[seat];
  g.turnIdx=g.order.indexOf(seat);
  g.cid=match.serial || 0;
  g.passed=players.map(p=>p.passed);
  g.buys=players.map((p,i)=>({u:p.base_used,b:0,carp:p.workshop_used,fld:p.field_used,
    fav:p.favor,favN:0,wc:0,cap:buyCap(g.players[i])}));
  g.altarPend=players.map(p=>p.altar.length?p.altar.map(id):null);
  g.bmUsed=players.map(p=>p.fence_used);
  g.frozen=players.map(p=>p.frozen.map(o=>({name:id(o.name),id:o.id,kind:o.row?'b':'u',
    pair:o.pair.map(id),mir:o.miracles.map(id)})));
  g.peek=players.map(p=>Object.entries(p.peek || {}).map(([type,pool])=>({by:type==='fence'?'bm':'vis',
    k:pool.row?'b':'u',cards:pool.cards.map(o=>id(o.name))})));
  for(const [i,from] of players.entries()) {
    g.players[i].discArm=from.armed;
    g.players[i].raidTransfer=from.transferred;
    g.players[i].bought=from.bought.map(id);
    g.players[i].mason=Object.fromEntries(Object.entries(from.blessings).map(([n,v])=>[id(n),v]));
  }
  if(g.altarPend[seat]) return {kind:'ability',effect:'altar',name:name(aiAltarPick(g.players[seat],g.altarPend[seat]))};
  if(p.writ>0) {
    const eligible=new Set(p.writ_ids);
    const choice=writPick(g,seat,p.writ).map(x=>name(x.name)).flatMap(n=>match.market.filter(o=>o.name===n&&eligible.has(o.id)))[0];
    return choice?{kind:'ability',effect:'writ',offer_id:choice.id}:{kind:'ability',effect:'finish_writ'};
  }
  let move;
  const sources={du:'display',db:'display',field:'supply',recruit:'supply',vis:'vision',bm:'fence',fz:'frozen',mu:'discard'};
  function query(fn,args) {
    const [src,idx,attachment,,assigned]=args;
    if(fn==='pass') return {kind:'pass'};
    if(fn==='sell') return {kind:'sell',name:name(idx),...(attachment?{role:role(attachment)}:{})};
    if(fn==='raidTransfer') return {kind:'transfer',name:name(src),dest:role(idx)};
    if(fn==='buy') {
      const q={kind:'buy',source:sources[src],name:name(sourceCard(g,seat,src,idx).name)};
      if(src==='du'||src==='db') q.offer_id=g.disp[src.slice(1)][idx].id;
      if(src==='fz') q.offer_id=p.frozen[idx].id;
      if(src==='bm'||src==='vis') q.offer_id=p.peek[sources[src]].cards[idx].id;
      if(assigned) q.role=role(assigned);
      if(attachment) q.attachment=name(attachment);
      return q;
    }
    if(fn==='useFreeze') return {kind:'ability',effect:'freeze',offer_id:g.disp[src.slice(1)][idx].id};
    if(fn==='useBM'||fn==='useVision') return {kind:'ability',effect:fn==='useBM'?'fence':'vision',row:Number(src==='b')};
    const effect={useRedeal:'Upheaval',useDisc:'Patronage',useFavor:'Divine Favor'}[fn];
    return effect ? {kind:'ability',effect} : null;
  }
  // Ignore simulated moves, unsuccessful choices, and nested consequences of a purchase.
  SHOP_WATCH={before(game,who,fn,args){return game===g&&who===seat?query(fn,args):null},
    after(q,accepted){if(!move && q && accepted!==false) move=q}};
  try { aiShopTurn(g,seat,depth); } finally {SHOP_WATCH=null}
  if(!move) throw Error('Browser rival did not decide a shop move');
  return move;
}
