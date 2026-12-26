'use strict';
// Public Node fs.watch contract, using only a new child of the current test
// workspace. No internal APIs, special environment variables, or app changes.
// Execute from a disposable working directory using the Node runtime to test.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const root = fs.mkdtempSync(path.join(process.cwd(), 'scion-node-watch-'));
const file = path.join(root, 'source file.txt');
const moved = path.join(root, 'renamed file.txt');
const watchers = [];
const timeout = 4000;

function watch(target, label) {
  const rec = { label, events: [], failure: null, handle: null, closed: false };
  try {
    rec.handle = fs.watch(target, { recursive: false, encoding: 'utf8' }, (type, filename) => {
      rec.events.push({ type, filename: filename == null ? null : String(filename) });
    });
  } catch (error) {
    console.error('WATCH REGISTER FAILED', label, error.code || error.message);
    throw error;
  }
  rec.handle.on('error', error => { rec.failure = error; });
  rec.handle.on('close', () => { rec.closed = true; });
  watchers.push(rec);
  console.log('WATCH REGISTERED', label);
  return rec;
}

async function idle(rec) {
  // Give platforms with event coalescing time to drain their prior callbacks.
  let length = rec.events.length;
  for (let i = 0; i < 8; ++i) {
    await sleep(200);
    if (rec.failure) throw rec.failure;
    if (rec.events.length === length) return length;
    length = rec.events.length;
  }
  throw new Error(rec.label + ' did not become idle');
}

async function event(rec, from, label, types, names) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    if (rec.failure) throw rec.failure;
    // Null filename is documented: the consumer has to rescan. Count this
    // separately in the log instead of pretending a named event was received.
    const candidate = rec.events.slice(from).find(e =>
      types.includes(e.type) && (e.filename === null || names.includes(e.filename)));
    if (candidate) {
      console.log('WATCH EVENT', label, candidate.type,
        candidate.filename === null ? '(unnamed; rescan required)' : candidate.filename);
      return;
    }
    await sleep(25);
  }
  throw new Error(label + ': no matching callback; received ' + JSON.stringify(rec.events.slice(from)));
}

async function close(rec) {
  if (rec.closed) return;
  rec.handle.close();
  const deadline = Date.now() + timeout;
  while (!rec.closed && Date.now() < deadline) await sleep(25);
  assert.equal(rec.closed, true, rec.label + ' close event');
  if (rec.failure) throw rec.failure;
  console.log('WATCH CLOSED', rec.label);
}

async function main() {
  assert.equal(fs.statSync(root).isDirectory(), true);
  // Accept an equivalent canonical root; the fixture never inspects anything
  // outside its own generated directory.
  assert.equal(fs.statSync(fs.realpathSync(root)).isDirectory(), true);
  const dir = watch(root, 'directory');
  const dirStart = await idle(dir);
  assert.equal(dirStart, 0, 'fresh empty directory watch should be idle');

  fs.writeFileSync(file, 'seed');
  await event(dir, dirStart, 'create', ['rename', 'change'], [path.basename(file)]);
  assert.equal(fs.readFileSync(file, 'utf8'), 'seed');

  const doc = watch(file, 'file');
  const docStart = await idle(doc);
  assert.equal(docStart, 0, 'new file watch should be idle');
  const beforeEdit = await idle(dir);
  fs.writeFileSync(file, 'edit', { flag: 'r+' }); // overwrite without truncate or extension
  // Darwin's libuv kqueue adapter maps NOTE_ATTRIB or NOTE_EXTEND to
  // change; NOTE_WRITE by itself maps to rename. An unchanged pathname and
  // verified same-length new contents are the portable editor observation.
  // https://raw.githubusercontent.com/nodejs/node/v24.22.3/deps/uv/src/unix/kqueue.c
  await event(doc, docStart, 'in-place content edit (file)', ['change', 'rename'], [path.basename(file)]);
  assert.equal(fs.statSync(file).size, 4, 'same-size overwrite');
  await event(dir, beforeEdit, 'in-place content edit (directory)', ['change', 'rename'], [path.basename(file)]);
  assert.equal(fs.readFileSync(file, 'utf8'), 'edit');
  await idle(doc);
  await close(doc);

  const beforeRename = await idle(dir);
  fs.renameSync(file, moved);
  await event(dir, beforeRename, 'rename', ['rename', 'change'], [path.basename(file), path.basename(moved)]);
  assert.equal(fs.existsSync(file), false);
  assert.equal(fs.readFileSync(moved, 'utf8'), 'edit');

  const beforeDelete = await idle(dir);
  const closedCount = doc.events.length;
  fs.unlinkSync(moved);
  await event(dir, beforeDelete, 'delete', ['rename', 'change'], [path.basename(moved)]);
  assert.equal(fs.existsSync(moved), false);
  assert.equal(doc.events.length, closedCount, 'closed file watch emitted another callback');

  const beforeRecreate = await idle(dir);
  fs.writeFileSync(file, 'new!');
  await event(dir, beforeRecreate, 'recreate', ['rename', 'change'], [path.basename(file)]);
  const reopened = watch(file, 'reopened file');
  const reopenedStart = await idle(reopened);
  const beforeAppend = await idle(dir);
  fs.appendFileSync(file, '+');
  await event(reopened, reopenedStart, 'reopened file append', ['change'], [path.basename(file)]);
  await event(dir, beforeAppend, 'reopened directory append', ['change', 'rename'], [path.basename(file)]);
  assert.equal(fs.readFileSync(file, 'utf8'), 'new!+');
  await close(reopened);
  await idle(dir);
  await close(dir);

  let other;
  try {
    other = fs.watch(path.join(root, 'missing.txt'), () => {});
    assert.fail('watch of nonexistent file unexpectedly succeeded');
  } catch (error) {
    assert.equal(error.code, 'ENOENT');
  } finally {
    if (other) other.close();
  }
  console.log('WATCH EXPECTED ERROR ENOENT missing file');
}

main().then(() => {
  // Cleanup below is unconditional; the success marker is emitted afterward.
}, error => {
  console.error('NODE WORKSPACE WATCH FAIL:', error);
  process.exitCode = 1;
}).finally(() => {
  try {
    for (const rec of watchers) if (!rec.closed) rec.handle.close();
    fs.rmSync(root, { recursive: true, force: true });
    assert.equal(fs.existsSync(root), false, 'temporary workspace cleanup');
  } catch (error) {
    console.error('NODE WORKSPACE WATCH CLEANUP FAIL:', error);
    process.exitCode = 1;
  }
  if (!process.exitCode) console.log('NODE WORKSPACE WATCH OK: registration, callbacks, edit, rename, delete, reopen, close and cleanup');
});
