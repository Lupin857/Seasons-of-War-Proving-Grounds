const test = require('node:test');
const assert = require('node:assert/strict');
const {EventEmitter} = require('node:events');
const {PassThrough} = require('node:stream');
const fs = require('node:fs'), path=require('node:path'), os=require('node:os');
const {request,run,failure}=require('./playtest.cjs');
const note = {message:'hello " & calc.exe --image stolen.png 🪴', view:{round:1},recent:[]};
test('message stays on stdin, only the approved frame can be attached', t=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'oasis-report-'));
  const image=path.join(dir,'frame.png');
  t.after(()=>{fs.unlinkSync(image);fs.rmdirSync(dir)});
  assert.throws(()=>request(dir,{...note,image:true}),/Missing screenshot/);
  fs.writeFileSync(image,'test');
  const plain=request(dir,note);
  assert(!plain.args.join(' ').includes('image'));
  assert(!plain.args.join(' ').includes('calc'));
  assert(plain.args.includes('read-only'));
  assert(plain.prompt.includes('🪴'));
  const full=request(dir,{...note,image:true});
  assert(full.args.includes('--image='+image));
});
function mock(code, output) {
  return (_exe,args,options)=>{
    assert.equal(options.shell,false);
    const child=new EventEmitter();
    for (const k of ['stdin','stdout','stderr']) child[k]=new PassThrough();
    child.stdin.on('finish',()=>{
      child.stdout.write(output);
      child.emit('close',code);
    });
    return child;
  };
}
test('store only a receipt and category for a completed delivery',async()=>{
  const stream='{"type":"item.completed","item":{"type":"agent_message","text":"Yes ✅"}}\n{"type":"turn.completed"}\n';
  assert.deepEqual(await run('.',note,mock(0,stream)),{received:true,category:'other'});
  assert.deepEqual(await run('.',note,mock(0,stream.replace(/Yes [^"]+/, 'interaction'))),{received:true,category:'interaction'});
  assert((await run('.',note,mock(0,stream.split('\n')[0]))).error);
  assert(!request('.',{...note,recent:['old conversation']}).prompt.includes('old conversation'));
  assert((await run('.',note,mock(1,stream))).error);
  assert((await run('.',note,mock(0,'garbage'))).error);
});
test('diagnostics do not leak raw errors',()=>{
  assert(!failure('access is denied some-private-path').includes('some-private-path'));
  assert.match(failure('401'),/Sign in/);
});
