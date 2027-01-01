'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { summarize } = require('./stats.cjs');

// Synthetic outcomes only. Seat zero always wins split pairs.
function fixture(sweeps, lossesBoth) {
  return Array.from({ length: 500 }, (_, i) => {
    const seed = Math.floor(i / 2) + 1, candidateSeat = i % 2;
    const winner = seed <= sweeps ? candidateSeat : seed <= sweeps + lossesBoth ? 1 - candidateSeat : 0;
    return { seed, candidateSeat, winner, goal: 10, seconds: i + 1 };
  });
}

test('all splits, complete seat bias and parallel throughput', () => {
  const rows = fixture(0, 0);
  const a = summarize(rows, 1000);
  assert.deepEqual(summarize(rows.reverse(), 1000), a);
  assert.equal(a.pTwoSided, 1);
  assert.equal(a.significantImprovement, false);
  assert.equal(a.splits, 250);
  assert.equal(a.clusterSE, 0);
  assert.deepEqual(a.bySeat.map(s => s.winRate), [1, 0]);
  assert(a.ci99[0] < 0.4 && a.ci99[1] > 0.6);
  assert.deepEqual(a.speed, {
    wallSeconds: 1000, gamesPerSecond: 0.5, wallSecondsPerGame: 2,
    meanSeconds: 250.5, medianSeconds: 250.5, p95Seconds: 475
  });
});

test('same score, different paired evidence, strict two-sided gate', () => {
  const a = summarize(fixture(8, 0), 1);
  const b = summarize(fixture(9, 1), 1);
  assert.equal(a.wins, 258);
  assert.equal(a.wins, b.wins);
  assert.equal(a.pTwoSided, 2 / 256);
  assert.equal(b.pTwoSided, 22 / 1024);
  assert.equal(a.significantImprovement, true);
  assert.equal(a.meetsTarget, false);
  assert.equal(b.significantImprovement, false);
  assert.equal(summarize(fixture(7, 0), 1).significantImprovement, false);
  assert.equal(summarize(fixture(0, 8), 1).significantImprovement, false);
});

test('60% design target and pair-level uncertainty', () => {
  const a = summarize(fixture(150, 100), 1);
  assert.equal(a.winRate, 0.6);
  assert(a.meetsTarget && a.significantImprovement);
  assert(Math.abs(a.clusterSE - Math.sqrt(0.24 / 249)) < 1e-12);
  assert(a.clusterNormalCi99[0] > 0.51 && a.clusterNormalCi99[1] < 0.69);
  assert(a.ci99[0] < 0.5);
  assert.equal(summarize(fixture(149, 100), 1).meetsTarget, false);
  const perfect = summarize(fixture(250, 0), 1);
  assert.equal(perfect.pTwoSided, 2 ** -249);
  assert.equal(perfect.ci99[1], 1);
});

test('reject partial, duplicate, malformed and unmatched games', () => {
  const rows = fixture(1, 1);
  assert.throws(() => summarize(rows.slice(1), 1), /500 games/);
  assert.throws(() => summarize(rows, 0), /wall time/);
  for (const change of [
    { seed: 0 }, { seed: 251 }, { candidateSeat: 1 }, { candidateSeat: 2 },
    { winner: -1 }, { winner: '1' }, { goal: 9 }, { seconds: NaN }
  ]) {
    assert.throws(() => summarize([{ ...rows[0], ...change }, ...rows.slice(1)], 1));
  }
});
