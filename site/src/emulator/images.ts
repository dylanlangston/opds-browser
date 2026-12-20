const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder('utf-8');
const MARKER = textEncoder.encode('\nXOPDSIMG:');

interface Dimensions {
  width: number;
  height: number;
}

interface ImageRecord {
  key: string;
  width: number;
  height: number;
  image: HTMLImageElement;
  url: string;
  loaded: boolean;
  released: boolean;
}

function u16be(data: Uint8Array, at: number): number {
  return ((data[at] << 8) | data[at + 1]) >>> 0;
}

function u16le(data: Uint8Array, at: number): number {
  return (data[at] | (data[at + 1] << 8)) >>> 0;
}

function u32le(data: Uint8Array, at: number): number {
  return (data[at] | (data[at + 1] << 8) | (data[at + 2] << 16) | (data[at + 3] << 24)) >>> 0;
}

function parsePng(data: Uint8Array): Dimensions | null {
  if (data.length < 24 || data[0] !== 0x89 || data[1] !== 0x50 || data[2] !== 0x4e || data[3] !== 0x47) {
    return null;
  }
  return { width: u16be(data, 16) * 65536 + u16be(data, 18), height: u16be(data, 20) * 65536 + u16be(data, 22) };
}

function parseJpeg(data: Uint8Array): Dimensions | null {
  if (data.length < 4 || data[0] !== 0xff || data[1] !== 0xd8) {
    return null;
  }
  let at = 2;
  while (at + 3 < data.length) {
    if (data[at] !== 0xff) {
      at += 1;
      continue;
    }
    while (at < data.length && data[at] === 0xff) {
      at += 1;
    }
    if (at >= data.length) {
      break;
    }
    const marker = data[at++];
    if (marker === 0xd8 || marker === 0xd9 || (marker >= 0xd0 && marker <= 0xd7)) {
      continue;
    }
    if (at + 1 >= data.length) {
      break;
    }
    const length = u16be(data, at);
    if (length < 2 || at + length > data.length) {
      break;
    }
    const isSof =
      (marker >= 0xc0 && marker <= 0xc3) ||
      (marker >= 0xc5 && marker <= 0xc7) ||
      (marker >= 0xc9 && marker <= 0xcb) ||
      (marker >= 0xcd && marker <= 0xcf);
    if (isSof && length >= 7) {
      return { height: u16be(data, at + 3), width: u16be(data, at + 5) };
    }
    at += length;
  }
  return null;
}

function parseGif(data: Uint8Array): Dimensions | null {
  if (data.length < 10) {
    return null;
  }
  if (data[0] !== 0x47 || data[1] !== 0x49 || data[2] !== 0x46) {
    return null;
  }
  return { width: u16le(data, 6), height: u16le(data, 8) };
}

function parseBmp(data: Uint8Array): Dimensions | null {
  if (data.length < 26 || data[0] !== 0x42 || data[1] !== 0x4d) {
    return null;
  }
  const width = u32le(data, 18);
  const height = Math.abs(u32le(data, 22) | 0);
  return width > 0 && height > 0 ? { width, height } : null;
}

function parseWebp(data: Uint8Array): Dimensions | null {
  if (data.length < 20 || data[0] !== 0x52 || data[1] !== 0x49 || data[2] !== 0x46 || data[3] !== 0x46) {
    return null;
  }
  const kind = String.fromCharCode(data[12], data[13], data[14], data[15]);
  if (kind === 'VP8X' && data.length >= 30) {
    const width = 1 + data[24] + (data[25] << 8) + (data[26] << 16);
    const height = 1 + data[27] + (data[28] << 8) + (data[29] << 16);
    return { width, height };
  }
  if (kind === 'VP8 ' && data.length >= 30) {
    const width = (data[26] | ((data[27] & 0x3f) << 8)) >>> 0;
    const height = (data[28] | ((data[29] & 0x3f) << 8)) >>> 0;
    return width > 0 && height > 0 ? { width, height } : null;
  }
  if (kind === 'VP8L' && data.length >= 25) {
    const bits = u32le(data, 21);
    return { width: (bits & 0x3fff) + 1, height: ((bits >>> 14) & 0x3fff) + 1 };
  }
  return null;
}

export function parseImageSize(data: Uint8Array): Dimensions | null {
  return parsePng(data) ?? parseJpeg(data) ?? parseGif(data) ?? parseBmp(data) ?? parseWebp(data);
}

export function makeImageReference(url: string, width: number, height: number): Uint8Array {
  const head = new Uint8Array(24);
  head.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], 0);
  head[12] = 0x49;
  head[13] = 0x48;
  head[14] = 0x44;
  head[15] = 0x52;
  head[16] = (width >>> 24) & 0xff;
  head[17] = (width >>> 16) & 0xff;
  head[18] = (width >>> 8) & 0xff;
  head[19] = width & 0xff;
  head[20] = (height >>> 24) & 0xff;
  head[21] = (height >>> 16) & 0xff;
  head[22] = (height >>> 8) & 0xff;
  head[23] = height & 0xff;
  const urlBytes = textEncoder.encode(url);
  const out = new Uint8Array(24 + MARKER.length + urlBytes.length);
  out.set(head, 0);
  out.set(MARKER, 24);
  out.set(urlBytes, 24 + MARKER.length);
  return out;
}

export function probeExternalImage(url: string): Promise<Dimensions> {
  return new Promise((resolve, reject) => {
    const image = new Image();
    let settled = false;
    const timer = window.setTimeout(() => {
      if (!settled) {
        settled = true;
        reject(new Error('image timeout'));
      }
    }, 15000);
    image.onload = () => {
      if (settled) {
        return;
      }
      settled = true;
      window.clearTimeout(timer);
      if (image.naturalWidth > 0 && image.naturalHeight > 0) {
        resolve({ width: image.naturalWidth, height: image.naturalHeight });
      } else {
        reject(new Error('bad image size'));
      }
    };
    image.onerror = () => {
      if (settled) {
        return;
      }
      settled = true;
      window.clearTimeout(timer);
      reject(new Error('image failed'));
    };
    image.src = url;
  });
}

export class ImageStore {
  private readonly records = new Map<string, ImageRecord>();
  private next = 0;

  constructor(private readonly onReady: () => void) {}

  decode(data: Uint8Array): (Dimensions & { key: string }) | null {
    const size = parseImageSize(data);
    if (!size) {
      return null;
    }
    const key = `img-${++this.next}`;
    const marker = data.subarray(24, 24 + MARKER.length);
    const isReference = marker.length === MARKER.length && marker.every((byte, index) => byte === MARKER[index]);
    const image = new Image();
    image.decoding = 'async';
    let url = '';
    let source = '';
    if (isReference) {
      source = textDecoder.decode(data.subarray(24 + MARKER.length));
    } else {
      const blob = new Blob([data.slice()]);
      url = URL.createObjectURL(blob);
      source = url;
    }
    const record: ImageRecord = {
      key,
      width: size.width,
      height: size.height,
      image,
      url,
      loaded: false,
      released: false,
    };
    this.records.set(key, record);
    image.onload = () => {
      if (record.released) {
        return;
      }
      record.loaded = true;
      this.onReady();
    };
    image.src = source;
    return { key, ...size };
  }

  get(key: string): HTMLImageElement | null {
    const record = this.records.get(key);
    if (!record || record.released || !record.loaded) {
      return null;
    }
    return record.image;
  }

  release(key: string): void {
    const record = this.records.get(key);
    if (!record) {
      return;
    }
    record.released = true;
    if (record.url) {
      URL.revokeObjectURL(record.url);
    }
    this.records.delete(key);
  }

  clear(): void {
    for (const key of [...this.records.keys()]) {
      this.release(key);
    }
  }
}
