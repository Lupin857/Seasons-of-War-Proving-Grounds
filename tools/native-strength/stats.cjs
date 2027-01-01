'use strict';

const assert = require('node:assert/strict');

// A split contributes exactly 50%. Under equal expected score, an independent
// decisive seed is equally likely to favor either player. At most 250 trials,
// so the first binomial mass and the entire recurrence fit in doubles.
function pairedP(sweeps, lossesBoth) {
  const n = sweeps + lossesBoth;
  const k = Math.min(sweeps, lossesBoth);
  if (2 * k >= n - 1) return 1;
  let mass = 2 ** -n, tail = mass;
  for (let i = 1; i <= k; i++) {
    mass *= (n - i + 1) / i;
    tail += mass;
  }
  return 2 * tail;
}

// Final fixed-sample analysis only. Callers validate provenance, seed
// membership and completed matches before projecting results into rows.
function summarize(rows, wallSeconds) {
  assert(Array.isArray(rows) && rows.length === 500, 'expected 500 games');
  assert(Number.isFinite(wallSeconds) && wallSeconds > 0, 'invalid wall time');
  const seeds = new Map();
  const bySeat = [0, 1].map(candidateSeat => ({ candidateSeat, games: 0, wins: 0 }));
  const times = [];
  for (const { seed, candidateSeat, winner, goal, seconds } of rows) {
    assert(Number.isSafeInteger(seed) && seed > 0, 'invalid seed');
    assert(candidateSeat === 0 || candidateSeat === 1, 'invalid candidate seat');
    assert(winner === 0 || winner === 1, 'missing or invalid winner');
    assert.equal(goal, 10, 'expected 10 VP');
    assert(Number.isFinite(seconds) && seconds > 0, 'invalid game time');
    const pair = seeds.get(seed) ?? [null, null];
    assert.equal(pair[candidateSeat], null, 'duplicate seed and seat');
    const win = Number(candidateSeat === winner);
    pair[candidateSeat] = win;
    seeds.set(seed, pair);
    bySeat[candidateSeat].games++;
    bySeat[candidateSeat].wins += win;
    times.push(seconds);
  }
  const pairs = seeds.size, games = rows.length;
  assert.equal(pairs, 250, 'expected 250 complete seed pairs');
  for (const seat of bySeat) seat.winRate = seat.wins / seat.games;
  const means = Array.from(seeds.values(), ([a, b]) => (a + b) / 2);
  const sweeps = means.filter(x => x === 1).length;
  const lossesBoth = means.filter(x => x === 0).length;
  const splits = pairs - sweeps - lossesBoth;
  const wins = 2 * sweeps + splits, winRate = wins / games;
  const pTwoSided = pairedP(sweeps, lossesBoth);

  // Cluster on the seed. The normal approximation can collapse for a
  // constant sample, so also report a bounded, distribution-free interval.
  const clusterSE = Math.sqrt(means.reduce((s, x) => s + (x - winRate) ** 2, 0)
    / (pairs * (pairs - 1)));
  const interval = radius => [Math.max(0, winRate - radius), Math.min(1, winRate + radius)];
  const ci99 = interval(Math.sqrt(Math.log(2 / 0.01) / (2 * pairs)));
  const clusterNormalCi99 = interval(2.5758293035489004 * clusterSE);

  times.sort((a, b) => a - b);
  const speed = {
    wallSeconds,
    gamesPerSecond: games / wallSeconds,
    wallSecondsPerGame: wallSeconds / games,
    meanSeconds: times.reduce((a, b) => a + b) / games,
    medianSeconds: (times[games / 2 - 1] + times[games / 2]) / 2,
    p95Seconds: times[Math.ceil(games * 0.95) - 1]
  };
  return {
    games, pairs, wins, winRate, bySeat, sweeps, splits, lossesBoth,
    pTwoSided, ci99, clusterSE, clusterNormalCi99,
    significantImprovement: winRate > 0.5 && pTwoSided < 0.01,
    meetsTarget: winRate >= 0.6,
    speed
  };
}

module.exports = { summarize };
