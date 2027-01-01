'use strict';
const path = require('node:path');
const {execFileSync} = require('node:child_process');

// No interpolated process names or shell commands. A failed process query
// aborts the operation, including when the existing EXE has been backed up.
function isRunning() {
  const ps = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  const count = execFileSync(ps, ['-NoProfile', '-NonInteractive', '-Command',
    "$ErrorActionPreference='Stop'; [System.Diagnostics.Process]::GetProcessesByName('Oasis-Playtest').Length"],
    {windowsHide:true, encoding:'utf8', timeout:15000}).trim();
  if (!/^\d+$/.test(count)) throw Error('Cannot determine running player count');
  return count !== '0';
}

function deliver(repo, args, {validatePair, install, running = isRunning}) {
  const [mode, clean, diagnostic] = args;
  if (args.length !== 3 || !['verify','install'].includes(mode) || clean === diagnostic ||
      ![clean,diagnostic].every(run => /^run-[a-f0-9]{32}$/.test(run))) {
    throw Error('Expected verify or install and two distinct player run IDs');
  }
  if (mode === 'install' && running()) throw Error('Playtest is running. No files changed.');
  const pair = validatePair(repo, clean, diagnostic);
  const version = 'native-' + pair.exeHash.slice(0,12) + '-' + pair.dllHash.slice(0,12);
  if (mode === 'verify') return {verified:version, installed:false};
  return install(path.join(repo,'.playtest'), {...pair,version}, {isRunning:running});
}

if (require.main === module) {
  const root = path.resolve(__dirname,'../..');
  const delivery = require('./install-player.cjs');
  if (process.argv.length === 3 && process.argv[2] === 'check-installed') {
    delivery.verifyInstalled(path.join(root,'.playtest'));
  } else {
    const result = deliver(root, process.argv.slice(2), {
      validatePair: require('./player-pair.cjs').validatePair, install: delivery.install
    });
    console.log(JSON.stringify(result));
  }
}
module.exports = {deliver,isRunning};
