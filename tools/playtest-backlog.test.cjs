const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const {backlog} = require('./playtest-backlog.cjs');

function fixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'oasis-backlog-'));
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}));
  function note(id, action='send') {
    const folder = path.join(dir,'reports',id);
    fs.mkdirSync(folder, {recursive:true});
    fs.writeFileSync(path.join(folder,'note.json'), JSON.stringify({
      message:'The tray retracts too quickly', view:{phase:'shop',round:2}, action, image:false
    }));
    return folder;
  }
  return {dir, note, run:(...args) => backlog(dir,args)};
}

test('new notes appear without writes and delivery can change independently of progress', t => {
  const {dir,note,run} = fixture(t);
  assert.deepEqual(run(), []);
  const id = '100-1-1';
  const folder = note(id);
  const original = fs.readFileSync(path.join(folder,'note.json'),'utf8');
  assert.equal(run()[0].status, 'received');
  assert.equal(run()[0].delivery, 'unconfirmed');
  assert.ok(!fs.existsSync(path.join(dir,'backlog')));
  run(id,'awaiting-design','Decide how fast to clear the tray');
  fs.writeFileSync(path.join(folder,'reply.json'), '{"received":true,"category":"presentation"}');
  const [row] = run(id);
  assert.equal(row.delivery, 'received');
  assert.equal(row.status, 'awaiting-design');
  assert.equal(row.category, 'presentation');
  assert.equal(row.suggestedOwner, 'animation');
  assert.equal(run(id,'implemented')[0].decision, 'Decide how fast to clear the tray');
  assert.equal(run(id,'ready-to-playtest','Try a quick release')[0].decision,'Try a quick release');
  assert.equal(run(id,'verified')[0].status, 'verified');
  assert.equal(fs.readFileSync(path.join(folder,'note.json'),'utf8'), original);
  assert.deepEqual(fs.readdirSync(folder).sort(), ['note.json','reply.json']);
  assert.deepEqual(fs.readdirSync(path.join(dir,'backlog')), [id+'.json']);
});

test('filter applies before limit and incomplete notes do not hide other reports', t => {
  const {dir,note,run} = fixture(t);
  note('100-1-1');
  run('100-1-1','investigating');
  for (let i=101; i<=125; i++) note(i+'-1-1');
  fs.mkdirSync(path.join(dir,'reports','126-1-1'));
  assert.equal(run().length,20);
  assert.equal(run()[0].id,'125-1-1');
  assert.equal(run('--all').length,26);
  const hits = run('--status','investigating');
  assert.equal(hits.length,1);
  assert.equal(hits[0].id,'100-1-1');
  assert.equal(run('--all','--status','received').length,25);
});

test('local drafts stay private and failed sends retain their separate delivery state', t => {
  const {note,run} = fixture(t);
  note('100-1-1','local');
  const folder = note('101-1-1');
  fs.writeFileSync(path.join(folder,'reply.json'),'{"error":"offline"}');
  assert.throws(() => run('100-1-1','verified'));
  const rows = run('--all');
  assert.equal(rows.length,1);
  assert.equal(rows[0].delivery,'failed');
  assert.equal(rows[0].status,'received');
});

test('invalid updates cannot write arbitrary files or overwrite a damaged decision', t => {
  const {dir,note,run} = fixture(t);
  const id = '100-1-1';
  note(id);
  for (const bad of ['../100-1-1','..\\100-1-1','101-1-1','']) {
    assert.throws(() => run(bad,'verified'));
  }
  assert.throws(() => run(id,'done'));
  assert.throws(() => run('--status','done'));
  assert.throws(() => run(id,'verified','a','b'));
  assert.ok(!fs.existsSync(path.join(dir,'backlog')));
  run(id,'investigating');
  const file = path.join(dir,'backlog',id+'.json');
  fs.writeFileSync(file,'{');
  assert.throws(() => run(id,'verified'));
  assert.equal(fs.readFileSync(file,'utf8'),'{');
});
