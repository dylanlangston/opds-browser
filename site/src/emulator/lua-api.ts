import { lauxlib, lua } from 'fengari';

const encoder = new TextEncoder();
const decoder = new TextDecoder('utf-8');

export type LuaArg = string | number | boolean | null | undefined | Uint8Array;

export function encode(text: string): Uint8Array {
  return encoder.encode(text);
}

export function decode(bytes: Uint8Array): string {
  return decoder.decode(bytes);
}

export function pushString(L: unknown, text: string): void {
  const bytes = encoder.encode(text);
  lua.lua_pushlstring(L, bytes, bytes.length);
}

export function pushBytes(L: unknown, bytes: Uint8Array): void {
  lua.lua_pushlstring(L, bytes, bytes.length);
}

export function argBytes(L: unknown, index: number): Uint8Array | null {
  if (lua.lua_isnoneornil(L, index)) {
    return null;
  }
  const value = lua.lua_tolstring(L, index);
  return value instanceof Uint8Array ? value : null;
}

export function argText(L: unknown, index: number, fallback = ''): string {
  const bytes = argBytes(L, index);
  return bytes ? decode(bytes) : fallback;
}

export function argNum(L: unknown, index: number, fallback = 0): number {
  if (lua.lua_isnoneornil(L, index)) {
    return fallback;
  }
  const value = lua.lua_tonumber(L, index);
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}

export function argBool(L: unknown, index: number, fallback = false): boolean {
  if (lua.lua_isnoneornil(L, index)) {
    return fallback;
  }
  return Boolean(lua.lua_toboolean(L, index));
}

export function optNum(L: unknown, index: number): number | null {
  if (lua.lua_isnoneornil(L, index)) {
    return null;
  }
  const value = lua.lua_tonumber(L, index);
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

export function pushValue(L: unknown, value: LuaArg): void {
  if (value === null || value === undefined) {
    lua.lua_pushnil(L);
  } else if (value instanceof Uint8Array) {
    pushBytes(L, value);
  } else if (typeof value === 'string') {
    pushString(L, value);
  } else if (typeof value === 'number') {
    lua.lua_pushnumber(L, value);
  } else {
    lua.lua_pushboolean(L, value);
  }
}

export function makeRef(L: unknown, index = -1): number {
  lua.lua_pushvalue(L, index);
  return lauxlib.luaL_ref(L, lua.LUA_REGISTRYINDEX);
}

export function unref(L: unknown, ref: number): void {
  if (ref > 0) {
    lauxlib.luaL_unref(L, lua.LUA_REGISTRYINDEX, ref);
  }
}

export function popError(L: unknown): string {
  const bytes = argBytes(L, -1);
  return bytes ? decode(bytes) : 'Lua error';
}

export function pushStringArray(L: unknown, values: string[]): void {
  lua.lua_createtable(L, values.length, 0);
  values.forEach((value, index) => {
    pushString(L, value);
    lua.lua_rawseti(L, -2, index + 1);
  });
}

export function callRef(L: unknown, ref: number, args: LuaArg[] = []): { ok: boolean; error?: string } {
  const top = lua.lua_gettop(L);
  lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, ref);
  for (const arg of args) {
    pushValue(L, arg);
  }
  const status = lua.lua_pcall(L, args.length, 0, 0);
  const error = status === 0 ? undefined : popError(L);
  lua.lua_settop(L, top);
  return status === 0 ? { ok: true } : { ok: false, error };
}

export function runChunk(L: unknown, source: string, name: string): void {
  const bytes = encoder.encode(source);
  const status = lauxlib.luaL_loadbuffer(L, bytes, bytes.length, encoder.encode(`@${name}`));
  if (status !== 0) {
    const error = popError(L);
    lua.lua_pop(L, 1);
    throw new Error(error);
  }
  const result = lua.lua_pcall(L, 0, 0, 0);
  if (result !== 0) {
    const error = popError(L);
    lua.lua_pop(L, 1);
    throw new Error(error);
  }
}

export function setGlobal(L: unknown, name: string, value: LuaArg): void {
  pushValue(L, value);
  lua.lua_setglobal(L, encoder.encode(name));
}

export function setNilGlobal(L: unknown, name: string): void {
  lua.lua_pushnil(L);
  lua.lua_setglobal(L, encoder.encode(name));
}

export function registerFunction(L: unknown, name: string, fn: (L: unknown) => number): void {
  lua.lua_pushjsfunction(L, fn);
  lua.lua_setglobal(L, encoder.encode(name));
}

export function callGlobal(L: unknown, name: string, args: LuaArg[] = []): void {
  const top = lua.lua_gettop(L);
  lua.lua_getglobal(L, encoder.encode(name));
  for (const arg of args) {
    pushValue(L, arg);
  }
  const status = lua.lua_pcall(L, args.length, 0, 0);
  if (status !== 0) {
    const error = popError(L);
    lua.lua_settop(L, top);
    throw new Error(error);
  }
  lua.lua_settop(L, top);
}

export function setTableField(L: unknown, index: number, name: string, value: LuaArg): void {
  pushValue(L, value);
  lua.lua_setfield(L, index, encoder.encode(name));
}

export { encoder, lauxlib, lua };
