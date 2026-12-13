import { defineConfig } from 'vite';

export default defineConfig({
  base: '/ritm-updates/',
  server: {
    host: '0.0.0.0',
    port: 5173,
    strictPort: true,
    allowedHosts: true,
  },
});
