
/* Card art from the Dextrous exports (art/<Oasis name>.webp). A card shows its art only while its numbers still match
   the card sheet; once the Balance Lab changes them, the game draws the card itself so it never shows a wrong number. */
const OASIS_ART = new Set(["Altar of Sublimation", "Ambusher", "Arsonist", "Assassin", "Battle Axe", "Brawler", "Corpse Looter", "Dew Collector", "Dowser Initiate", "Dowser Oracle", "Dowser's Bathhouse", "Dowser's Blessing", "Drifter Camp", "Drifter", "Executioner", "Fencer", "Field Medic", "Foolish Wanderer", "Healing Balm", "Heirloom Blade", "Infirmary Tent", "Interceptor", "Lance", "Man-at-arms", "Marksman", "Might", "Mobile Workshop", "Moisture Harvester", "Mounted Lancer", "Namaki Fishmonger", "Namaki Warleader", "Namaki Warrior", "Night Watchman", "Novice Soldier", "Pack Beasts", "Pipewalker", "Poison Oil", "Ration Line", "Recruiter", "Sand Sailor", "Scholar", "Scrap Cannon", "Scrapyard", "Sellsword", "Shield", "Slinger", "Smithy", "Spineless Recruit", "Sump Guardsman", "Sump Underdog", "The Bazaar", "The Fence", "Training Yard", "Training", "Veteran Soldier", "War Banner", "War Drums", "War Horn", "Wind Farm", "Zweihander"]);
const TOK_ART = {arm:'Might', tr:'Training', sh:'Shield'};
// cards whose rules changed after the Dextrous export: drawn by the game until new art is exported
const OASIS_STALE = new Set();
function artChanged(name, kind){
  const o = kind === 'u' ? ORIG.DEFS[name] : ORIG.BDEFS[name], d = kind === 'u' ? DEFS[name] : BDEFS[name];
  if (!o || !d) return true;
  const keys = kind === 'u' ? ['c', 'p', 'v', 'x', 'm'] : ['c', 'lv'];
  return keys.some(k => JSON.stringify(o[k]) !== JSON.stringify(d[k]));
}
const OASIS_SMALL_ORIGINAL = new Set(['Drifter', 'Might', 'Moisture Harvester', 'Shield', 'Training']);
function artURL(name, kind, full = false){
  if (!name) return null;
  kind = kind || (DEFS[name] ? 'u' : 'b');
  const n = dispName(name);
  if (!OASIS_ART.has(n) || OASIS_STALE.has(n) || artChanged(name, kind)) return null;
  const small = !full && !OASIS_SMALL_ORIGINAL.has(n) && typeof compact === 'function' && compact();
  return (small ? 'art/table/' : 'art/') + encodeURIComponent(n) + '.webp';
}
const tokArtURL = k => TOK_ART[k] ? 'art/' + TOK_ART[k] + '.webp' : null;
const artImg = (url, alt) => `<img class="cart" src="${url}" alt="${esc(alt || '')}" draggable="false">`;
/* Reusing loaded art. A copied <img> (a flying card, the pop-up) is a new picture the browser must decode again, and
   until it has (Safari can take a while) the card shows blank. Instead, a copy gets a canvas painted from a picture
   that is already loaded: painting is immediate, so a copy is never blank. A picture not loaded yet stays an <img>. */
const ART_READY = new Map();
const MATCH_ART_PENDING = new Map();
const MATCH_OPENING_ART = new WeakMap();
let matchLookaheadQueued = false;
let matchArtCacheQueued = false;
function matchArtSurface(){
  if (!compact()) return 'bazaar';
  return typeof rugSand === 'function' && !rugSand() ? 'rug' : 'sand';
}
function matchArtDecode(src, priority = 'auto'){
  if (MATCH_ART_PENDING.has(src)) return MATCH_ART_PENDING.get(src);
  if (artReady(src)) return null;
  const img = new Image();
  img.fetchPriority = priority;
  img.src = src;
  const pending = (async () => {
    try{ await img.decode(); ART_READY.set(src, img); return null; }
    catch(e){ return src; }
  })().finally(() => MATCH_ART_PENDING.delete(src));
  MATCH_ART_PENDING.set(src, pending);
  return pending;
}
async function prepareMatchArt(surface = matchArtSurface()){
  const paths = [...OASIS_ART].map(name => 'art/' + encodeURIComponent(name) + '.webp');
  paths.push('art/banner.png', 'art/medallion.png');
  if (surface === 'bazaar') paths.push('art/rug/bazaar-rug.webp', 'art/rug/bazaar-sand.webp');
  if (surface === 'rug') paths.push('art/rug/rug_albedo.webp', 'art/rug/rug_normal.webp');
  return (await Promise.all(paths.map(src => matchArtDecode(src)))).filter(Boolean);
}

function matchArtOffline(){
  if (!matchArtCacheQueued){
    matchArtCacheQueued = true;
    // Let the first board and its animation use the connection before warming offline inspection art.
    setTimeout(() => {
      navigator.serviceWorker?.ready.then(r => r.active?.postMessage('warm-art')).catch(() => {});
    }, 5000);
  }
}

async function matchBoardArt(game, view){
  let surface, missing;
  do {
    surface = matchArtSurface();
    const paths = ['art/banner.png', 'art/medallion.png', ...Object.values(TOK_ART).map(n => 'art/' + n + '.webp')];
    if (surface === 'bazaar') paths.push('art/rug/bazaar-rug.webp', 'art/rug/bazaar-sand.webp');
    if (surface === 'rug') paths.push('art/rug/rug_albedo.webp', 'art/rug/rug_normal.webp');
    const card = (n, k) => {
      if (!n) return;
      n = n.replace(/^Jester → .*/, 'Jester');
      const path = artURL(DEFS[n]?.token ? 'Recruit' : n, k);
      if (path) paths.push(path);
    };
    for (const k of ['u', 'b']){
      for (const c of game.disp[k]){
        card(c.name, k);
        for (const n of c.pair || []) card(n, k);
      }
    }
    for (const p of game.players){
      for (const n of Object.keys(p.hand)) card(n, 'u');
      for (const n of [...Object.keys(p.city), ...Object.keys(p.gear)]) card(n, 'b');
    }
    // A resumed Battle can display cards and gear no longer present in either inventory.
    for (const f of view?.battle?.frames.slice(view.frame, view.frame + 2) || []){
      for (const s of f.snap){
        for (const u of [s.charge, ...s.deck, ...s.grave]){
          if (!u) continue;
          card(u.name, 'u');
          card(u.gear, 'b');
        }
      }
    }
    missing = (await Promise.all([...new Set(paths)].map(src => matchArtDecode(src)))).filter(Boolean);
  } while (matchArtSurface() !== surface);
  return missing;
}

function matchOpeningArt(game){
  if (MATCH_OPENING_ART.has(game)) return MATCH_OPENING_ART.get(game);
  const pending = new Promise(resolve => requestAnimationFrame(() => setTimeout(resolve, 0))).then(() => {
    // Opening draws use the already-shuffled decks. The die winner only determines the turn order.
    const preview = structuredClone({...game, rnd:null, rec:null});
    preview.rnd = () => 0;
    preview.firstOverride = 0;
    startShop(preview);
    return matchBoardArt(preview);
  });
  MATCH_OPENING_ART.set(game, pending);
  return pending;
}

function matchShopLookahead(){
  if (matchLookaheadQueued || !G || ui.roll || ui.start || ui.battle || G.phase !== 'shop') return;
  matchLookaheadQueued = true;
  const run = () => {
    matchLookaheadQueued = false;
    if (!G || ui.roll || ui.start || ui.battle || G.phase !== 'shop') return;
    for (const k of ['u', 'b']){
      const deck = k === 'u' ? G.uDeck : G.bDeck;
      // Only prepare the next few likely replacements. Peeking on a copy leaves the real deck order alone.
      for (const name of peekCards(deck.slice(), 3)){
        const src = artURL(name, k);
        if (src) matchArtDecode(src, 'low');
      }
    }
  };
  if (window.requestIdleCallback) requestIdleCallback(run, {timeout:1200});
  else setTimeout(run, 300);
}
document.addEventListener('load', e => { const t = e.target; if (t && t.tagName === 'IMG' && t.naturalWidth){ const k = t.getAttribute('src'); if (k && k.startsWith('art/')) ART_READY.set(k, t); } }, true);
function artReady(src){
  const im = ART_READY.get(src);
  if (im && im.complete && im.naturalWidth) return im;
  for (const i of document.images) if (i.getAttribute('src') === src && i.complete && i.naturalWidth){ ART_READY.set(src, i); return i; }
  return null;
}
// a canvas copy of a card picture, maxW pixels wide at most (the art's own size when not given); null when not loaded
function artCanvas(img, maxW){
  const src = img.getAttribute('src'), im = src && src.startsWith('art/') ? artReady(src) : null;
  if (!im) return null;
  const w = Math.max(1, Math.round(Math.min(im.naturalWidth, maxW || im.naturalWidth))), h = Math.max(1, Math.round(w * im.naturalHeight / im.naturalWidth));
  const c = document.createElement('canvas'); c.width = w; c.height = h;
  try{ const x = c.getContext('2d'); x.imageSmoothingQuality = 'high'; x.drawImage(im, 0, 0, w, h); }catch(e){ return null; }
  c.className = img.className; c.dataset.src = src; c.setAttribute('aria-hidden', 'true');
  if (img.getAttribute('style')) c.setAttribute('style', img.getAttribute('style'));
  return c;
}
// swap every card picture inside a copy for its canvas (cssW: about how wide the copy shows, in CSS pixels)
function solidArt(g, cssW){
  if (!g || !g.querySelectorAll) return g;
  const maxW = cssW ? cssW * Math.min(3, window.devicePixelRatio || 1) * 1.3 : 0;
  for (const i of g.querySelectorAll('img')){
    i.loading = 'eager';
    const c = artCanvas(i, maxW); if (c) i.replaceWith(c);
  }
  return g;
}
