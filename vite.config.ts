import { readFileSync, readdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { defineConfig, loadEnv, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import { BRANDS, resolveBrandId, type Brand } from './src/brands';

const escapeHtml = (s: string) => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function manifest(b: Brand) {
  return JSON.stringify(
    {
      name: b.appName,
      short_name: b.appShortName,
      description: b.description,
      start_url: '/host',
      scope: '/',
      display: 'standalone',
      orientation: 'any',
      background_color: b.colors.bg,
      theme_color: b.colors.bg,
      icons: [
        { src: '/icon-192.png', sizes: '192x192', type: 'image/png' },
        { src: '/icon-512.png', sizes: '512x512', type: 'image/png' },
        { src: '/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
      ],
    },
    null,
    2,
  );
}

/**
 * Racsy! Pilots: fills index.html with this bar's name and color, and serves its app icons and
 * home-screen manifest from brands/<id>/ (VITE_BRAND picks the bar; blank = charlies).
 */
function brandPlugin(brandId: string): Plugin {
  const b = BRANDS[brandId];
  const dir = resolve(__dirname, 'brands', brandId);
  const files = readdirSync(dir).filter((f) => f.endsWith('.png'));
  return {
    name: 'racsy-brand',
    transformIndexHtml(html) {
      return html
        .replace(/%BRAND_APP_NAME%/g, escapeHtml(b.appName))
        .replace(/%BRAND_SHORT_NAME%/g, escapeHtml(b.appShortName))
        .replace(/%BRAND_DESCRIPTION%/g, escapeHtml(b.description))
        .replace(/%BRAND_THEME%/g, escapeHtml(b.colors.bg));
    },
    configureServer(server) {
      server.middlewares.use((req, res, next) => {
        const name = (req.url ?? '').split('?')[0].replace(/^\//, '');
        if (name === 'manifest.webmanifest') {
          res.setHeader('Content-Type', 'application/manifest+json');
          return res.end(manifest(b));
        }
        if (files.includes(name)) {
          res.setHeader('Content-Type', 'image/png');
          return res.end(readFileSync(resolve(dir, name)));
        }
        next();
      });
    },
    generateBundle() {
      for (const f of files) this.emitFile({ type: 'asset', fileName: f, source: readFileSync(resolve(dir, f)) });
      this.emitFile({ type: 'asset', fileName: 'manifest.webmanifest', source: manifest(b) });
    },
  };
}

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '');
  const brandId = resolveBrandId(process.env.VITE_BRAND ?? env.VITE_BRAND);
  return {
    plugins: [react(), tailwindcss(), brandPlugin(brandId)],
    server: { host: true },
    test: {
      include: ['src/**/*.test.ts', 'netlify/**/*.test.ts', 'supabase/**/*.test.ts'],
    },
  };
});
