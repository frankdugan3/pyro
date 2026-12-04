import { fileURLToPath, URL } from 'node:url';
import { defineConfig } from 'vitest/config';
import solid from '@solidjs/vite-plugin';

export default defineConfig({
  plugins: [solid({ extensions: ['.jsx', '.tsx'] })],
  resolve: {
    // The generated Pyro components (`mix pyro.gen` in pyro_components).
    alias: {
      '@pyro/solid': fileURLToPath(new URL('../../dist/solid/src/index.ts', import.meta.url)),
      // The recovery store of Pyro (the drafts): its TypeScript source.
      '@pyro/recover': fileURLToPath(new URL('../../pyro/priv/ts/recover.ts', import.meta.url)),
    },
    dedupe: ['solid-js', '@solidjs/web'],
  },
  test: {
    environment: 'jsdom',
    globals: false,
    setupFiles: ['./test/setup.ts'],
  },
});
