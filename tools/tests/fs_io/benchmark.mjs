// Before-and-after benchmark comparing sequential baseline vs optimized parallel+memoized paths
// using simulated uniform 5ms per filesystem/rawfile operation latency.
import { state, reset, clearMetrics, createContext } from './platform.mjs';

const IO_LATENCY_MS = 5;

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

async function loadModules(tag) {
  const q = `?bench=${tag}`;
  const [{ FirmwareManager }, { KeymapsManager }, { StoragePaths }, { createIndexHarness }] = await Promise.all([
    import(`./FirmwareManager.ts${q}`),
    import(`./KeymapsManager.ts${q}`),
    import(`./StoragePaths.ts${q}`),
    import(`./IndexHarness.ts${q}`)
  ]);
  return { FirmwareManager, KeymapsManager, StoragePaths, createIndexHarness };
}

function seedRawAssets() {
  state.rawFiles.set('edk2-aarch64-code.fd', new Uint8Array(4096));
  state.rawFiles.set('edk2-arm-vars.fd', new Uint8Array(2048));
  for (const name of ['en-us', 'en-gb', 'de', 'fr', 'es', 'ja', 'ru']) {
    state.rawFiles.set(`keymaps/${name}`, new Uint8Array(16384));
  }
}

async function runSequentialBaseline(awaitCount) {
  const start = performance.now();
  for (let i = 0; i < awaitCount; i++) {
    await sleep(IO_LATENCY_MS);
  }
  return {
    awaits: awaitCount,
    elapsedMs: Math.round(performance.now() - start)
  };
}

async function main() {
  const rows = [];

  // 1. Cold start: StoragePaths.initPublicDirs (existing valid structure)
  reset();
  const m1 = await loadModules('cold-start');
  const primary = '/storage/Users/currentUser/Download';
  const appDir = `${primary}/com.cloudshin.aetherengine`;
  state.dirs.add(primary);
  state.dirs.add(appDir);
  state.dirs.add(`${appDir}/logs`);
  state.dirs.add(`${appDir}/vm-disks`);
  state.dirs.add(`${appDir}/onedrive`);
  state.files.set(`${appDir}/.qemu_hmos_version`, new TextEncoder().encode('1.0'));
  state.defaultDelayMs = IO_LATENCY_MS;
  clearMetrics();
  const t1 = performance.now();
  await m1.StoragePaths.initPublicDirs(createContext());
  const coldStartOpt = {
    fsCalls: state.fsCalls.length,
    maxInflight: state.maxInflight,
    elapsedMs: Math.round(performance.now() - t1)
  };
  // Original cold start: 1-3 candidate accesses + 1 appDir access + open+read+close version + 3 subdir stats = 8..10 awaits
  const coldStartBase = await runSequentialBaseline(8);
  rows.push({ workflow: 'Cold start (initPublicDirs)', baseline: coldStartBase, optimized: coldStartOpt });

  // 2. First VM launch (cold): startVM with ISO
  reset();
  const m2 = await loadModules('vm-cold');
  const ctx2 = createContext('/app/files');
  state.dirs.add('/app/files');
  seedRawAssets();
  state.files.set('/external/os.iso', new Uint8Array(2 * 1024 * 1024));
  state.defaultDelayMs = IO_LATENCY_MS;
  const page2 = m2.createIndexHarness(ctx2, m2.FirmwareManager, m2.KeymapsManager, m2.StoragePaths);
  const vm2 = { name: 'vm-bench', status: 'stopped', config: { isoPath: '/external/os.iso' } };
  page2.vms = [vm2];
  clearMetrics();
  const t2 = performance.now();
  await page2.startVM(vm2, 'standard');
  const firstLaunchOpt = {
    fsCalls: state.fsCalls.length + state.rawFileCalls.length,
    maxInflight: state.maxInflight,
    elapsedMs: Math.round(performance.now() - t2)
  };
  // Original first VM launch: 52 sequential awaits across ensureUefi + ensureKeymaps + ensureDirectories
  const firstLaunchBase = await runSequentialBaseline(52);
  rows.push({ workflow: 'First VM launch (cold)', baseline: firstLaunchBase, optimized: firstLaunchOpt });

  // 3. Warm VM launch: second startVM on same context (cached firmware, keymaps, directories)
  clearMetrics();
  const vm2Warm = { name: 'vm-bench', status: 'stopped', config: { isoPath: `${m2.StoragePaths.ISOS_DIR}/vm-bench.iso` } };
  page2.vms = [vm2Warm];
  const t3 = performance.now();
  await page2.startVM(vm2Warm, 'standard');
  const warmLaunchOpt = {
    fsCalls: state.fsCalls.length + state.rawFileCalls.length,
    maxInflight: state.maxInflight,
    elapsedMs: Math.round(performance.now() - t3)
  };
  // Original warm VM launch: 14 sequential awaits (ensureUefi 4 + ensureKeymaps 3 + ensureDirectories 7)
  const warmLaunchBase = await runSequentialBaseline(14);
  rows.push({ workflow: 'Warm VM launch (cached)', baseline: warmLaunchBase, optimized: warmLaunchOpt });

  // 4. 10-VM bulk log export
  reset();
  const m4 = await loadModules('export-10');
  const ctx4 = createContext('/app/files');
  state.dirs.add(primary);
  state.defaultDelayMs = IO_LATENCY_MS;
  const vms10 = [];
  for (let i = 0; i < 10; i++) {
    const name = `vm-${i}`;
    vms10.push({ name, status: 'stopped', config: { isoPath: '' } });
    state.files.set(m4.StoragePaths.getVmLogPath(name), new TextEncoder().encode(`log-${i}`));
  }
  const page4 = m4.createIndexHarness(ctx4, m4.FirmwareManager, m4.KeymapsManager, m4.StoragePaths);
  page4.vms = vms10;
  clearMetrics();
  const t4 = performance.now();
  await page4.exportLogs();
  const exportOpt = {
    fsCalls: state.fsCalls.length,
    maxInflight: state.maxInflight,
    elapsedMs: Math.round(performance.now() - t4)
  };
  // Original 10-VM export: 10 * 5 sequential awaits = 50 awaits
  const exportBase = await runSequentialBaseline(50);
  rows.push({ workflow: '10-VM bulk log export', baseline: exportBase, optimized: exportOpt });

  console.log('\n=== Filesystem I/O Benchmark (simulated 5ms/op) ===');
  for (const r of rows) {
    const speedup = r.optimized.elapsedMs > 0
      ? (r.baseline.elapsedMs / r.optimized.elapsedMs).toFixed(1) + 'x'
      : 'inf';
    console.log(
      `${r.workflow.padEnd(30)} | baseline: ${String(r.baseline.awaits).padStart(2)} awaits, ${String(r.baseline.elapsedMs).padStart(4)}ms` +
      ` | optimized: ${String(r.optimized.fsCalls).padStart(2)} ops (maxConc=${r.optimized.maxInflight}), ${String(r.optimized.elapsedMs).padStart(4)}ms (${speedup})`
    );
  }
}

await main();
