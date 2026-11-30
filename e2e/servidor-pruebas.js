/**
 * Servidor para las pruebas E2E: prepara la base de pruebas (copia con datos ficticios)
 * y levanta la aplicación completa (API + frontend) apuntando a ella.
 * Lo inicia Playwright automáticamente (playwright.config.js -> webServer).
 */
const { prepararBase } = require('../test/entorno-pruebas');

process.env.PORT = process.env.PORT || '3990';
process.env.LOG_LEVEL = 'warn';

prepararBase()
  .then(() => require('../src/server'))
  .catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
