// Shared, read-only view of local desktop playtest reports.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..', '.playtest', 'reports');
const validId = /^\d+-\d+-\d+$/;

function listReportIds(dir = root) {
  if (!fs.existsSync(dir)) return [];
  return fs.readdirSync(dir, {withFileTypes:true})
    .filter(entry => entry.isDirectory() && validId.test(entry.name))
    .map(entry => entry.name).sort().reverse();
}

function readReport(dir, id) {
  if (typeof id !== 'string' || !validId.test(id)) throw Error('Invalid report ID');
  const folder = path.join(dir,id);
  const read = name => JSON.parse(fs.readFileSync(path.join(folder,name),'utf8'));
  const {action,image,message,view,time} = read('note.json');
  if (typeof message !== 'string' || !view || typeof view !== 'object') throw Error('Incomplete report');
  const frame = image ? path.join(folder,'frame.png') : null;
  if (frame && !fs.existsSync(frame)) throw Error('Missing screenshot');
  const result = fs.existsSync(path.join(folder,'reply.json')) ? read('reply.json') : {};
  const status = action === 'local' ? 'local' : result.received ? 'received' :
    result.reply ? 'answered' : result.error ? 'failed' : 'unconfirmed';
  return {...result,id,time,status,message,view,frame,action,image};
}

function summary({id,time,status,category,view,image,message}) {
  const saved = typeof view.defaults_saved === 'boolean' ? {defaultsSaved:view.defaults_saved} : {};
  return {id,time,status,category,phase:view.phase,round:view.round,image,...saved,summary:message.slice(0,140)};
}

// A triage hint only. A report can still need several different owners.
function suggestedOwner({category,message = ''}) {
  if (/\b(crash(?:ed|es)?|freeze|frozen|unresponsive)\b/i.test(message)) return 'testing';
  if (category === 'rules' || category === 'balance') return category === 'rules' ? 'gameplay' : 'balance';
  if (/\b(normal map|lighting|shadows?|materials?|textures?|shader|brightness)\b/i.test(message)) return 'rendering';
  if (/\b(animat\w*|fade\w*|drag\w*|motion|retract\w*|too fast|too quickly|tilt|clipping|flicker\w*)\b/i.test(message)) return 'animation';
  if (category === 'performance') return 'testing';
  return 'ui';
}

function main(selected) {
  const ids = listReportIds();
  if (selected && !ids.includes(selected)) {
    console.error('Unknown report. Run without an ID to list the newest reports.');
    process.exitCode = 1;
  } else if (!ids.length) console.log('No reports yet.');
  else for (const id of selected ? [selected] : ids.slice(0,20)) {
    try {
      const report = readReport(root,id);
      if (selected) {
        const {action,image,...details} = report;
        console.log(JSON.stringify(details));
      } else console.log(JSON.stringify(summary(report)));
    } catch { console.warn('Incomplete report',id); }
  }
}

if (require.main === module) main(process.argv[2]);
module.exports = {root,listReportIds,readReport,summary,suggestedOwner};
