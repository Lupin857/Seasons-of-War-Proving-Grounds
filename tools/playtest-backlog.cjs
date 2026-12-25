// Sent notes form the backlog. Only development decisions are saved separately.
const fs = require('node:fs');
const path = require('node:path');
const {parseArgs} = require('node:util');
const {listReportIds,readReport,summary,suggestedOwner,root} = require('./playtest-inbox.cjs');

const statuses = ['received','investigating','awaiting-design','implemented','ready-to-playtest','verified'];
const usage = [
  'node tools/playtest-backlog.cjs [--status STATUS] [--all]',
  'node tools/playtest-backlog.cjs REPORT_ID [STATUS ["decision"]]',
  'Lists the newest 20 sent reports. --all removes the limit.',
  'Status tracks development. Delivery tracks the Codex receipt.',
  'Omit the decision to retain it. Use an empty string to clear it.',
  'Statuses: ' + statuses.join(', ')
].join('\n');

function readProgress(file) {
  if (!fs.existsSync(file)) return {status:'received', decision:'', updatedAt:null};
  const progress = JSON.parse(fs.readFileSync(file,'utf8'));
  if (!statuses.includes(progress?.status) || typeof progress.decision !== 'string') {
    throw new Error('Invalid progress in ' + path.basename(file));
  }
  return progress;
}

function saveProgress(file, progress) {
  // A separate file per report lets specialists update different IDs independently.
  fs.mkdirSync(path.dirname(file), {recursive:true});
  const temp = file + '.' + process.pid + '.tmp';
  try {
    fs.writeFileSync(temp, JSON.stringify(progress,null,2)+'\n', {mode:0o600});
    fs.renameSync(temp,file);
  } finally {
    fs.rmSync(temp,{force:true});
  }
}

function backlog(dir,args) {
  const {values,positionals} = parseArgs({args, allowPositionals:true, options:{
    all:{type:'boolean'}, status:{type:'string'}
  }});
  const [id,status,comment] = positionals;
  const selected = id !== undefined;
  if (positionals.length > 3 || (selected && (values.all || values.status !== undefined))) {
    throw new Error(usage);
  }
  const wanted = status ?? values.status;
  if (wanted !== undefined && !statuses.includes(wanted)) throw new Error(usage);
  const reports = path.join(dir,'reports');
  const ids = listReportIds(reports);
  if (selected && !ids.includes(id)) throw new Error('Unknown report ID.');
  const rows = [];
  for (const key of selected ? [id] : ids) {
    let report;
    try {
      report = readReport(reports,key);
    } catch {
      // The desktop client may still be writing the latest report.
      if (selected) throw new Error('Incomplete report.');
      continue;
    }
    if (report.action !== 'send') continue;
    const file = path.join(dir,'backlog',key+'.json');
    const progress = readProgress(file);
    if (values.status && progress.status !== values.status) continue;
    if (status) {
      progress.status = status;
      if (comment !== undefined) progress.decision = comment.trim();
      progress.updatedAt = new Date().toISOString();
      saveProgress(file,progress);
    }
    const {status:delivery,...note} = summary(report);
    rows.push({...note, delivery, status:progress.status, suggestedOwner:suggestedOwner(report),
      decision:progress.decision, updatedAt:progress.updatedAt});
    if (!values.all && rows.length === 20) break;
  }
  if (selected && !rows.length) throw new Error('Only submitted reports belong in the backlog.');
  return rows;
}

module.exports = {backlog};
if (require.main === module) {
  try {
    const args = process.argv.slice(2);
    if (args[0] === '--help') console.log(usage);
    else for (const row of backlog(path.dirname(root),args)) console.log(JSON.stringify(row));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
