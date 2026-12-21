import '@marcomattes/epaper-components/styles/tokens.css';
import '@marcomattes/epaper-components/styles/base.css';
import '@marcomattes/epaper-components/styles/components.css';
import '@marcomattes/epaper-components/button';
import '@marcomattes/epaper-components/card';
import '@marcomattes/epaper-components/input';
import '@marcomattes/epaper-components/statistic';
import '@marcomattes/epaper-components/tag';
import './styles.css';
import { registerOpdsEmulator } from './components/opds-emulator';
import { cycleTheme, getThemeSetting, initTheme, themeLabel } from './theme';

initTheme();
registerOpdsEmulator();

const themeButton = document.querySelector<HTMLElement>('[data-role="theme-toggle"]');
const themeText = themeButton?.querySelector<HTMLElement>('[data-role="theme-label"]');
const renderThemeLabel = (): void => {
  if (themeText) {
    themeText.textContent = `Theme: ${themeLabel(getThemeSetting())}`;
  }
};
if (themeButton) {
  renderThemeLabel();
  themeButton.addEventListener('e-click', () => {
    cycleTheme();
    renderThemeLabel();
  });
}

for (const el of document.querySelectorAll<HTMLElement>('[data-year]')) {
  el.textContent = String(new Date().getFullYear());
}
