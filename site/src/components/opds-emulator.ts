import { OpdsLuaEmulator } from '../emulator/emulator';
import { isDarkTheme, subscribeTheme } from '../theme';

const WIDTH = 480;
const HEIGHT = 800;
let emulatorCounter = 0;

const TEMPLATE = `
<div class="emu" data-state="loading">
  <div class="emu-device">
    <button type="button" class="emu-side emu-side--up" data-role="side-up"
      aria-label="Previous page or scroll up" title="Previous / scroll up"></button>
    <button type="button" class="emu-side emu-side--down" data-role="side-down"
      aria-label="Next page or scroll down" title="Next / scroll down"></button>
    <div class="emu-screen">
      <canvas class="emu-canvas" width="${WIDTH}" height="${HEIGHT}" tabindex="0"
        role="application" aria-label="OPDS Browser interactive emulator"></canvas>
      <div class="emu-overlay" data-role="loading" role="status">
        <span class="emu-kicker">Booting InkApp</span>
        <span class="emu-status" data-role="status-text">Loading Lua runtime…</span>
      </div>
      <div class="emu-overlay emu-overlay--error" data-role="error" role="alert" hidden>
        <span class="emu-kicker">Emulator error</span>
        <p class="emu-error" data-role="error-text"></p>
        <span class="emu-hint">Use Emulator options to reset the app.</span>
      </div>
      <div class="emu-dialog-wrap" data-role="dialog" hidden>
        <div class="emu-dialog ink-card" role="dialog" aria-modal="true" data-role="dialog-panel">
          <header class="ink-card__header">
            <h2 class="ink-card__title" data-role="dialog-title"></h2>
          </header>
          <div class="ink-card__body">
            <p class="emu-dialog-message" data-role="dialog-message" hidden></p>
            <label class="emu-dialog-field" data-role="dialog-field">
              <span class="emu-dialog-label">Value</span>
              <e-input data-role="dialog-input"></e-input>
            </label>
            <div class="emu-dialog-actions">
              <e-button variant="secondary" data-role="dialog-cancel">Cancel</e-button>
              <e-button variant="primary" data-role="dialog-ok">OK</e-button>
            </div>
          </div>
        </div>
      </div>
    </div>
    <div class="emu-chin">
      <button type="button" class="emu-home" data-role="back" aria-label="Back" title="Back">
        <span aria-hidden="true">←</span>
      </button>
    </div>
  </div>
  <div class="emu-controls">
    <span class="emu-controls__hint">Esc = Back · arrows/PageUp/PageDown or side buttons page/scroll</span>
    <e-dropdown class="emu-options" align="right">
      <e-float-button slot="trigger" icon="more" label="Emulator options" primary="false"></e-float-button>
      <e-dropdown-item icon="refresh" label="Reset app"></e-dropdown-item>
      <e-dropdown-item icon="trash" label="Clear data"></e-dropdown-item>
    </e-dropdown>
  </div>
  <p class="sr-only" data-role="help">Interactive OPDS Browser emulator. Focus the screen and use the arrow keys or Page Up and Page Down to turn pages and scroll; Escape or Backspace goes back. The device side buttons and Back button are also keyboard accessible.</p>
  <div class="emu-downloads" data-role="downloads" aria-live="polite" hidden>
    <span class="emu-downloads__label">Browser download</span>
    <span class="emu-downloads__links" data-role="download-links"></span>
  </div>
</div>
`;

interface PendingDialog {
  kind: 'prompt' | 'confirm';
  resolve: (value: string | boolean | null) => void;
}

export class OpdsEmulatorElement extends HTMLElement {
  private emulator: OpdsLuaEmulator | null = null;
  private root!: HTMLElement;
  private canvas!: HTMLCanvasElement;
  private loadingEl!: HTMLElement;
  private errorEl!: HTMLElement;
  private errorText!: HTMLElement;
  private statusText!: HTMLElement;
  private dialogWrap!: HTMLElement;
  private dialogPanel!: HTMLElement;
  private dialogTitle!: HTMLElement;
  private dialogMessage!: HTMLElement;
  private dialogField!: HTMLElement;
  private dialogInput!: HTMLElement & { value: string };
  private pendingDialog: PendingDialog | null = null;
  private dialogReturnFocus: HTMLElement | null = null;
  private downloadsEl!: HTMLElement;
  private downloadLinks!: HTMLElement;
  private downloadUrls: string[] = [];
  private press: { id: number; x: number; y: number; longTimer: number; longFired: boolean } | null = null;
  private unsubscribeTheme: (() => void) | null = null;
  private disposed = false;

  connectedCallback(): void {
    if (this.root) {
      return;
    }
    this.innerHTML = TEMPLATE;
    const uid = ++emulatorCounter;
    const help = this.querySelector('[data-role="help"]') as HTMLElement;
    help.id = `emu-help-${uid}`;
    this.canvas = this.querySelector('.emu-canvas') as HTMLCanvasElement;
    this.canvas.setAttribute('aria-describedby', help.id);
    this.root = this.querySelector('.emu') as HTMLElement;
    this.loadingEl = this.querySelector('[data-role="loading"]') as HTMLElement;
    this.errorEl = this.querySelector('[data-role="error"]') as HTMLElement;
    this.errorText = this.querySelector('[data-role="error-text"]') as HTMLElement;
    this.statusText = this.querySelector('[data-role="status-text"]') as HTMLElement;
    this.dialogWrap = this.querySelector('[data-role="dialog"]') as HTMLElement;
    this.dialogPanel = this.querySelector('[data-role="dialog-panel"]') as HTMLElement;
    this.dialogTitle = this.querySelector('[data-role="dialog-title"]') as HTMLElement;
    this.dialogMessage = this.querySelector('[data-role="dialog-message"]') as HTMLElement;
    this.dialogField = this.querySelector('[data-role="dialog-field"]') as HTMLElement;
    this.dialogInput = this.querySelector('[data-role="dialog-input"]') as HTMLElement & { value: string };
    this.dialogTitle.id = `emu-dialog-title-${uid}`;
    this.dialogMessage.id = `emu-dialog-message-${uid}`;
    this.dialogPanel.setAttribute('aria-labelledby', this.dialogTitle.id);
    this.downloadsEl = this.querySelector('[data-role="downloads"]') as HTMLElement;
    this.downloadLinks = this.querySelector('[data-role="download-links"]') as HTMLElement;
    this.bindControls();
    this.emulator = new OpdsLuaEmulator(
      this.canvas,
      {
        onPrompt: (title, initial) => this.openPrompt(title, initial),
        onConfirm: (title, message) => this.openConfirm(title, message),
        onRuntimeError: (message) => this.showError(message),
        onDownload: (name, bytes) => this.offerDownload(name, bytes),
        onDirectDownload: (url) => this.offerDirectDownload(url),
      },
      isDarkTheme()
    );
    this.unsubscribeTheme = subscribeTheme((dark) => {
      this.emulator?.setSystemDark(dark);
    });
    void this.boot();
  }

  disconnectedCallback(): void {
    this.disposed = true;
    this.unsubscribeTheme?.();
    this.unsubscribeTheme = null;
    this.cancelDialog();
    this.clearPress();
    this.clearDownloadLinks();
    this.emulator?.dispose();
    this.emulator = null;
  }

  private bindControls(): void {
    this.addEventListener('click', (event) => {
      const target = event.target as Element | null;
      if (target?.closest('[data-role="back"]')) {
        this.cancelDialog();
        this.emulator?.back();
        return;
      }
      const side = target?.closest<HTMLElement>('[data-role="side-up"], [data-role="side-down"]');
      if (side) {
        this.pressKey(side.dataset.role === 'side-up' ? 'up' : 'down');
      }
    });
    this.addEventListener('e-click', (event) => {
      const target = (event.target as Element | null)?.closest<HTMLElement>('[data-role]');
      if (!target) {
        return;
      }
      if (target.dataset.role === 'dialog-cancel') {
        this.closeDialog(null);
      } else if (target.dataset.role === 'dialog-ok') {
        this.submitDialog();
      }
    });
    this.addEventListener('e-select', (event) => {
      const target = event.target as Element | null;
      if (!target?.closest('.emu-options')) {
        return;
      }
      const index = (event as CustomEvent<{ index?: number }>).detail?.index;
      if (index === 0) {
        this.cancelDialog();
        void this.reset();
      } else if (index === 1) {
        void this.clearData();
      }
    });
    this.dialogWrap.addEventListener('pointerdown', (event) => {
      if (event.target === this.dialogWrap) {
        this.closeDialog(null);
      }
    });
    this.dialogWrap.addEventListener('keydown', (event) => {
      if (event.key === 'Escape') {
        event.preventDefault();
        this.closeDialog(null);
      } else if (event.key === 'Tab') {
        this.trapDialogFocus(event);
      } else if (event.key === 'Enter' && event.target instanceof HTMLInputElement) {
        event.preventDefault();
        this.submitDialog();
      }
    });
    this.canvas.addEventListener('pointerdown', (event) => this.onPointerDown(event));
    this.canvas.addEventListener('pointerup', (event) => this.onPointerUp(event));
    this.canvas.addEventListener('pointercancel', () => {
      this.clearPress();
      this.emulator?.sendPointer('up', -999, -999, 'tap');
    });
    this.canvas.addEventListener('keydown', (event) => {
      if (event.key === 'Escape' || event.key === 'Backspace') {
        event.preventDefault();
        this.emulator?.back();
        return;
      }
      if (
        event.key === 'ArrowUp' ||
        event.key === 'ArrowLeft' ||
        event.key === 'PageUp'
      ) {
        event.preventDefault();
        this.pressKey('up');
      } else if (
        event.key === 'ArrowDown' ||
        event.key === 'ArrowRight' ||
        event.key === 'PageDown'
      ) {
        event.preventDefault();
        this.pressKey('down');
      }
    });
  }

  private pressKey(key: 'up' | 'down'): void {
    this.cancelDialog();
    this.emulator?.sendKey('down', key);
    this.emulator?.sendKey('up', key);
  }

  private button(role: string): HTMLElement {
    return this.querySelector(`[data-role="${role}"]`) as HTMLElement;
  }

  private focusControl(role: string): void {
    const host = this.button(role);
    const target = host.matches('button, input, a[href], [tabindex]')
      ? host
      : host.querySelector<HTMLElement>('button, input, a[href], [tabindex]');
    target?.focus({ preventScroll: true });
  }

  private dialogFocusable(): HTMLElement[] {
    return Array.from(
      this.dialogWrap.querySelectorAll<HTMLElement>('input, button, a[href], [tabindex]:not([tabindex="-1"])')
    ).filter(
      (el) => !el.hidden && el.getClientRects().length > 0 && !(el as HTMLButtonElement).disabled
    );
  }

  private trapDialogFocus(event: KeyboardEvent): void {
    const items = this.dialogFocusable();
    if (items.length === 0) {
      event.preventDefault();
      return;
    }
    const first = items[0];
    const last = items[items.length - 1];
    const active = document.activeElement as HTMLElement | null;
    const inside = active ? this.dialogWrap.contains(active) : false;
    if (event.shiftKey) {
      if (!inside || active === first) {
        event.preventDefault();
        last.focus();
      }
    } else if (!inside || active === last) {
      event.preventDefault();
      first.focus();
    }
  }

  private setState(state: 'loading' | 'ready' | 'error'): void {
    this.root.dataset.state = state;
    this.loadingEl.hidden = state !== 'loading';
    this.errorEl.hidden = state !== 'error';
  }

  private async boot(): Promise<void> {
    this.setState('loading');
    this.statusText.textContent = 'Loading Lua runtime…';
    try {
      await this.emulator?.start();
      if (!this.disposed) {
        this.setState('ready');
      }
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      this.showError(message);
    }
  }

  private clearDownloadLinks(): void {
    for (const url of this.downloadUrls) {
      URL.revokeObjectURL(url);
    }
    this.downloadUrls = [];
    this.downloadLinks.replaceChildren();
    this.downloadsEl.hidden = true;
  }

  private offerDownload(name: string, bytes: Uint8Array): void {
    const blob = new Blob([bytes.slice()]);
    const url = URL.createObjectURL(blob);
    this.downloadUrls.push(url);
    const item = document.createElement('a');
    item.href = url;
    item.download = name;
    item.className = 'emu-download-link';
    item.textContent = `${name} (save again)`;
    this.downloadLinks.appendChild(item);
    this.downloadsEl.hidden = false;
    const trigger = document.createElement('a');
    trigger.href = url;
    trigger.download = name;
    trigger.style.display = 'none';
    document.body.appendChild(trigger);
    trigger.click();
    window.setTimeout(() => trigger.remove(), 1000);
  }

  private offerDirectDownload(url: string): void {
    const frame = document.createElement('iframe');
    frame.hidden = true;
    frame.src = url;
    document.body.appendChild(frame);
    window.setTimeout(() => frame.remove(), 60000);
  }

  private async reset(): Promise<void> {
    this.clearDownloadLinks();
    this.setState('loading');
    this.statusText.textContent = 'Restarting the reader…';
    try {
      await this.emulator?.reset();
      if (!this.disposed) {
        this.setState('ready');
      }
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      this.showError(message);
    }
  }

  private async clearData(): Promise<void> {
    this.cancelDialog();
    const confirmed = await this.openConfirm(
      'Clear saved data?',
      'This removes saved sources, credentials and settings from this browser.'
    );
    if (!confirmed || this.disposed) {
      return;
    }
    this.clearDownloadLinks();
    this.setState('loading');
    this.statusText.textContent = 'Clearing saved settings…';
    try {
      await this.emulator?.clearData();
      if (!this.disposed) {
        this.setState('ready');
      }
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      this.showError(message);
    }
  }

  private showError(message: string): void {
    this.errorText.textContent = message;
    this.setState('error');
  }

  private toLogical(event: PointerEvent): { x: number; y: number } {
    const rect = this.canvas.getBoundingClientRect();
    const x = ((event.clientX - rect.left) / rect.width) * WIDTH;
    const y = ((event.clientY - rect.top) / rect.height) * HEIGHT;
    return {
      x: Math.max(0, Math.min(WIDTH, x)),
      y: Math.max(0, Math.min(HEIGHT, y)),
    };
  }

  private clearPress(): void {
    if (this.press) {
      window.clearTimeout(this.press.longTimer);
      this.press = null;
    }
  }

  private onPointerDown(event: PointerEvent): void {
    if (this.root.dataset.state !== 'ready' || this.press) {
      return;
    }
    event.preventDefault();
    this.canvas.focus({ preventScroll: true });
    this.canvas.setPointerCapture(event.pointerId);
    const pos = this.toLogical(event);
    const state = {
      id: event.pointerId,
      x: pos.x,
      y: pos.y,
      longTimer: 0,
      longFired: false,
    };
    state.longTimer = window.setTimeout(() => {
      state.longFired = true;
    }, 550);
    this.press = state;
    this.emulator?.sendPointer('down', pos.x, pos.y);
  }

  private onPointerUp(event: PointerEvent): void {
    if (!this.press || this.press.id !== event.pointerId) {
      return;
    }
    event.preventDefault();
    const long = this.press.longFired;
    this.clearPress();
    const pos = this.toLogical(event);
    this.emulator?.sendPointer('up', pos.x, pos.y, long ? 'long' : 'tap');
  }

  private openPrompt(title: string, initial: string): Promise<string | null> {
    return this.openDialog('prompt', title, '', initial).then((value) =>
      typeof value === 'string' ? value : null
    );
  }

  private openConfirm(title: string, message: string): Promise<boolean> {
    return this.openDialog('confirm', title, message, '').then((value) => value === true);
  }

  private openDialog(
    kind: 'prompt' | 'confirm',
    title: string,
    message: string,
    initial: string
  ): Promise<string | boolean | null> {
    this.cancelDialog();
    const active = document.activeElement;
    this.dialogReturnFocus =
      active instanceof HTMLElement && active !== document.body ? active : null;
    const titleText = title || (kind === 'prompt' ? 'Input' : 'Confirm');
    this.dialogTitle.textContent = titleText;
    this.dialogMessage.textContent = message;
    this.dialogMessage.hidden = !message;
    if (message) {
      this.dialogPanel.setAttribute('aria-describedby', this.dialogMessage.id);
    } else {
      this.dialogPanel.removeAttribute('aria-describedby');
    }
    this.dialogInput.setAttribute('aria-label', titleText);
    this.dialogField.hidden = kind !== 'prompt';
    this.dialogInput.value = initial;
    this.dialogInput.setAttribute('value', initial);
    this.dialogWrap.hidden = false;
    window.setTimeout(() => {
      if (this.disposed || !this.pendingDialog || this.pendingDialog.kind !== kind) {
        return;
      }
      const input = this.dialogInput.querySelector('input');
      if (kind === 'prompt' && input) {
        input.focus();
        input.select();
      } else {
        this.focusControl('dialog-ok');
      }
    }, 0);
    return new Promise((resolve) => {
      this.pendingDialog = { kind, resolve };
    });
  }

  private submitDialog(): void {
    if (!this.pendingDialog) {
      return;
    }
    const value = this.pendingDialog.kind === 'prompt' ? this.dialogInput.value : true;
    this.closeDialog(value);
  }

  private closeDialog(value: string | boolean | null): void {
    const pending = this.pendingDialog;
    this.pendingDialog = null;
    this.dialogWrap.hidden = true;
    if (pending) {
      pending.resolve(value);
    }
    if (!this.disposed) {
      const restore = this.dialogReturnFocus;
      this.dialogReturnFocus = null;
      const visible = restore && restore.isConnected && restore.getClientRects().length > 0;
      (visible ? restore : this.canvas).focus({ preventScroll: true });
    }
  }

  private cancelDialog(): void {
    if (this.pendingDialog) {
      this.closeDialog(null);
    }
  }
}

export function registerOpdsEmulator(): void {
  if (!customElements.get('opds-emulator')) {
    customElements.define('opds-emulator', OpdsEmulatorElement);
  }
}
