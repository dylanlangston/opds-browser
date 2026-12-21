import { lua, lauxlib, lualib } from 'fengari';
import hostStubs from './host-stubs.lua?raw';
import { VirtualFs } from './fs';
import { ImageStore, makeImageReference, probeExternalImage } from './images';
import { BrowserNetwork } from './network';
import { EinkRenderer } from './renderer';
import {
  argBool,
  argBytes,
  argNum,
  argText,
  callRef,
  encode,
  makeRef,
  optNum,
  popError,
  pushBytes,
  pushString,
  pushStringArray,
  registerFunction,
  runChunk,
  setNilGlobal,
  setTableField,
  unref,
} from './lua-api';

export interface EmulatorCallbacks {
  onPrompt(title: string, initial: string): Promise<string | null>;
  onConfirm(title: string, message: string): Promise<boolean>;
  onRuntimeError(message: string): void;
  onDownload?(name: string, bytes: Uint8Array): void;
  onDirectDownload?(url: string): void;
}

interface InputEvent {
  type: 'pointer' | 'key';
  phase: 'down' | 'up';
  x?: number;
  y?: number;
  gesture?: string;
  key?: string;
}

const WIDTH = 480;
const HEIGHT = 800;
const MAX_BODY = 131072;
const textDecoder = new TextDecoder('utf-8');
const textEncoder = new TextEncoder();

function parseHeaderBlob(blob: Uint8Array | null): Record<string, string> {
  const out: Record<string, string> = {};
  if (!blob || blob.length === 0) {
    return out;
  }
  let at = 0;
  while (at < blob.length) {
    const keyEnd = blob.indexOf(0, at);
    if (keyEnd < 0) {
      break;
    }
    const key = textDecoder.decode(blob.subarray(at, keyEnd));
    at = keyEnd + 1;
    const valueEnd = blob.indexOf(0, at);
    if (valueEnd < 0) {
      break;
    }
    const value = textDecoder.decode(blob.subarray(at, valueEnd));
    at = valueEnd + 1;
    out[key] = value;
  }
  return out;
}

function buildHeaderBlob(headers: Record<string, string>): Uint8Array {
  const parts: Uint8Array[] = [];
  let total = 0;
  for (const [key, value] of Object.entries(headers)) {
    const k = textEncoder.encode(key);
    const v = textEncoder.encode(value);
    parts.push(k, Uint8Array.of(0), v, Uint8Array.of(0));
    total += k.length + v.length + 2;
  }
  const out = new Uint8Array(total);
  let at = 0;
  for (const part of parts) {
    out.set(part, at);
    at += part.length;
  }
  return out;
}

function headerValue(headers: Record<string, string>, name: string): string | undefined {
  const wanted = name.toLowerCase();
  for (const [key, value] of Object.entries(headers)) {
    if (key.toLowerCase() === wanted) {
      return value;
    }
  }
  return undefined;
}

export class OpdsLuaEmulator {
  private L: any = null;
  private readonly renderer: EinkRenderer;
  private readonly fs = new VirtualFs('opds-browser-storage-v1');
  private readonly images: ImageStore;
  private readonly network = new BrowserNetwork();
  private readonly timers = new Set<number>();
  private appSource = '';
  private generation = 0;
  private disposed = false;
  private drawScheduled = false;
  private errorReported = false;
  private activeRequests = 0;
  private downloadTimer: number | null = null;
  private systemDark = false;
  private skipNextFileOffer = false;
  private readonly pendingDownloads = new Map<string, { prefix: string; name: string; generation: number }>();

  constructor(
    canvas: HTMLCanvasElement,
    private readonly callbacks: EmulatorCallbacks,
    initialSystemDark = false
  ) {
    this.images = new ImageStore(() => this.invalidate());
    this.renderer = new EinkRenderer(canvas, this.images);
    this.systemDark = initialSystemDark;
    this.renderer.setSystemDark(this.systemDark);
  }

  setSystemDark(dark: boolean): void {
    if (this.systemDark === dark) {
      return;
    }
    this.systemDark = dark;
    this.renderer.setSystemDark(dark);
    this.invalidate();
  }

  async start(): Promise<void> {
    this.disposed = false;
    const generation = ++this.generation;
    if (!this.appSource) {
      const response = await fetch(new URL('opdsbrowser.lua', document.baseURI));
      if (!response.ok) {
        throw new Error(`Could not load the app bundle (${response.status})`);
      }
      this.appSource = await response.text();
    }
    if (this.disposed || generation !== this.generation) {
      return;
    }
    this.createState();
    this.draw();
  }

  async reset(): Promise<void> {
    this.generation += 1;
    this.clearTimers();
    this.images.clear();
    this.fs.clearFiles();
    this.L = null;
    this.errorReported = false;
    this.drawScheduled = false;
    await this.start();
  }

  async clearData(): Promise<void> {
    this.fs.clearStorage();
    await this.reset();
  }

  dispose(): void {
    this.disposed = true;
    this.generation += 1;
    this.clearTimers();
    this.images.clear();
    this.L = null;
  }

  private clearTimers(): void {
    for (const id of this.timers) {
      window.clearTimeout(id);
    }
    this.timers.clear();
    if (this.downloadTimer !== null) {
      window.clearTimeout(this.downloadTimer);
      this.downloadTimer = null;
    }
    this.skipNextFileOffer = false;
    this.pendingDownloads.clear();
  }

  private createState(): void {
    this.fs.seedSettings();
    const L = lauxlib.luaL_newstate();
    lualib.luaL_openlibs(L);
    this.L = L;
    this.registerBindings(L);
    runChunk(L, hostStubs, 'host-stubs.lua');
    runChunk(L, this.appSource, 'opdsbrowser.lua');
    for (const name of [
      'load',
      'loadstring',
      'dofile',
      'require',
      'package',
      'io',
      'os',
      'debug',
      'collectgarbage',
    ]) {
      setNilGlobal(L, name);
    }
    this.callWithGlobals(L, 'on_load', ['ctx']);
  }

  private callWithGlobals(L: any, name: string, globals: string[], extra?: (state: any) => void): void {
    const top = lua.lua_gettop(L);
    lua.lua_getglobal(L, encode(name));
    for (const global of globals) {
      lua.lua_getglobal(L, encode(global));
    }
    if (extra) {
      extra(L);
    }
    const argc = globals.length + (extra ? 1 : 0);
    const status = lua.lua_pcall(L, argc, 0, 0);
    if (status !== 0) {
      const error = popError(L);
      lua.lua_settop(L, top);
      throw new Error(error);
    }
    lua.lua_settop(L, top);
  }

  private callInput(L: any, event: InputEvent): void {
    const top = lua.lua_gettop(L);
    lua.lua_getglobal(L, encode('on_input'));
    lua.lua_getglobal(L, encode('ctx'));
    lua.lua_createtable(L, 0, 6);
    const table = lua.lua_gettop(L);
    setTableField(L, table, 'type', event.type);
    setTableField(L, table, 'phase', event.phase);
    if (event.x !== undefined) {
      setTableField(L, table, 'x', event.x);
    }
    if (event.y !== undefined) {
      setTableField(L, table, 'y', event.y);
    }
    if (event.gesture !== undefined) {
      setTableField(L, table, 'gesture', event.gesture);
    }
    if (event.key !== undefined) {
      setTableField(L, table, 'key', event.key);
    }
    const status = lua.lua_pcall(L, 2, 0, 0);
    if (status !== 0) {
      const error = popError(L);
      lua.lua_settop(L, top);
      this.reportRuntimeError(error);
      return;
    }
    lua.lua_settop(L, top);
  }

  private draw(): void {
    const L = this.L;
    if (!L || this.disposed) {
      return;
    }
    this.renderer.begin();
    try {
      this.callWithGlobals(L, 'on_draw', ['ctx', 'g']);
    } catch (error) {
      this.reportRuntimeError(error instanceof Error ? error.message : String(error));
    } finally {
      this.renderer.end();
    }
  }

  private invalidate(): void {
    if (!this.L || this.disposed || this.drawScheduled) {
      return;
    }
    this.drawScheduled = true;
    window.requestAnimationFrame(() => {
      this.drawScheduled = false;
      if (!this.L || this.disposed) {
        return;
      }
      this.draw();
    });
  }

  private reportRuntimeError(message: string): void {
    console.error('[opds emulator]', message);
    if (this.errorReported) {
      return;
    }
    this.errorReported = true;
    this.callbacks.onRuntimeError(message);
  }

  sendPointer(phase: 'down' | 'up', x: number, y: number, gesture?: string): void {
    const L = this.L;
    if (!L || this.disposed) {
      return;
    }
    this.callInput(L, { type: 'pointer', phase, x, y, gesture });
    this.invalidate();
  }

  sendKey(phase: 'down' | 'up', key: string): void {
    const L = this.L;
    if (!L || this.disposed) {
      return;
    }
    this.callInput(L, { type: 'key', phase, key });
    this.invalidate();
  }

  back(): void {
    this.sendKey('down', 'back');
    this.sendKey('up', 'back');
  }

  private stale(_state: any, generation: number): boolean {
    return this.disposed || this.generation !== generation;
  }

  private noteFolderWrite(space: string, prefix: string, name: string): void {
    if (space !== 'files' || !prefix || !name || name.endsWith('.tmp')) {
      return;
    }
    if (this.skipNextFileOffer) {
      this.skipNextFileOffer = false;
      return;
    }
    this.pendingDownloads.set(`${prefix}/${name}`, {
      prefix,
      name,
      generation: this.generation,
    });
    this.scheduleDownloadOffer();
  }

  private scheduleDownloadOffer(): void {
    if (this.downloadTimer !== null) {
      window.clearTimeout(this.downloadTimer);
    }
    this.downloadTimer = window.setTimeout(() => {
      this.downloadTimer = null;
      this.flushDownloads();
    }, 250);
  }

  private flushDownloads(): void {
    if (this.disposed) {
      this.pendingDownloads.clear();
      return;
    }
    if (this.activeRequests > 0) {
      this.scheduleDownloadOffer();
      return;
    }
    const pending = [...this.pendingDownloads.values()];
    this.pendingDownloads.clear();
    for (const item of pending) {
      if (item.generation !== this.generation) {
        continue;
      }
      const bytes = this.fs.snapshot('files', item.prefix, item.name);
      if (bytes && bytes.length > 0) {
        this.callbacks.onDownload?.(item.name, bytes);
      }
    }
  }

  private async canReachWithoutCors(url: string): Promise<boolean> {
    try {
      await fetch(url, { method: 'HEAD', mode: 'no-cors', redirect: 'follow' });
      return true;
    } catch {
      return false;
    }
  }

  private registerBindings(L: any): void {
    const bind = (name: string, fn: (state: any) => number): void => {
      registerFunction(L, name, fn);
    };

    bind('py_locale', (state) => {
      pushString(state, 'en');
      return 1;
    });
    bind('py_width', (state) => {
      lua.lua_pushnumber(state, WIDTH);
      return 1;
    });
    bind('py_height', (state) => {
      lua.lua_pushnumber(state, HEIGHT);
      return 1;
    });
    bind('py_measure', (state) => {
      const px = argNum(state, 1, 20);
      const text = argText(state, 2);
      lua.lua_pushnumber(state, this.renderer.measure(px, text));
      return 1;
    });
    bind('py_millis', (state) => {
      lua.lua_pushnumber(state, Math.floor(performance.now()));
      return 1;
    });
    bind('py_system_dark', (state) => {
      lua.lua_pushboolean(state, this.systemDark);
      return 1;
    });
    bind('py_invalidate', () => {
      this.invalidate();
      return 0;
    });
    bind('py_b64_encode', (state) => {
      const bytes = argBytes(state, 1) ?? new Uint8Array(0);
      let binary = '';
      for (let i = 0; i < bytes.length; i += 1) {
        binary += String.fromCharCode(bytes[i]);
      }
      pushString(state, btoa(binary));
      return 1;
    });

    const pushJson = (state: any, value: unknown, depth = 0): void => {
      if (depth > 64) {
        throw new Error('too deep');
      }
      if (value === null) {
        lua.lua_pushvalue(state, 2);
      } else if (typeof value === 'string') {
        pushString(state, value);
      } else if (typeof value === 'number') {
        lua.lua_pushnumber(state, value);
      } else if (typeof value === 'boolean') {
        lua.lua_pushboolean(state, value);
      } else if (Array.isArray(value)) {
        lua.lua_createtable(state, value.length, 0);
        for (let i = 0; i < value.length; i += 1) {
          pushJson(state, value[i], depth + 1);
          lua.lua_rawseti(state, -2, i + 1);
        }
      } else if (value && typeof value === 'object') {
        const record = value as Record<string, unknown>;
        const keys = Object.keys(record);
        lua.lua_createtable(state, 0, keys.length);
        for (const key of keys) {
          pushString(state, key);
          pushJson(state, record[key], depth + 1);
          lua.lua_rawset(state, -3);
        }
      } else {
        lua.lua_pushnil(state);
      }
    };

    bind('py_json_decode', (state) => {
      try {
        const value: unknown = JSON.parse(argText(state, 1));
        pushJson(state, value);
        return 1;
      } catch {
        lua.lua_pushnil(state);
        pushString(state, 'invalid_argument');
        return 2;
      }
    });

    bind('py_after', (state) => {
      const ms = Math.max(0, argNum(state, 1, 0));
      const callback = makeRef(state, 2);
      const generation = this.generation;
      const id = window.setTimeout(() => {
        this.timers.delete(id);
        if (this.stale(state, generation)) {
          return;
        }
        const result = callRef(state, callback, []);
        unref(state, callback);
        if (!result.ok) {
          this.reportRuntimeError(result.error ?? 'timer callback failed');
        }
      }, ms);
      this.timers.add(id);
      return 0;
    });

    bind('py_input_text', (state) => {
      const title = argText(state, 1);
      const initial = argText(state, 2);
      const callback = makeRef(state, 3);
      const generation = this.generation;
      void this.callbacks.onPrompt(title, initial).then((value) => {
        if (this.stale(state, generation)) {
          return;
        }
        const result = callRef(state, callback, [value]);
        unref(state, callback);
        if (!result.ok) {
          this.reportRuntimeError(result.error ?? 'input callback failed');
        }
        this.invalidate();
      });
      return 0;
    });

    bind('py_confirm', (state) => {
      const title = argText(state, 1);
      const message = argText(state, 2);
      const callback = makeRef(state, 3);
      const generation = this.generation;
      void this.callbacks.onConfirm(title, message).then((ok) => {
        if (this.stale(state, generation)) {
          return;
        }
        const result = callRef(state, callback, [ok]);
        unref(state, callback);
        if (!result.ok) {
          this.reportRuntimeError(result.error ?? 'confirm callback failed');
        }
        this.invalidate();
      });
      return 0;
    });

    bind('py_toast', (state) => {
      const message = argText(state, 1);
      if (message) {
        console.info('[opds toast]', message);
      }
      return 0;
    });

    bind('py_fs_read', (state) => {
      const space = argText(state, 1);
      const prefix = argText(state, 2);
      const name = argText(state, 3);
      const offset = argNum(state, 4, 0);
      const length = argNum(state, 5, 65536);
      const data = this.fs.read(space, prefix, name, offset, length);
      if (data === null) {
        lua.lua_pushnil(state);
        return 1;
      }
      pushBytes(state, data);
      return 1;
    });
    bind('py_fs_write', (state) => {
      const space = argText(state, 1);
      const prefix = argText(state, 2);
      const name = argText(state, 3);
      const ok = this.fs.write(space, prefix, name, argBytes(state, 4) ?? new Uint8Array(0));
      if (ok) {
        this.noteFolderWrite(space, prefix, name);
      }
      lua.lua_pushboolean(state, ok);
      return 1;
    });
    bind('py_fs_append', (state) => {
      const space = argText(state, 1);
      const prefix = argText(state, 2);
      const name = argText(state, 3);
      const ok = this.fs.append(space, prefix, name, argBytes(state, 4) ?? new Uint8Array(0));
      if (ok) {
        this.noteFolderWrite(space, prefix, name);
      }
      lua.lua_pushboolean(state, ok);
      return 1;
    });
    bind('py_fs_exists', (state) => {
      lua.lua_pushboolean(state, this.fs.exists(argText(state, 1), argText(state, 2), argText(state, 3)));
      return 1;
    });
    bind('py_fs_remove', (state) => {
      lua.lua_pushboolean(state, this.fs.remove(argText(state, 1), argText(state, 2), argText(state, 3)));
      return 1;
    });
    bind('py_fs_size', (state) => {
      lua.lua_pushnumber(state, this.fs.size(argText(state, 1), argText(state, 2), argText(state, 3)));
      return 1;
    });
    bind('py_fs_list', (state) => {
      pushStringArray(state, this.fs.list(argText(state, 1), argText(state, 2)));
      return 1;
    });

    bind('py_image_decode', (state) => {
      const data = argBytes(state, 1);
      if (!data) {
        lua.lua_pushnil(state);
        pushString(state, 'no_data');
        return 2;
      }
      const decoded = this.images.decode(data);
      if (!decoded) {
        lua.lua_pushnil(state);
        pushString(state, 'unsupported');
        return 2;
      }
      pushString(state, decoded.key);
      lua.lua_pushnumber(state, decoded.width);
      lua.lua_pushnumber(state, decoded.height);
      return 3;
    });
    bind('py_image_release', (state) => {
      this.images.release(argText(state, 1));
      return 0;
    });

    bind('py_net_request', (state) => {
      const url = argText(state, 1);
      const method = argText(state, 2, 'GET') || 'GET';
      const body = argBytes(state, 3);
      const headers = parseHeaderBlob(argBytes(state, 4));
      const hasSave = argBool(state, 5);
      const saveTo = argText(state, 6, 'files');
      const saveName = argText(state, 7);
      const callback = makeRef(state, 10);
      const generation = this.generation;
      this.activeRequests += 1;
      const finishRequest = (): void => {
        this.activeRequests = Math.max(0, this.activeRequests - 1);
        if (this.activeRequests === 0 && this.downloadTimer === null && this.pendingDownloads.size > 0) {
          this.scheduleDownloadOffer();
        }
      };
      void (async () => {
        const accept = (headerValue(headers, 'accept') ?? '').toLowerCase();
        const hasAuth = Boolean(headerValue(headers, 'authorization') ?? headerValue(headers, 'cookie'));
        try {
          if (hasSave && accept.startsWith('image/') && !accept.includes('*/*') && !hasAuth) {
            try {
              const size = await probeExternalImage(url);
              if (this.stale(state, generation)) {
                finishRequest();
                return;
              }
              const ref = makeImageReference(url, size.width, size.height);
              this.fs.write(saveTo === 'storage' ? 'storage' : 'files', '', saveName, ref);
              const result = callRef(state, callback, [
                null,
                200,
                new Uint8Array(0),
                buildHeaderBlob({ 'content-type': 'image/png' }),
                ref.length,
                true,
                null,
              ]);
              unref(state, callback);
              if (!result.ok) {
                this.reportRuntimeError(result.error ?? 'network callback failed');
              }
              finishRequest();
              this.invalidate();
              return;
            } catch {
              // Fall back to fetch() for CORS-enabled image hosts.
            }
          }
          const response = await this.network.respond(url, method, headers, body);
          if (this.stale(state, generation)) {
            finishRequest();
            return;
          }
          let responseBody = response.body;
          const nbytes = response.body.length;
          let saved: boolean | null = null;
          let fieldErr: string | null = null;
          if (hasSave) {
            if (response.status >= 200 && response.status < 300) {
              this.fs.write(saveTo === 'storage' ? 'storage' : 'files', '', saveName, response.body);
              responseBody = new Uint8Array(0);
              saved = true;
            } else {
              saved = false;
              if (responseBody.length > MAX_BODY) {
                responseBody = responseBody.slice(0, MAX_BODY);
                fieldErr = 'limit_exceeded';
              }
            }
          } else if (responseBody.length > MAX_BODY) {
            responseBody = responseBody.slice(0, MAX_BODY);
            fieldErr = 'limit_exceeded';
          }
          const result = callRef(state, callback, [
            null,
            response.status,
            responseBody,
            buildHeaderBlob(response.headers),
            nbytes,
            saved,
            fieldErr,
          ]);
          unref(state, callback);
          if (!result.ok) {
            this.reportRuntimeError(result.error ?? 'network callback failed');
          }
          finishRequest();
        } catch (error) {
          if (this.stale(state, generation)) {
            finishRequest();
            return;
          }
          const range = headerValue(headers, 'range');
          if (
            method === 'GET' &&
            !hasSave &&
            !hasAuth &&
            range &&
            this.callbacks.onDirectDownload &&
            (await this.canReachWithoutCors(url))
          ) {
            this.callbacks.onDirectDownload(url);
            this.skipNextFileOffer = true;
            const placeholder = Uint8Array.of(0x50, 0x4b, 0x03, 0x04);
            const headersBlob = buildHeaderBlob({
              'content-type': 'application/octet-stream',
              'content-range': 'bytes 0-3/4',
            });
            const result = callRef(state, callback, [
              null,
              206,
              placeholder,
              headersBlob,
              placeholder.length,
              null,
              null,
            ]);
            this.skipNextFileOffer = false;
            unref(state, callback);
            if (!result.ok) {
              this.reportRuntimeError(result.error ?? 'direct download callback failed');
            }
            finishRequest();
            this.invalidate();
            return;
          }
          const message = error instanceof Error ? error.message : 'network error';
          const result = callRef(state, callback, [message, 0, new Uint8Array(0), '', 0, false, 'io_error']);
          unref(state, callback);
          if (!result.ok) {
            this.reportRuntimeError(result.error ?? 'network error callback failed');
          }
          finishRequest();
        }
        this.invalidate();
      })();
      return 0;
    });

    bind('py_g_clear', (state) => {
      this.renderer.clear(argNum(state, 1, 0));
      return 0;
    });
    bind('py_g_text', (state) => {
      this.renderer.text(
        argNum(state, 1),
        argNum(state, 2),
        argText(state, 3),
        argNum(state, 4, 20),
        optNum(state, 5)
      );
      return 0;
    });
    bind('py_g_text_box', (state) => {
      this.renderer.textBox(
        argNum(state, 1),
        argNum(state, 2),
        argNum(state, 3),
        argNum(state, 4),
        argText(state, 5),
        argNum(state, 6, 20),
        optNum(state, 7)
      );
      return 0;
    });
    bind('py_g_rect', (state) => {
      this.renderer.rect(
        argNum(state, 1),
        argNum(state, 2),
        argNum(state, 3),
        argNum(state, 4),
        argNum(state, 5),
        argBool(state, 6),
        argNum(state, 7, 1),
        optNum(state, 8)
      );
      return 0;
    });
    bind('py_g_line', (state) => {
      this.renderer.line(
        argNum(state, 1),
        argNum(state, 2),
        argNum(state, 3),
        argNum(state, 4),
        argNum(state, 5, 1),
        optNum(state, 6)
      );
      return 0;
    });
    bind('py_g_circle', (state) => {
      this.renderer.circle(
        argNum(state, 1),
        argNum(state, 2),
        argNum(state, 3),
        argBool(state, 4),
        argNum(state, 5, 1),
        optNum(state, 6)
      );
      return 0;
    });
    bind('py_g_pattern', (state) => {
      this.renderer.pattern(
        argNum(state, 1),
        argNum(state, 2),
        argNum(state, 3),
        argNum(state, 4),
        argNum(state, 5, 50),
        optNum(state, 6)
      );
      return 0;
    });
    bind('py_g_image', (state) => {
      this.renderer.image(
        argText(state, 1),
        argNum(state, 2),
        argNum(state, 3),
        argNum(state, 4),
        argNum(state, 5),
        argBool(state, 6)
      );
      return 0;
    });
  }
}
