// Golden harness: extract pure JS logic from v2.9 and record outputs.
// Run: node tools/make_goldens.js  -> goldens/goldens.json
const fs = require("fs"), path = require("path");
const root = path.join(__dirname, "..");
const html = fs.readFileSync(path.join(root, "../sky-bounty-publish/index.html"), "utf8");
const js = [...html.matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)][1][1];

function extractFn(name) {
  const i = js.indexOf("function " + name + "(");
  if (i < 0) throw new Error("missing " + name);
  let d = 0, j = js.indexOf("{", i);
  for (let k = j; k < js.length; k++) {
    if (js[k] === "{") d++;
    if (js[k] === "}" && --d === 0) return js.slice(i, k + 1);
  }
  throw new Error("unbalanced " + name);
}
function extractVar(name) {
  const i = js.indexOf("var " + name + "=");
  if (i < 0) throw new Error("missing var " + name);
  let d = 0;
  for (let k = i; k < js.length; k++) {
    if ("{[".includes(js[k])) d++;
    if ("}]".includes(js[k])) d--;
    if (js[k] === ";" && d === 0) return js.slice(i, k + 1);
  }
  throw new Error("unbalanced var " + name);
}

const SET = { aiScale: 50, difficulty: "normal", realism: {}, hullRegen: false, autoLevel: true };
const S = { jet: "kestrel", upgrades: {}, stars: {} };
let worldCfg = { biome: "forest", seed: 42, time: "golden", weather: "clear" };
const craters = [], craterHash = {};
const towerPos = { x: 520, z: -320 };
const _sd = { v: 0, vel: 0 };
const WORLD = 8000, BOUND_R = 7200, CRATER_CELL = 384;

const code = [
  extractVar("ECONOMY"), extractVar("JETS"), extractVar("UPGRADES"),
  extractVar("BOUNTIES"), extractVar("DIFF_PRESETS"), extractVar("DIFF_LABELS"),
  extractVar("BIOMES"), extractVar("REGION_ORDER"), extractVar("REGIONS"),
  extractVar("CRATER_TIERS"), extractVar("CITY"),
  "var REGION_W={forest:0,desert:0,swamp:0,snow:0,plains:0,coast:0,city:0,radial:0};",
  "var _rwMemoX=NaN,_rwMemoZ=NaN,_rwMemoSeed=-1;",
  ...["lerp","aiT","diff","freeCap","rzT","assistT","realism","rand","smoothstep",
      "vnoise","biome","homeRegion","regionWeights","regionAt","baseHeightAt",
      "craterCells","cratersNear","deformAt","scorchAt","heightAt","jetDef",
      "upgLevel","stats","smoothDamp","upgradeCost"].map(extractFn),
].join("\n");
eval(code + `
;globalThis.__g = {rand,vnoise,baseHeightAt,heightAt,regionAt,regionWeights,
  deformAt,diff,realism,freeCap,stats,smoothDamp,upgradeCost,
  ECONOMY,JETS,UPGRADES,BOUNTIES,CRATER_TIERS,BIOMES};`);
const g = globalThis.__g;
const r6 = v => Math.round(v * 1e6) / 1e6;

const goldens = { source: "sky-bounty v2.9 index.html", generated: "tools/make_goldens.js" };
// RNG sequence
goldens.rand = Array.from({length: 32}, (_, i) => r6(g.rand(i * 1.37 + 0.5)));
goldens.vnoise = [[0,0],[1.5,2.5],[-37.2,91.8],[1000,1000]].map(([x,z]) => r6(g.vnoise(x,z)));
// Terrain + regions: 3 seeds x 3 biomes x grid
goldens.terrain = {};
for (const seed of [42, 7, 12345]) for (const biome of ["forest","desert","coast"]) {
  worldCfg = { biome, seed, time: "golden", weather: "clear" };
  const pts = [];
  for (let x = -6000; x <= 6000; x += 1500)
    for (let z = -6000; z <= 6000; z += 1500)
      pts.push({ x, z, h: r6(g.baseHeightAt(x, z)), region: g.regionAt(x, z) });
  goldens.terrain[`${biome}/${seed}`] = pts;
}
worldCfg = { biome: "forest", seed: 42, time: "golden", weather: "clear" };
// Crater deformation (analytic; water level cap = biome water)
goldens.craters = {};
for (const [tier, t] of Object.entries(g.CRATER_TIERS)) {
  craters.length = 0; for (const k in craterHash) delete craterHash[k];
  const c = { x: 0, z: 0, r: t.r, depth: t.depth, rim: t.rim, scorch: t.scorch, tier };
  craters.push(c);
  craterHash["0_0"] = [c]; craterHash["-1_0"] = [c]; craterHash["0_-1"] = [c]; craterHash["-1_-1"] = [c];
  goldens.craters[tier] = [0, 0.5, 1, 1.1, 1.5].map(f => r6(g.deformAt(t.r * f, 0)));
}
goldens.waterLevel = Object.fromEntries(Object.entries(g.BIOMES).map(([k,v]) => [k, v.water]));
// Difficulty / realism / economy
goldens.diff = {}; goldens.realism = {}; goldens.freeCap = {};
for (const scale of [0, 25, 50, 75, 100]) {
  SET.aiScale = scale;
  goldens.diff[scale] = Object.fromEntries(Object.entries(g.diff()).map(([k,v]) => [k, typeof v === "number" ? r6(v) : v]));
  goldens.realism[scale] = Object.fromEntries(Object.entries(g.realism()).map(([k,v]) => [k, typeof v === "number" ? r6(v) : v]));
  goldens.freeCap[scale] = g.freeCap();
}
SET.aiScale = 50;
goldens.jets = g.JETS.map(j => ({ id: j.id, price: j.price, speed: j.speed, agility: j.agility, armor: j.armor, cannon: j.cannon, missiles: j.missiles, radar: j.radar }));
goldens.stats = {};
for (const j of g.JETS) { S.jet = j.id; S.upgrades = {};
  goldens.stats[j.id] = Object.fromEntries(Object.entries(g.stats()).map(([k,v]) => [k, r6(v)])); }
S.jet = "kestrel"; S.upgrades = { engine: 5, armor: 5, missiles: 5, cannon: 5, radar: 5, flares: 5 };
goldens.statsMaxed = Object.fromEntries(Object.entries(g.stats()).map(([k,v]) => [k, r6(v)]));
goldens.upgradeCosts = g.UPGRADES.map(u => ({ id: u.id, costs: [0,1,2,3,4].map(l => g.upgradeCost(u, l)) }));
goldens.bounties = g.BOUNTIES.map(b => ({ id: b.id, payout: b.payout, hp: b.hp, speed: b.speed, agility: b.agility }));
goldens.economy = g.ECONOMY;
// smoothDamp trace (flight input smoothing)
let cur = 0, vel = 0; const trace = [];
for (let i = 0; i < 30; i++) { const o = g.smoothDamp(cur, 1, vel, 8.5, 1/120); cur = o.v; vel = o.vel; trace.push(r6(cur)); }
goldens.smoothDampPitch = trace;

fs.mkdirSync(path.join(root, "goldens"), { recursive: true });
fs.writeFileSync(path.join(root, "goldens/goldens.json"), JSON.stringify(goldens, null, 1));
console.log("goldens written:", Object.keys(goldens).join(", "));
console.log("terrain sets:", Object.keys(goldens.terrain).length, "x", goldens.terrain["forest/42"].length, "pts");
