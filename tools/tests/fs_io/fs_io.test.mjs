import assert from 'node:assert/strict';
import test from 'node:test';
import { state, reset, clearMetrics, deferred, createContext } from './platform.mjs';

let fixtureId = 0;

async function loadModules() {
  const q = `?fixture=${++fixtureId}`;
  const [{ FirmwareManager }, { KeymapsManager }, { StoragePaths }, { createIndexHarness }] = await Promise.all([
    import(`./FirmwareManager.ts${q}`),
    import(`./KeymapsManager.ts${q}`),
    import(`./StoragePaths.ts${q}`),
    import(`./IndexHarness.ts${q}`)
  ]);
  return { FirmwareManager, KeymapsManager, StoragePaths, createIndexHarness };
}

function seedRawFirmware(codeBytes = 4096, varsBytes = 2048) {
  state.rawFiles.set('edk2-aarch64-code.fd', new Uint8Array(codeBytes));
  state.rawFiles.set('edk2-arm-vars.fd', new Uint8Array(varsBytes));
}

function seedRawKeymaps(size = 16384) {
  for (const name of ['en-us', 'en-gb', 'de', 'fr', 'es', 'ja', 'ru']) {
    state.rawFiles.set(`keymaps/${name}`, new Uint8Array(size));
  }
}

test('FirmwareManager.ensureUefi: 0 fs calls on warm call, parallel CODE+VARS on cold, non-fatal VARS, no failure caching', async () => {
  reset();
  const { FirmwareManager } = await loadModules();
  const ctx = createContext('/app/files');
  state.dirs.add('/app/files');
  seedRawFirmware();
  state.defaultDelayMs = 10;

  // Cold run: CODE and VARS extracted concurrently
  const path1 = await FirmwareManager.ensureUefi(ctx);
  assert.equal(path1, '/app/files/edk2-aarch64-code.fd');
  assert.ok(state.files.has('/app/files/edk2-aarch64-code.fd'));
  assert.ok(state.files.has('/app/files/edk2-arm-vars.fd'));
  assert.ok(state.maxInflight >= 2, `Expected CODE and VARS to run concurrently, maxInflight=${state.maxInflight}`);

  // Warm run: 0 filesystem or rawfile calls
  clearMetrics();
  const path2 = await FirmwareManager.ensureUefi(ctx);
  assert.equal(path2, '/app/files/edk2-aarch64-code.fd');
  assert.equal(state.fsCalls.length, 0, 'Warm ensureUefi must perform 0 fs calls');
  assert.equal(state.rawFileCalls.length, 0, 'Warm ensureUefi must perform 0 rawfile calls');

  // Non-fatal VARS failure on a different filesDir still succeeds & caches
  const ctx2 = createContext('/app/files2');
  state.dirs.add('/app/files2');
  state.rawFiles.delete('edk2-arm-vars.fd');
  clearMetrics();
  const path3 = await FirmwareManager.ensureUefi(ctx2);
  assert.equal(path3, '/app/files2/edk2-aarch64-code.fd');
  clearMetrics();
  const path3Warm = await FirmwareManager.ensureUefi(ctx2);
  assert.equal(path3Warm, '/app/files2/edk2-aarch64-code.fd');
  assert.equal(state.fsCalls.length, 0);

  // CODE failure must return null and MUST NOT be cached
  const ctx3 = createContext('/app/files3');
  state.dirs.add('/app/files3');
  state.rawFiles.delete('edk2-aarch64-code.fd');
  const failed = await FirmwareManager.ensureUefi(ctx3);
  assert.equal(failed, null);
  seedRawFirmware();
  const recovered = await FirmwareManager.ensureUefi(ctx3);
  assert.equal(recovered, '/app/files3/edk2-aarch64-code.fd');
});

test('KeymapsManager.ensureKeymaps: 0 fs calls on warm call, parallel 7-file copy, and no failure caching', async () => {
  reset();
  const { KeymapsManager } = await loadModules();
  const ctx = createContext('/app/files');
  state.dirs.add('/app/files');
  seedRawKeymaps();
  state.defaultDelayMs = 8;

  const dir1 = await KeymapsManager.ensureKeymaps(ctx);
  assert.equal(dir1, '/app/files/qemu_data');
  assert.ok(state.maxInflight >= 5, `Expected 7 keymaps written in parallel, maxInflight=${state.maxInflight}`);
  for (const name of ['en-us', 'en-gb', 'de', 'fr', 'es', 'ja', 'ru']) {
    assert.ok(state.files.has(`/app/files/qemu_data/keymaps/${name}`), `Missing keymap ${name}`);
  }

  // Warm call: 0 fs calls
  clearMetrics();
  const dir2 = await KeymapsManager.ensureKeymaps(ctx);
  assert.equal(dir2, '/app/files/qemu_data');
  assert.equal(state.fsCalls.length, 0, 'Warm ensureKeymaps must perform 0 fs calls');
  assert.equal(state.rawFileCalls.length, 0);

  // Failure must not be cached
  const ctxFail = createContext('/app/files-fail');
  state.dirs.add('/app/files-fail');
  state.rawFiles.clear();
  assert.equal(await KeymapsManager.ensureKeymaps(ctxFail), null);
  seedRawKeymaps();
  assert.equal(await KeymapsManager.ensureKeymaps(ctxFail), '/app/files-fail/qemu_data');
});

test('Concurrent Index.openSheet("startMode") and Index.startVM share one in-flight ensureKeymaps without double-writing', async () => {
  reset();
  const { FirmwareManager, KeymapsManager, StoragePaths, createIndexHarness } = await loadModules();
  const ctx = createContext('/app/files');
  state.dirs.add('/app/files');
  seedRawFirmware();
  seedRawKeymaps();

  // Pause keymap copy mid-flight so openSheet and startVM overlap
  const gate = deferred();
  let enUsReadCount = 0;
  state.onOp = async (op, path) => {
    if (op === 'rawfile' && path === 'keymaps/en-us') {
      enUsReadCount++;
      await gate.promise;
    }
  };

  const page = createIndexHarness(ctx, FirmwareManager, KeymapsManager, StoragePaths);
  const vm = { name: 'win11', status: 'stopped', config: { isoPath: '' } };
  page.vms = [vm];

  // User opens startMode sheet (triggers refreshKeymapsAvailability -> ensureKeymaps)
  page.openSheet('startMode');
  // Immediately launches VM while ensureKeymaps is still in-flight
  const startPromise = page.startVM(vm, 'standard');

  await new Promise(r => setTimeout(r, 15));
  assert.equal(enUsReadCount, 1, 'In-flight ensureKeymaps must be deduplicated');
  gate.resolve();
  await startPromise;
  await new Promise(r => setTimeout(r, 10));

  const keymapWrites = state.fsCalls.filter(c => c.op === 'write' && c.path.includes('/keymaps/'));
  assert.equal(keymapWrites.length, 7, `Each of 7 keymaps must be written once, got ${keymapWrites.length}`);
  assert.equal(page.keymapsAvailable, true);
});

test('StoragePaths.ensureDirectories: 2-phase parallel mkdir and 0 fs calls on second call', async () => {
  reset();
  const { StoragePaths } = await loadModules();
  state.defaultDelayMs = 8;

  await StoragePaths.ensureDirectories();
  const mkdirCalls = state.fsCalls.filter(c => c.op === 'mkdir');
  assert.equal(mkdirCalls.length, 7);
  assert.ok(state.maxInflight >= 5, `Expected phase-1 5 dirs in parallel, maxInflight=${state.maxInflight}`);

  const sharedBaseCall = mkdirCalls.find(c => c.path === StoragePaths.SHARED_BASE);
  const vmDisksCall = mkdirCalls.find(c => c.path === StoragePaths.SHARED_VM_DISKS);
  const oneDriveCall = mkdirCalls.find(c => c.path === StoragePaths.SHARED_ONEDRIVE);
  assert.ok(sharedBaseCall && vmDisksCall && oneDriveCall);
  assert.ok(vmDisksCall.startMs >= sharedBaseCall.endMs - 0.5, 'SHARED_VM_DISKS must start after SHARED_BASE');
  assert.ok(oneDriveCall.startMs >= sharedBaseCall.endMs - 0.5, 'SHARED_ONEDRIVE must start after SHARED_BASE');

  // Second call: 0 fs calls
  clearMetrics();
  await StoragePaths.ensureDirectories();
  assert.equal(state.fsCalls.length, 0, 'Warm ensureDirectories must perform 0 fs calls');
});

test('StoragePaths.initPublicDirs & getPublicAppDir: priority-preserving parallel candidate probing', async () => {
  reset();
  const { StoragePaths } = await loadModules();

  // Both higher-priority and lower-priority candidates exist, but lower-priority resolves MUCH faster
  const high = '/storage/Users/currentUser/Download';
  const low1 = '/data/storage/el2/base/files/Download';
  const low2 = '/storage/media/100/local/files/Download';
  state.dirs.add(high);
  state.dirs.add(low1);
  state.dirs.add(low2);

  state.opDelays.set(`access:${high}`, 30);
  state.opDelays.set(`access:${low1}`, 1);
  state.opDelays.set(`access:${low2}`, 1);

  // Test getPublicAppDir
  const appDir = await StoragePaths.getPublicAppDir();
  assert.equal(appDir, `${high}/com.cloudshin.aetherengine`, 'Must pick highest-priority candidate even when slower');
  assert.ok((state.maxInflightByOp.get('access') ?? 0) >= 3, 'Must probe all candidates concurrently');

  // Test initPublicDirs with fresh module instance
  reset();
  const { StoragePaths: StoragePaths2 } = await loadModules();
  state.dirs.add(high);
  state.dirs.add(low1);
  state.dirs.add(low2);
  state.opDelays.set(`access:${high}`, 30);
  state.opDelays.set(`access:${low1}`, 1);
  state.opDelays.set(`access:${low2}`, 1);
  state.opDelays.set('mkdir', 8);

  const ctx = createContext();
  await StoragePaths2.initPublicDirs(ctx);

  const expectedAppDir = `${high}/com.cloudshin.aetherengine`;
  assert.ok(state.dirs.has(expectedAppDir), 'initPublicDirs must select highest-priority Download path');
  assert.ok(state.dirs.has(`${expectedAppDir}/logs`));
  assert.ok(state.dirs.has(`${expectedAppDir}/vm-disks`));
  assert.ok(state.dirs.has(`${expectedAppDir}/onedrive`));
  assert.ok(state.files.has(`${expectedAppDir}/.qemu_hmos_version`));

  // Verify 3 subdirs were created in parallel BEFORE .qemu_hmos_version was written
  assert.ok((state.maxInflightByOp.get('mkdir') ?? 0) >= 3, 'Expected 3 subdirs created concurrently');
  const subdirMkdirs = state.fsCalls.filter(c => c.op === 'mkdir' && c.path.startsWith(`${expectedAppDir}/`));
  const versionOpen = state.fsCalls.find(c => c.op === 'open' && c.path === `${expectedAppDir}/.qemu_hmos_version`);
  assert.equal(subdirMkdirs.length, 3);
  assert.ok(versionOpen);
  for (const mk of subdirMkdirs) {
    assert.ok(versionOpen.startMs >= mk.endMs - 0.5, 'Version file must be written after all subdirs are created');
  }

  // Verify verifyPublicStructure runs version read + 3 subdir stats concurrently
  clearMetrics();
  state.opDelays.clear();
  state.defaultDelayMs = 10;
  await StoragePaths2.initPublicDirs(ctx);
  assert.ok(state.maxInflight >= 4, `Expected version read + 3 stats concurrently, maxInflight=${state.maxInflight}`);
});

test('StoragePaths.exportVmLog: reuses cached public dir and invalidates + re-probes on missing/access error', async () => {
  reset();
  const { StoragePaths } = await loadModules();
  const ctx = createContext();

  const primary = '/storage/Users/currentUser/Download';
  const fallback = '/storage/media/100/local/files/Download';
  state.dirs.add(primary);
  state.dirs.add(fallback);

  const logPath = StoragePaths.getVmLogPath('vm1');
  state.files.set(logPath, new TextEncoder().encode('qemu boot log'));

  // First export resolves primary and caches it
  const res1 = await StoragePaths.exportVmLog(ctx, 'vm1');
  assert.equal(res1.ok, true);
  assert.equal(res1.stage, 'success');
  assert.equal(res1.code, 'VM_LOG_SUCCESS');
  assert.ok(res1.path.startsWith(`${primary}/com.cloudshin.aetherengine/logs/`));

  // Second export reuses cached dir (0 download candidate probes)
  clearMetrics();
  const res2 = await StoragePaths.exportVmLog(ctx, 'vm1');
  assert.equal(res2.ok, true);
  const candidateProbes = state.fsCalls.filter(
    c => c.op === 'access' && (c.path === primary || c.path === fallback)
  );
  assert.equal(candidateProbes.length, 0, 'Cached exportVmLog must not re-probe candidates');

  // Now simulate primary directory being deleted / becoming inaccessible
  state.dirs.delete(primary);
  state.dirs.delete(`${primary}/com.cloudshin.aetherengine`);
  state.dirs.delete(`${primary}/com.cloudshin.aetherengine/logs`);

  clearMetrics();
  const res3 = await StoragePaths.exportVmLog(ctx, 'vm1');
  assert.equal(res3.ok, true, `Expected recovery to fallback, got ${JSON.stringify(res3)}`);
  assert.ok(res3.path.startsWith(`${fallback}/com.cloudshin.aetherengine/logs/`));
  const reprobes = state.fsCalls.filter(c => c.op === 'access' && c.path === fallback);
  assert.ok(reprobes.length >= 1, 'Must re-probe candidates after cached dir disappeared');
});

test('Index.startVM: runs ensureUefi, ensureKeymaps, and ensureDirectories concurrently and preserves error order', async () => {
  reset();
  const { FirmwareManager, KeymapsManager, StoragePaths, createIndexHarness } = await loadModules();
  const ctx = createContext('/app/files');
  state.dirs.add('/app/files');
  seedRawFirmware();
  seedRawKeymaps();
  state.files.set('/external/ubuntu.iso', new Uint8Array(2 * 1024 * 1024));
  state.defaultDelayMs = 10;

  let concurrentPrereqs = 0;
  let maxConcurrentPrereqs = 0;
  const origUefi = FirmwareManager.ensureUefi.bind(FirmwareManager);
  const origKeymaps = KeymapsManager.ensureKeymaps.bind(KeymapsManager);
  const origEnsureDirs = StoragePaths.ensureDirectories.bind(StoragePaths);

  FirmwareManager.ensureUefi = async (c) => {
    concurrentPrereqs++;
    maxConcurrentPrereqs = Math.max(maxConcurrentPrereqs, concurrentPrereqs);
    try { return await origUefi(c); } finally { concurrentPrereqs--; }
  };
  KeymapsManager.ensureKeymaps = async (c) => {
    concurrentPrereqs++;
    maxConcurrentPrereqs = Math.max(maxConcurrentPrereqs, concurrentPrereqs);
    try { return await origKeymaps(c); } finally { concurrentPrereqs--; }
  };
  StoragePaths.ensureDirectories = async () => {
    concurrentPrereqs++;
    maxConcurrentPrereqs = Math.max(maxConcurrentPrereqs, concurrentPrereqs);
    try { return await origEnsureDirs(); } finally { concurrentPrereqs--; }
  };

  const page = createIndexHarness(ctx, FirmwareManager, KeymapsManager, StoragePaths);
  const vm = { name: 'ubuntu', status: 'stopped', config: { isoPath: '/external/ubuntu.iso' } };
  page.vms = [vm];

  await page.startVM(vm, 'standard');
  assert.equal(maxConcurrentPrereqs, 3, `Expected all 3 startVM prerequisites in parallel, got ${maxConcurrentPrereqs}`);

  // Error-handling order: firmware failure sets '缺少UEFI固件' and vm.status = 'failed'
  FirmwareManager.ensureUefi = async () => null;
  const vm2 = { name: 'fail-fw', status: 'stopped', config: { isoPath: '' } };
  page.vms = [vm2];
  await page.startVM(vm2, 'standard');
  assert.equal(page.errorMessage, '缺少UEFI固件');
  assert.equal(vm2.status, 'failed');
});

test('Index.exportLogs: bounded concurrency <= 4, single public dir probe, and failures[0] in this.vms order', async () => {
  reset();
  const { FirmwareManager, KeymapsManager, StoragePaths, createIndexHarness } = await loadModules();
  const ctx = createContext('/app/files');
  const primary = '/storage/Users/currentUser/Download';
  state.dirs.add(primary);

  const vms = [];
  for (let i = 0; i < 10; i++) {
    const name = `vm-${i}`;
    vms.push({ name, status: 'stopped', config: { isoPath: '' } });
    // vm-2 and vm-7 fail; vm-2 fails SLOWLY (35ms), vm-7 fails FAST (1ms)
    if (i !== 2 && i !== 7) {
      state.files.set(StoragePaths.getVmLogPath(name), new TextEncoder().encode(`log-${i}`));
    }
  }
  state.opDelays.set('copyFile', 15);
  state.opDelays.set(`access:${StoragePaths.getVmLogPath('vm-2')}`, 35);
  state.opDelays.set(`access:${StoragePaths.getVmLogPath('vm-7')}`, 1);

  const page = createIndexHarness(ctx, FirmwareManager, KeymapsManager, StoragePaths);
  page.vms = vms;

  await page.exportLogs();

  const maxCopyConcurrency = state.maxInflightByOp.get('copyFile') ?? 0;
  assert.ok(maxCopyConcurrency > 1, `Expected concurrent copies (>1), got ${maxCopyConcurrency}`);
  assert.ok(maxCopyConcurrency <= 4, `Expected bounded concurrency (<=4), got ${maxCopyConcurrency}`);

  const publicProbes = state.fsCalls.filter(c => c.op === 'access' && c.path === primary);
  assert.equal(publicProbes.length, 1, `Expected single public dir probe for batch, got ${publicProbes.length}`);

  assert.equal(state.toasts.length, 1);
  assert.ok(
    state.toasts[0].message.includes('已导出 8 个日志；vm-2: VM_LOG_SOURCE_MISSING'),
    `Expected failures[0] to be vm-2 in this.vms order, got: ${state.toasts[0].message}`
  );
});
