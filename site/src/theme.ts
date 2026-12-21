export type ThemeSetting = 'auto' | 'light' | 'dark';

type ThemeListener = (dark: boolean) => void;

const STORAGE_KEY = 'opds-site-theme';
const ORDER: ThemeSetting[] = ['auto', 'light', 'dark'];
const LABELS: Record<ThemeSetting, string> = {
  auto: 'Automatic',
  light: 'Light',
  dark: 'Dark',
};
const media = window.matchMedia('(prefers-color-scheme: dark)');
const listeners = new Set<ThemeListener>();
let setting: ThemeSetting = 'auto';

function isSetting(value: string | null): value is ThemeSetting {
  return value === 'auto' || value === 'light' || value === 'dark';
}

function readSetting(): ThemeSetting {
  try {
    const value = localStorage.getItem(STORAGE_KEY);
    return isSetting(value) ? value : 'auto';
  } catch {
    return 'auto';
  }
}

function storeSetting(value: ThemeSetting): void {
  try {
    localStorage.setItem(STORAGE_KEY, value);
  } catch {
    return;
  }
}

export function isDarkTheme(): boolean {
  return setting === 'dark' || (setting === 'auto' && media.matches);
}

function applyTheme(): void {
  document.documentElement.dataset.theme = setting;
  const color = isDarkTheme() ? '#000000' : '#ffffff';
  for (const meta of document.querySelectorAll<HTMLMetaElement>('meta[name="theme-color"]')) {
    meta.content = color;
  }
}

function notifyTheme(): void {
  const dark = isDarkTheme();
  for (const listener of listeners) {
    listener(dark);
  }
}

export function getThemeSetting(): ThemeSetting {
  return setting;
}

export function themeLabel(value: ThemeSetting = setting): string {
  return LABELS[value];
}

export function setThemeSetting(value: ThemeSetting): void {
  setting = value;
  storeSetting(value);
  applyTheme();
  notifyTheme();
}

export function cycleTheme(): ThemeSetting {
  const next = ORDER[(ORDER.indexOf(setting) + 1) % ORDER.length];
  setThemeSetting(next);
  return next;
}

export function subscribeTheme(listener: ThemeListener): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

export function initTheme(): void {
  setting = readSetting();
  applyTheme();
  media.addEventListener('change', () => {
    if (setting !== 'auto') {
      return;
    }
    applyTheme();
    notifyTheme();
  });
}
