import { defineConfig } from 'vite';

const empty = new URL('./src/emulator/empty.ts', import.meta.url).pathname;

export default defineConfig({
  base: './',
  resolve: {
    alias: {
      child_process: empty,
      crypto: empty,
      fs: empty,
      module: empty,
      os: empty,
      path: empty,
      url: empty,
    },
  },
  optimizeDeps: {
    exclude: ['fengari'],
  },
  build: {
    target: 'es2022',
    outDir: 'dist',
    emptyOutDir: true,
  },
});
