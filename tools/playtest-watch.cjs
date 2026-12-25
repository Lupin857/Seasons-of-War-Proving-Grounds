// Session-only feed of new Sends. The game owns delivery and the receipt.
const fs = require('node:fs');
const inbox = require('./playtest-inbox.cjs');

function watchInbox({
  root = inbox.root,
  onReport = report => console.log(JSON.stringify(report)),
  pollMs = 2000,
} = {}) {
  // A folder may already exist while the desktop is still writing its note.
  const seen = new Set();
  for (const id of inbox.listReportIds(root)) {
    try { inbox.readReport(root,id); seen.add(id) }
    catch { /* Check in-progress sends again on the next scan. */ }
  }
  let watcher, pendingScan, closed = false;

  function schedule() {
    if (closed || pendingScan) return;
    // Coalesce bursts and give Godot time to finish saving the frame and note.
    pendingScan = setTimeout(() => {
      pendingScan = undefined;
      scan();
    }, 100);
  }

  function scan() {
    if (!watcher) {
      try {
        watcher = fs.watch(root, schedule);
        watcher.on('error', () => {
          watcher.close();
          watcher = undefined;
        });
      } catch {
        // The reports directory may not exist yet or may not support watching.
      }
    }
    let ids;
    try { ids = inbox.listReportIds(root) }
    catch { return } // Directory temporarily unavailable. Retry on the next poll.
    for (const id of ids.reverse()) {
      if (seen.has(id)) continue;
      let report;
      try { report = inbox.readReport(root, id) }
      catch { continue } // Incomplete report. Only complete IDs enter seen.
      if (report.action === 'send')
        onReport({...inbox.summary(report), suggestedOwner:inbox.suggestedOwner(report)});
      seen.add(id);
    }
  }

  // A folder event can precede note.json. Polling also covers dropped events.
  scan();
  const poll = setInterval(scan, pollMs);
  return () => {
    closed = true;
    watcher?.close();
    clearTimeout(pendingScan);
    clearInterval(poll);
  };
}

if (require.main === module) {
  const stop = watchInbox();
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
}
module.exports = {watchInbox};
