type Space = 'files' | 'storage';


function bytesToBase64(data: Uint8Array): string {
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < data.length; i += chunk) {
    binary += String.fromCharCode(...data.subarray(i, i + chunk));
  }
  return btoa(binary);
}

function base64ToBytes(data: string): Uint8Array {
  const binary = atob(data);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

export class VirtualFs {
  private readonly spaces: Record<Space, Map<string, Uint8Array>> = {
    files: new Map(),
    storage: new Map(),
  };

  constructor(private readonly persistKey?: string) {
    this.loadStorage();
  }

  private key(prefix: string, name: string): string {
    return prefix ? `${prefix}/${name}` : name;
  }

  private loadStorage(): void {
    if (!this.persistKey) {
      return;
    }
    try {
      const raw = localStorage.getItem(this.persistKey);
      if (!raw) {
        return;
      }
      const parsed = JSON.parse(raw) as Record<string, string>;
      for (const [name, encoded] of Object.entries(parsed)) {
        if (typeof encoded === 'string') {
          this.spaces.storage.set(name, base64ToBytes(encoded));
        }
      }
    } catch (error) {
      console.warn('[opds emulator] could not read saved settings', error);
    }
  }

  private saveStorage(): void {
    if (!this.persistKey) {
      return;
    }
    try {
      const out: Record<string, string> = {};
      for (const [name, data] of this.spaces.storage) {
        out[name] = bytesToBase64(data);
      }
      localStorage.setItem(this.persistKey, JSON.stringify(out));
    } catch (error) {
      console.warn('[opds emulator] could not save settings', error);
    }
  }

  read(space: string, prefix: string, name: string, offset: number, length: number): Uint8Array | null {
    if (!(space in this.spaces)) {
      return null;
    }
    if (length > 65536) {
      return null;
    }
    const data = this.spaces[space as Space].get(this.key(prefix, name));
    if (!data) {
      return null;
    }
    const start = Math.max(0, Math.floor(offset));
    const end = Math.max(start, Math.min(data.length, start + Math.max(0, Math.floor(length))));
    return data.slice(start, end);
  }

  write(space: string, prefix: string, name: string, data: Uint8Array): boolean {
    if (!(space in this.spaces)) {
      return false;
    }
    this.spaces[space as Space].set(this.key(prefix, name), data.slice());
    if (space === 'storage') {
      this.saveStorage();
    }
    return true;
  }

  append(space: string, prefix: string, name: string, data: Uint8Array): boolean {
    if (!(space in this.spaces)) {
      return false;
    }
    const map = this.spaces[space as Space];
    const key = this.key(prefix, name);
    const old = map.get(key);
    if (!old) {
      map.set(key, data.slice());
    } else {
      const next = new Uint8Array(old.length + data.length);
      next.set(old, 0);
      next.set(data, old.length);
      map.set(key, next);
    }
    if (space === 'storage') {
      this.saveStorage();
    }
    return true;
  }

  exists(space: string, prefix: string, name: string): boolean {
    return space in this.spaces && this.spaces[space as Space].has(this.key(prefix, name));
  }

  remove(space: string, prefix: string, name: string): boolean {
    if (space in this.spaces) {
      this.spaces[space as Space].delete(this.key(prefix, name));
      if (space === 'storage') {
        this.saveStorage();
      }
    }
    return true;
  }

  size(space: string, prefix: string, name: string): number {
    if (!(space in this.spaces)) {
      return 0;
    }
    return this.spaces[space as Space].get(this.key(prefix, name))?.length ?? 0;
  }

  list(space: string, prefix: string): string[] {
    if (!(space in this.spaces)) {
      return [];
    }
    const base = prefix ? `${prefix}/` : '';
    const out = new Set<string>();
    for (const key of this.spaces[space as Space].keys()) {
      if (!key.startsWith(base)) {
        continue;
      }
      const rest = key.slice(base.length);
      if (!rest) {
        continue;
      }
      const slash = rest.indexOf('/');
      out.add(slash === -1 ? rest : rest.slice(0, slash));
    }
    return [...out].sort();
  }

  snapshot(space: string, prefix: string, name: string): Uint8Array | null {
    if (!(space in this.spaces)) {
      return null;
    }
    const data = this.spaces[space as Space].get(this.key(prefix, name));
    return data ? data.slice() : null;
  }

  seedSettings(): void {
    if (!this.exists('storage', '', 'settings.txt')) {
      const defaults = new TextEncoder().encode(
        [
          'v=2',
          'active=1',
          'folder=Downloads',
          'lang=auto',
          'theme=auto',
          'log=off',
          's.1.name=Project Gutenberg',
          's.1.url=https://www.gutenberg.org/ebooks.opds/',
          's.1.user=',
          's.1.pass=',
          's.2.name=Open Library',
          's.2.url=https://openlibrary.org/opds/',
          's.2.user=',
          's.2.pass=',
          '',
        ].join('\n')
      );
      this.write('storage', '', 'settings.txt', defaults);
    }
  }

  clearFiles(): void {
    this.spaces.files.clear();
  }

  clearStorage(): void {
    this.spaces.storage.clear();
    this.saveStorage();
  }

}
