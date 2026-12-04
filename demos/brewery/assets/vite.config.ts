import { fileURLToPath, URL } from 'node:url';
import { defineConfig } from 'vitest/config';
import solid from '@solidjs/vite-plugin';

// The bundles are files of Phoenix (priv/static/assets), without a hash:
// the root layouts of Phoenix load /assets/app.js, /assets/app.css, and
// /assets/live.js. `npm run watch` is the watcher of the dev endpoint.
// `vite build --mode test` (the browser tests): not minified, so that the
// stacks of the errors name the functions, and in its own directory
// (priv/static/test_assets, which the test endpoint serves at /assets), so
// that the dev watcher does not rebuild the bundles of a test run.
export default defineConfig(({ mode }) => ({
  plugins: [solid({ extensions: ['.jsx', '.tsx'] })],
  resolve: {
    alias: {
      '~': fileURLToPath(new URL('./src', import.meta.url)),
      // The stylesheets of the Pyro components (`mix pyro.gen` in pyro_components).
      '@pyro/css': fileURLToPath(new URL('../../../dist/css', import.meta.url)),
      // The recovery store of Pyro, which pyro-maniac-solid keeps its drafts in.
      '@pyro/recover': fileURLToPath(new URL('../../../pyro/priv/ts/recover.ts', import.meta.url)),
    },
    // One Solid for the app and the runtime of PyroManiac (a linked package),
    // and one @pyro/solid, so the scope that PyroManiacProvider gives reaches
    // the Pyro components of the app.
    dedupe: ['solid-js', '@solidjs/web', '@solidjs/router', '@pyro/solid'],
    // The generated Pyro components are linked: resolve their imports from here.
    preserveSymlinks: true,
  },
  // The chunks and the styles are loaded from /assets/.
  base: '/assets/',
  publicDir: false,
  build: {
    outDir: mode === 'test' ? '../priv/static/test_assets' : '../priv/static/assets',
    // A test build keeps the files of the last one: a run that loads them
    // while another build writes (a second checkout's, an agent's) gets its
    // chunks, not the app's HTML of a missing file.
    emptyOutDir: mode !== 'test',
    target: 'esnext',
    minify: mode !== 'test',
    sourcemap: true,
    assetsInlineLimit: 0,
    // One stylesheet (the theme, the base, the components, the pages) for
    // the app and the auth pages: no HTML of Vite links the split styles.
    cssCodeSplit: false,
    rollupOptions: {
      input: {
        app: fileURLToPath(new URL('./src/main.tsx', import.meta.url)),
        live: fileURLToPath(new URL('./src/live.ts', import.meta.url)),
      },
      output: {
        entryFileNames: '[name].js',
        chunkFileNames: 'chunks/[name]-[hash].js',
        assetFileNames: (asset) => (asset.names.some((name) => name.endsWith('.css')) ? 'app.css' : '[name][extname]'),
      },
    },
  },
  test: {
    environment: 'jsdom',
    globals: false,
    setupFiles: ['./test/setup.ts'],
  },
}));
