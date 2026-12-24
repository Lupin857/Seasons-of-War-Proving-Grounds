// Read local reports on demand. Nothing is uploaded or marked as handled.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..', '.playtest', 'reports');
const ids = fs.existsSync(root) ? fs.readdirSync(root).filter(id=>/^\d+-\d+-\d+$/.test(id)).sort().reverse() : [];
const selected = process.argv[2];
if (selected && !ids.includes(selected)) {
  console.error('Unknown report. Run without an ID to list the newest reports.');
  process.exitCode=1;
} else if (!ids.length) console.log('No reports yet.');
else for (const id of selected ? [selected] : ids.slice(0,20)) {
  const dir=path.join(root,id);
  try {
    const read=name=>JSON.parse(fs.readFileSync(path.join(dir,name),'utf8'));
    const {action,image,message,view,time}=read('note.json');
    const result=fs.existsSync(path.join(dir,'reply.json')) ? read('reply.json') : {};
    const status=action==='local'?'local':result.received?'received':result.reply?'answered':result.error?'failed':'unconfirmed';
    const frame=image?path.join(dir,'frame.png'):null;
    console.log(JSON.stringify(selected?{id,time,status,message,view,frame,...result}:
      {id,time,status,category:result.category,phase:view.phase,round:view.round,image,summary:message.slice(0,140)}));
  } catch { console.warn('Incomplete report',id) }
}
