'use strict';
const fs = require('node:fs');
const path = require('node:path');
const {createHash} = require('node:crypto');

const exe = 'Oasis-Playtest.exe', dll = 'bridge.dll';
const build = 'build.txt', receipt = 'native-playtest.json';
const lockName = 'native-playtest.lock';
const files = [exe, dll, build, receipt];
const stat = file => fs.lstatSync(file, {throwIfNoEntry:false, bigint:true});

function plain(file, directory = false) {
  const info = stat(file);
  if (!info || !(directory ? info.isDirectory() : info.isFile()))
    throw Error('Missing, linked or unexpected path: ' + file);
  return info;
}

function directory(dir) {
  if (!path.isAbsolute(dir) || dir.split(/[\\/]/).includes('..'))
    throw Error('Expected absolute path without traversal');
  for (let p = dir; ; p = path.dirname(p)) {
    plain(p, true);
    if (path.dirname(p) === p) break;
  }
}

function digest(file) {
  plain(file);
  const fd = fs.openSync(file, 'r');
  const buffer = Buffer.allocUnsafe(1024 * 1024);
  const hash = createHash('sha256');
  try {
    for (;;) {
      const count = fs.readSync(fd, buffer);
      if (!count) return hash.digest('hex');
      hash.update(buffer.subarray(0,count));
    }
  } finally { fs.closeSync(fd); }
}

function verify(file, expected) {
  if (typeof expected !== 'string' || !/^[a-f0-9]{64}$/i.test(expected) ||
      digest(file) !== expected.toLowerCase()) throw Error('Hash mismatch: ' + file);
}

function checkVersion(version) {
  if (typeof version !== 'string' || !version || version !== version.trim() || /[\x00-\x1f\x7f]/.test(version))
    throw Error('Invalid build version');
}

// Detect partial replacement and on-disk drift. A local receipt is not
// a signature for files from an untrusted source.
function verifySet(output) {
  const live = name => path.join(output,name);
  for (const name of files) plain(live(name));
  const record = JSON.parse(fs.readFileSync(live(receipt),'utf8'));
  checkVersion(record?.version);
  verify(live(dll),record.dllHash);
  verify(live(exe),record.exeHash);
  if (fs.readFileSync(live(build),'utf8') !== record.version+'\n')
    throw Error('Native version mismatch');
  return record;
}

function verifyInstalled(output) {
  directory(output);
  const lock = path.join(output,lockName);
  if (stat(lock)) throw Error('Native installation locked');
  const record = verifySet(output);
  if (stat(lock)) throw Error('Native installation locked');
  return record;
}

function install(output, bundle, {isRunning, beforePublish} = {}) {
  directory(output);
  if (typeof isRunning !== 'function') throw Error('Missing isRunning check');
  const live = name => path.join(output,name);
  function idle() {
    if (isRunning(live(exe)) !== false) throw Error('Player running or status unknown');
  }
  const {version} = bundle;
  checkVersion(version);
  const lock = live(lockName);
  fs.mkdirSync(lock); // A stale lock requires inspection, never automatic removal.
  const staged = name => path.join(lock,name);
  const moved = [], published = [];
  let backup = null, recovery = false;
  try {
    idle();
    for (const [name, source, expected] of [[exe,bundle.exe,bundle.exeHash],[dll,bundle.dll,bundle.dllHash]]) {
      directory(path.dirname(source));
      if (!plain(source).size || path.relative(output,source).split(path.sep).length === 1)
        throw Error('Expected a separate, nonempty staged file');
      fs.copyFileSync(source, staged(name), fs.constants.COPYFILE_EXCL);
      verify(staged(name), expected);
    }
    const record = {exeHash:bundle.exeHash.toLowerCase(), dllHash:bundle.dllHash.toLowerCase(), version};
    fs.writeFileSync(staged(build), version+'\n', {flag:'wx'});
    fs.writeFileSync(staged(receipt), JSON.stringify(record)+'\n', {flag:'wx'});
    // Both publication and rollback need exclusive same-volume links.
    // Detect an unsupported filesystem before moving a previous release.
    fs.linkSync(staged(build),staged('probe'));
    fs.unlinkSync(staged('probe'));

    const existing = files.filter(name => stat(live(name)));
    for (const name of existing) plain(live(name));
    if (existing.includes(dll) || existing.includes(receipt)) {
      if (existing.length !== files.length) throw Error('Unknown DLL or incomplete native installation');
      verifySet(output);
    } else if (existing.length === 1) {
      throw Error('Incomplete legacy installation');
    } else if (existing.length && !/^[a-f0-9]{4,64}(-local)? \d{8}-\d{6}(\r?\n)?$/i.test(fs.readFileSync(live(build),'utf8'))) {
      throw Error('Unknown legacy build stamp');
    }
    idle();
    if (existing.length) backup = fs.mkdtempSync(live('native-backup-'));
    // Withdraw the launcher target before changing anything it can load.
    for (const name of existing) {
      fs.renameSync(live(name),path.join(backup,name));
      moved.push(name);
      if (name === exe) idle();
    }
    // Same-volume links publish complete files without replacing unexpected
    // destinations. Keep the private originals until commit or rollback.
    for (const name of [dll,build,receipt,exe]) {
      if (name === exe) {
        if (beforePublish) beforePublish();
        verify(live(dll),record.dllHash);
        verify(staged(exe),record.exeHash);
        for (const [file,text] of [[build,version],[receipt,JSON.stringify(record)]]) {
          plain(live(file));
          if (fs.readFileSync(live(file),'utf8') !== text+'\n') throw Error('Metadata changed: '+file);
        }
        idle();
      }
      fs.linkSync(staged(name),live(name));
      published.push(name);
    }
    return {backup,...record};
  } catch (error) {
    try {
      for (const name of published.reverse()) {
        const a = plain(live(name)), b = plain(staged(name));
        if (a.dev !== b.dev || a.ino !== b.ino) throw Error('Published file replaced: '+name);
        fs.unlinkSync(live(name));
      }
      for (const name of moved.reverse()) {
        const old = path.join(backup,name);
        plain(old);
        fs.linkSync(old,live(name));
      }
      // Keep a complete backup until every old file has been restored.
      for (const name of moved) fs.unlinkSync(path.join(backup,name));
      if (backup) fs.rmdirSync(backup);
    } catch (failure) {
      recovery = true;
      throw new AggregateError([error,failure], 'Rollback interrupted. Inspect '+lock+' and '+backup);
    }
    throw error;
  } finally {
    if (!recovery) {
      for (const name of files) if (stat(staged(name))) fs.unlinkSync(staged(name));
      fs.rmdirSync(lock);
    }
  }
}

module.exports = {install,verifyInstalled};
