import '@marcomattes/epaper-components/styles/tokens.css';
import '@marcomattes/epaper-components/styles/base.css';
import '@marcomattes/epaper-components/styles/components.css';
import '@marcomattes/epaper-components/button';
import '@marcomattes/epaper-components/card';
import '@marcomattes/epaper-components/dropdown';
import '@marcomattes/epaper-components/float-button';
import '@marcomattes/epaper-components/input';
import '@marcomattes/epaper-components/statistic';
import '@marcomattes/epaper-components/tag';
import './styles.css';
import { registerOpdsEmulator } from './components/opds-emulator';
import { cycleTheme, getThemeSetting, initTheme, themeLabel } from './theme';

initTheme();
registerOpdsEmulator();

const themeIcons: Record<string, string> = {
  auto: 'cog',
  light: 'sun',
  dark: 'moon',
};
const themeButton = document.querySelector<HTMLElement>('[data-role="theme-toggle"]');
const renderThemeLabel = (): void => {
  if (!themeButton) {
    return;
  }
  const setting = getThemeSetting();
  const label = `Theme: ${themeLabel(setting)}`;
  themeButton.setAttribute('label', label);
  themeButton.setAttribute('icon', themeIcons[setting] ?? 'cog');
  const inner = themeButton.querySelector<HTMLButtonElement>('button');
  if (inner) {
    inner.title = label;
  }
};
if (themeButton) {
  renderThemeLabel();
  themeButton.addEventListener('click', () => {
    cycleTheme();
    renderThemeLabel();
  });
}

for (const el of document.querySelectorAll<HTMLElement>('[data-year]')) {
  el.textContent = String(new Date().getFullYear());
}
