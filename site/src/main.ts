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

registerOpdsEmulator();

for (const el of document.querySelectorAll<HTMLElement>('[data-year]')) {
  el.textContent = String(new Date().getFullYear());
}
