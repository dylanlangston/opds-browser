import { ImageStore } from './images';

const WIDTH = 480;
const HEIGHT = 800;
const FONT_FAMILY = 'ui-sans-serif, -apple-system, "Segoe UI", "Helvetica Neue", Arial, sans-serif';
const BAYER = [
  [0, 8, 2, 10],
  [12, 4, 14, 6],
  [3, 11, 1, 9],
  [15, 7, 13, 5],
];

function roundRectPath(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  radius: number
): void {
  const r = Math.max(0, Math.min(radius, w / 2, h / 2));
  ctx.beginPath();
  if (r === 0) {
    ctx.rect(x, y, w, h);
    return;
  }
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.arcTo(x + w, y, x + w, y + r, r);
  ctx.lineTo(x + w, y + h - r);
  ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
  ctx.lineTo(x + r, y + h);
  ctx.arcTo(x, y + h, x, y + h - r, r);
  ctx.lineTo(x, y + r);
  ctx.arcTo(x, y, x + r, y, r);
  ctx.closePath();
}

export class EinkRenderer {
  readonly canvas: HTMLCanvasElement;
  private readonly ctx: CanvasRenderingContext2D;
  private readonly measureContext: CanvasRenderingContext2D;
  private readonly measureCache = new Map<string, number>();
  private readonly patternTiles = new Map<string, CanvasPattern | null>();
  private readonly images: ImageStore;
  private dark = false;
  private paper = '#ffffff';
  private inkColor = '#000000';

  constructor(canvas: HTMLCanvasElement, images: ImageStore) {
    this.canvas = canvas;
    this.images = images;
    canvas.width = WIDTH;
    canvas.height = HEIGHT;
    const ctx = canvas.getContext('2d', { alpha: false });
    if (!ctx) {
      throw new Error('Canvas 2D context is unavailable');
    }
    this.ctx = ctx;
    const measureCanvas = document.createElement('canvas');
    const measureContext = measureCanvas.getContext('2d');
    if (!measureContext) {
      throw new Error('Canvas measurement context is unavailable');
    }
    this.measureContext = measureContext;
  }

  private font(px: number): string {
    return `${Math.max(1, Math.round(px))}px ${FONT_FAMILY}`;
  }

  setSystemDark(dark: boolean): void {
    if (this.dark === dark) {
      return;
    }
    this.dark = dark;
    this.paper = dark ? '#000000' : '#ffffff';
    this.inkColor = dark ? '#ffffff' : '#000000';
    this.patternTiles.clear();
  }

  private color(color: number | null): string {
    return color === 0 ? this.paper : this.inkColor;
  }

  measure(px: number, text: string): number {
    const key = `${px}|${text}`;
    const hit = this.measureCache.get(key);
    if (hit !== undefined) {
      return hit;
    }
    this.measureContext.font = this.font(px);
    const width = Math.round(this.measureContext.measureText(text).width);
    if (this.measureCache.size >= 512) {
      this.measureCache.clear();
    }
    this.measureCache.set(key, width);
    return width;
  }

  begin(): void {
    const ctx = this.ctx;
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.filter = 'none';
    ctx.fillStyle = this.paper;
    ctx.fillRect(0, 0, WIDTH, HEIGHT);
    ctx.textBaseline = 'top';
    ctx.lineJoin = 'miter';
  }

  end(): void {
    this.ctx.restore();
  }

  clear(_value: number): void {
    this.ctx.fillStyle = this.paper;
    this.ctx.fillRect(0, 0, WIDTH, HEIGHT);
  }

  text(x: number, y: number, text: string, px: number, color: number | null): void {
    const ctx = this.ctx;
    ctx.font = this.font(px);
    ctx.fillStyle = this.color(color);
    ctx.fillText(text, x, y);
  }

  textBox(
    x: number,
    y: number,
    w: number,
    _h: number,
    text: string,
    px: number,
    color: number | null
  ): void {
    const ctx = this.ctx;
    ctx.font = this.font(px);
    ctx.fillStyle = this.color(color);
    const words = text.split(/\s+/).filter(Boolean);
    let line = '';
    let cy = y;
    for (const word of words) {
      const trial = line ? `${line} ${word}` : word;
      if (line && this.measure(px, trial) > w) {
        ctx.fillText(line, x, cy);
        line = word;
        cy += px + 4;
      } else {
        line = trial;
      }
    }
    if (line) {
      ctx.fillText(line, x, cy);
    }
  }

  rect(
    x: number,
    y: number,
    w: number,
    h: number,
    radius: number,
    fill: boolean,
    lineWidth: number,
    color: number | null
  ): void {
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx = this.ctx;
    roundRectPath(ctx, x, y, w, h, radius);
    if (fill) {
      ctx.fillStyle = this.color(color);
      ctx.fill();
    } else {
      ctx.strokeStyle = this.color(color);
      ctx.lineWidth = Math.max(1, lineWidth);
      ctx.stroke();
    }
  }

  line(x1: number, y1: number, x2: number, y2: number, lineWidth: number, color: number | null): void {
    const ctx = this.ctx;
    ctx.strokeStyle = this.color(color);
    ctx.lineWidth = Math.max(1, lineWidth);
    ctx.beginPath();
    ctx.moveTo(x1, y1);
    ctx.lineTo(x2, y2);
    ctx.stroke();
  }

  circle(x: number, y: number, r: number, fill: boolean, lineWidth: number, color: number | null): void {
    if (r <= 0) {
      return;
    }
    const ctx = this.ctx;
    ctx.beginPath();
    ctx.arc(x, y, r, 0, Math.PI * 2);
    if (fill) {
      ctx.fillStyle = this.color(color);
      ctx.fill();
    } else {
      ctx.strokeStyle = this.color(color);
      ctx.lineWidth = Math.max(1, lineWidth);
      ctx.stroke();
    }
  }

  private patternFor(density: number, color: number | null): CanvasPattern | null {
    const fill = this.color(color);
    const key = `${density}|${fill}`;
    if (this.patternTiles.has(key)) {
      return this.patternTiles.get(key) ?? null;
    }
    const tile = document.createElement('canvas');
    tile.width = 4;
    tile.height = 4;
    const tileCtx = tile.getContext('2d');
    let pattern: CanvasPattern | null = null;
    if (tileCtx) {
      tileCtx.fillStyle = fill;
      for (let y = 0; y < 4; y += 1) {
        for (let x = 0; x < 4; x += 1) {
          if (Math.floor((BAYER[y][x] * 100) / 16) < density) {
            tileCtx.fillRect(x, y, 1, 1);
          }
        }
      }
      pattern = this.ctx.createPattern(tile, 'repeat');
    }
    this.patternTiles.set(key, pattern);
    return pattern;
  }

  pattern(x: number, y: number, w: number, h: number, density: number, color: number | null): void {
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx = this.ctx;
    const pattern = this.patternFor(density, color);
    if (!pattern) {
      return;
    }
    ctx.fillStyle = pattern;
    ctx.fillRect(x, y, w, h);
  }

  image(key: string, x: number, y: number, w: number, h: number, invert: boolean): void {
    const image = this.images.get(key);
    if (!image) {
      return;
    }
    const width = w > 0 ? w : image.naturalWidth;
    const height = h > 0 ? h : image.naturalHeight;
    if (width <= 0 || height <= 0) {
      return;
    }
    const ctx = this.ctx;
    const shouldInvert = invert !== this.dark;
    if (shouldInvert) {
      ctx.save();
      ctx.filter = 'invert(1)';
    }
    ctx.drawImage(image, x, y, width, height);
    if (shouldInvert) {
      ctx.restore();
    }
  }
}
