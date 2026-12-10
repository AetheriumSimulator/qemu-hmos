// Platform boundary mocks for filesystem I/O performance & correctness tests.
// Executes unmodified production ArkTS logic from FirmwareManager, KeymapsManager,
// StoragePaths, and Index.ets.

export const state = {
  dirs: new Set(),
  files: new Map(), // path -> Uint8Array
  rawFiles: new Map(), // name -> Uint8Array
  grantedPermissions: true,
  defaultDelayMs: 0,
  opDelays: new Map(), // "op:path" or "op" -> ms
  opErrors: new Map(), // "op:path" -> Error | (() => Error)
  onOp: null, // optional hook(op, path, extra) => Promise<void> | void
  fsCalls: [], // { op, path, extra, startMs, endMs }
  rawFileCalls: [], // { name, startMs, endMs }
  inflight: 0,
  maxInflight: 0,
  inflightByOp: new Map(),
  maxInflightByOp: new Map(),
  nextFd: 1,
  openFds: new Map(), // fd -> { path, chunks: Uint8Array[] }
  toasts: [],
  logs: []
};

export function reset() {
  state.dirs = new Set();
  state.files = new Map();
  state.rawFiles = new Map();
  state.grantedPermissions = true;
  state.defaultDelayMs = 0;
  state.opDelays = new Map();
  state.opErrors = new Map();
  state.onOp = null;
  state.fsCalls = [];
  state.rawFileCalls = [];
  state.inflight = 0;
  state.maxInflight = 0;
  state.inflightByOp = new Map();
  state.maxInflightByOp = new Map();
  state.nextFd = 1;
  state.openFds = new Map();
  state.toasts = [];
  state.logs = [];
}

export function clearMetrics() {
  state.fsCalls = [];
  state.rawFileCalls = [];
  state.inflight = 0;
  state.maxInflight = 0;
  state.inflightByOp = new Map();
  state.maxInflightByOp = new Map();
}

export function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((ok, fail) => {
    resolve = ok;
    reject = fail;
  });
  return { promise, resolve, reject };
}

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

function makeError(code, message) {
  const err = new Error(message);
  err.code = code;
  return err;
}

function parentDir(path) {
  const idx = path.lastIndexOf('/');
  return idx > 0 ? path.slice(0, idx) : '/';
}

async function trackOp(op, path, extra, fn) {
  const startMs = performance.now();
  state.inflight++;
  if (state.inflight > state.maxInflight) state.maxInflight = state.inflight;
  const curOp = (state.inflightByOp.get(op) ?? 0) + 1;
  state.inflightByOp.set(op, curOp);
  if (curOp > (state.maxInflightByOp.get(op) ?? 0)) {
    state.maxInflightByOp.set(op, curOp);
  }

  try {
    if (state.onOp) {
      await state.onOp(op, path, extra);
    }
    const delay = state.opDelays.get(`${op}:${path}`) ?? state.opDelays.get(op) ?? state.defaultDelayMs;
    if (delay > 0) {
      await sleep(delay);
    } else {
      await Promise.resolve();
    }

    const errSpec = state.opErrors.get(`${op}:${path}`) ?? state.opErrors.get(op);
    if (errSpec) {
      throw typeof errSpec === 'function' ? errSpec(op, path, extra) : errSpec;
    }

    return await fn();
  } finally {
    const endMs = performance.now();
    state.fsCalls.push({ op, path, extra, startMs, endMs });
    state.inflight--;
    state.inflightByOp.set(op, (state.inflightByOp.get(op) ?? 1) - 1);
  }
}

export const fs = {
  OpenMode: {
    READ_ONLY: 0x0,
    WRITE_ONLY: 0x1,
    READ_WRITE: 0x2,
    CREATE: 0x40,
    TRUNC: 0x200
  },

  async access(path) {
    return trackOp('access', path, null, () => {
      if (state.dirs.has(path) || state.files.has(path)) {
        return;
      }
      throw makeError('ENOENT', `No such file or directory: ${path}`);
    });
  },

  async stat(path) {
    return trackOp('stat', path, null, () => {
      if (state.dirs.has(path)) {
        return { size: 0, isDirectory: () => true };
      }
      if (state.files.has(path)) {
        const bytes = state.files.get(path);
        return { size: bytes.length, isDirectory: () => false };
      }
      throw makeError('ENOENT', `No such file or directory: ${path}`);
    });
  },

  async mkdir(path) {
    return trackOp('mkdir', path, null, () => {
      if (state.dirs.has(path)) {
        throw makeError('EEXIST', `File exists: ${path}`);
      }
      const parent = parentDir(path);
      if (parent !== '/' && !state.dirs.has(parent) && !path.startsWith('/data/storage/el2/base/')) {
        throw makeError('ENOENT', `Parent directory does not exist: ${parent}`);
      }
      state.dirs.add(path);
    });
  },

  async rmdir(path) {
    return trackOp('rmdir', path, null, () => {
      state.dirs.delete(path);
    });
  },

  async unlink(path) {
    return trackOp('unlink', path, null, () => {
      state.files.delete(path);
    });
  },

  async listFile(path) {
    return trackOp('listFile', path, null, () => {
      const prefix = `${path}/`;
      const entries = new Set();
      for (const p of [...state.dirs, ...state.files.keys()]) {
        if (p.startsWith(prefix)) {
          const rest = p.slice(prefix.length);
          const first = rest.split('/')[0];
          if (first) entries.add(first);
        }
      }
      return [...entries];
    });
  },

  async open(path, mode) {
    return trackOp('open', path, mode, () => {
      const isCreate = (mode & fs.OpenMode.CREATE) !== 0;
      if (!isCreate && !state.files.has(path)) {
        throw makeError('ENOENT', `No such file: ${path}`);
      }
      const fd = state.nextFd++;
      if (isCreate) {
        state.files.set(path, new Uint8Array(0));
      }
      state.openFds.set(fd, { path });
      return { fd };
    });
  },

  async read(fd, buf) {
    const entry = state.openFds.get(fd);
    const path = entry ? entry.path : `fd:${fd}`;
    return trackOp('read', path, null, () => {
      const data = state.files.get(path) ?? new Uint8Array(0);
      const view = new Uint8Array(buf);
      const len = Math.min(data.length, view.length);
      view.set(data.subarray(0, len));
      return len;
    });
  },

  async write(fd, data) {
    const entry = state.openFds.get(fd);
    const path = entry ? entry.path : `fd:${fd}`;
    return trackOp('write', path, null, () => {
      let bytes;
      if (typeof data === 'string') {
        bytes = new TextEncoder().encode(data);
      } else if (data instanceof ArrayBuffer) {
        bytes = new Uint8Array(data.slice(0));
      } else {
        bytes = new Uint8Array(data);
      }
      state.files.set(path, bytes);
      return bytes.length;
    });
  },

  async fsync(fd) {
    const entry = state.openFds.get(fd);
    const path = entry ? entry.path : `fd:${fd}`;
    return trackOp('fsync', path, null, () => {});
  },

  async close(file) {
    const fd = typeof file === 'number' ? file : file.fd;
    const entry = state.openFds.get(fd);
    const path = entry ? entry.path : `fd:${fd}`;
    return trackOp('close', path, null, () => {
      state.openFds.delete(fd);
    });
  },

  async copyFile(src, dst) {
    return trackOp('copyFile', dst, src, () => {
      if (!state.files.has(src)) {
        throw makeError('ENOENT', `Source file not found: ${src}`);
      }
      const dstParent = parentDir(dst);
      if (!state.dirs.has(dstParent)) {
        throw makeError('ENOENT', `Target directory not found: ${dstParent}`);
      }
      state.files.set(dst, new Uint8Array(state.files.get(src)));
    });
  }
};

export const hilog = {
  info(...args) { state.logs.push(['info', ...args]); },
  warn(...args) { state.logs.push(['warn', ...args]); },
  error(...args) { state.logs.push(['error', ...args]); }
};

export const bundleManager = {
  BundleFlag: { GET_BUNDLE_INFO_WITH_APPLICATION: 1 },
  async getBundleInfoForSelf() {
    return { appInfo: { accessTokenId: 1001 } };
  }
};

export const abilityAccessCtrl = {
  GrantStatus: { PERMISSION_GRANTED: 0, PERMISSION_DENIED: -1 },
  createAtManager() {
    return {
      checkAccessTokenSync() {
        return state.grantedPermissions ? 0 : -1;
      },
      async requestPermissionsFromUser(_ctx, perms) {
        return {
          authResults: perms.map(() => (state.grantedPermissions ? 0 : -1))
        };
      }
    };
  }
};

export const promptAction = {
  showToast(opts) {
    state.toasts.push(opts);
  }
};

export function createContext(filesDir = '/data/storage/el2/base/haps/entry/files') {
  return {
    filesDir,
    getApplicationContext() {
      return { filesDir };
    },
    resourceManager: {
      async getRawFileContent(name) {
        const startMs = performance.now();
        const delay = state.opDelays.get(`rawfile:${name}`) ?? state.opDelays.get('rawfile') ?? state.defaultDelayMs;
        if (state.onOp) {
          await state.onOp('rawfile', name, null);
        }
        if (delay > 0) {
          await sleep(delay);
        } else {
          await Promise.resolve();
        }
        const endMs = performance.now();
        state.rawFileCalls.push({ name, startMs, endMs });
        const errSpec = state.opErrors.get(`rawfile:${name}`) ?? state.opErrors.get('rawfile');
        if (errSpec) {
          throw typeof errSpec === 'function' ? errSpec('rawfile', name) : errSpec;
        }
        if (!state.rawFiles.has(name)) {
          throw makeError('ENOENT', `Rawfile not found: ${name}`);
        }
        return state.rawFiles.get(name);
      }
    }
  };
}
