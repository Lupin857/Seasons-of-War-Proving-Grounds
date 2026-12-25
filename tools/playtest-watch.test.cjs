const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {setTimeout: wait} = require('node:timers/promises');
const {watchInbox} = require('./playtest-watch.cjs');

function fixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(),'oasis-watch-'));
  const root = path.join(dir,'reports');
  const rows = [];
  let stop;
  t.after(() => {
    stop?.();
    fs.rmSync(dir,{recursive:true,force:true});
  });
  function write(id, name, data) {
    const folder = path.join(root, id);
    fs.mkdirSync(folder,{recursive:true});
    fs.writeFileSync(path.join(folder,name), typeof data === 'string' ? data : JSON.stringify(data));
  }
  function note(id, fields={}) {
    write(id,'note.json',{action:'send',image:false,message:'Tray retracts too fast',
      view:{phase:'shop',round:2},...fields});
  }
  function start(pollMs) {
    stop = watchInbox({root, pollMs, onReport:row => rows.push(row)});
    return stop;
  }
  return {dir,rows,note,start,write};
}

test('a send spanning startup is tracked once, independent of a delayed receipt', async t => {
  const {backlog} = require('./playtest-backlog.cjs');
  const {dir,rows,note,start,write} = fixture(t);
  const id = '123-1-1';
  write(id,'note.json','{');
  start(25);
  note(id,{message:'Normal map missing from the card in flight'});
  await t.waitFor(() => assert.equal(rows.length,1));
  assert.equal(rows[0].suggestedOwner,'rendering');
  backlog(dir,[id,'investigating','Compare held and moving materials']);
  write(id,'reply.json',{received:true,category:'presentation'});
  const [row] = backlog(dir,['--status','investigating']);
  assert.equal(row.id,rows[0].id);
  assert.equal(row.delivery,'received');
  assert.equal(row.suggestedOwner,rows[0].suggestedOwner);
  await wait(150);
  assert.equal(rows.length,1);
});

test('new Sends only, no history, Save notes, duplicate receipts or 20-item cutoff', async t => {
  const {rows,note,start,write} = fixture(t);
  note('100-1-1');
  const stop = start(250);
  note('101-1-1',{action:'local'});
  note('ignore');
  const ids = Array.from({length:32},(_,i) => (200+i)+'-1-1');
  for (const id of ids) note(id);
  await t.waitFor(() => assert.equal(rows.length,ids.length));
  assert.deepEqual(rows.map(row=>row.id),ids);
  assert.equal(rows[0].status,'unconfirmed');
  assert.equal(rows[0].phase,'shop');
  assert.ok(rows[0].suggestedOwner);
  write(ids[0],'reply.json',{received:true,category:'interaction'});
  note('300-1-1');
  await t.waitFor(() => assert.equal(rows.length,ids.length+1));
  assert.equal(rows.at(-1).id,'300-1-1');
  stop();
  note('301-1-1');
  await wait(300);
  assert.equal(rows.length,ids.length+1);
});

test('polling catches late directory, partial notes and missing frames without a filesystem watch', async t => {
  const {rows,note,start,write} = fixture(t);
  t.mock.method(fs,'watch',()=>{throw Error('unavailable')});
  start(20);
  write('1-1-1','note.json','{');
  note('2-1-1',{image:true});
  note('3-1-1');
  write('3-1-1','reply.json',{category:'animation',received:true});
  await t.waitFor(() => assert.equal(rows.length,1));
  assert.equal(rows[0].id,'3-1-1');
  assert.equal(rows[0].category,'animation');
  assert.equal(rows[0].status,'received');
  note('1-1-1');
  write('2-1-1','frame.png','fake screenshot');
  await t.waitFor(() => assert.equal(rows.length,3));
  assert.deepEqual(rows.map(row=>row.id),['3-1-1','1-1-1','2-1-1']);
});
