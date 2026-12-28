import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

export default defineConfig({
  site: 'https://pulga.urcalab.com',
  trailingSlash: 'never',
  // privacidad.html y no privacidad/index.html: las apps abren /privacidad sin barra final.
  build: { format: 'file', inlineStylesheets: 'never' },
  integrations: [sitemap()],
  // La política de seguridad no deja cargar nada incrustado como data:.
  vite: { build: { assetsInlineLimit: 0 } },
  devToolbar: { enabled: false },
});
