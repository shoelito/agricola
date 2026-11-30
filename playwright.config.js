/**
 * Pruebas E2E (de punta a punta) del frontend con Playwright.
 *   docker compose -f docker-compose.pruebas.yml up -d
 *   npm run test:e2e
 * El reporte HTML queda en playwright-report/ y las capturas en entregables/capturas/.
 */
const { defineConfig, devices } = require('@playwright/test');

module.exports = defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  workers: 1, // las pruebas siguen un flujo y comparten la misma base de pruebas
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    baseURL: 'http://localhost:3990',
    locale: 'es-CR',
    viewport: { width: 1280, height: 860 },
    screenshot: 'only-on-failure',
    trace: 'retain-on-failure',
  },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'], viewport: { width: 1280, height: 860 } } }],
  webServer: {
    command: 'node e2e/servidor-pruebas.js',
    url: 'http://localhost:3990/api/health',
    timeout: 60_000,
    reuseExistingServer: false,
  },
});
