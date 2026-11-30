const { pool } = require('./db/pool'); // carga también las variables de .env
const app = require('./app');
const { logger } = require('./utils/logger');
const { estadoBaseDeDatos } = require('./db/verificacion');

const PORT = Number(process.env.PORT) || 3000;

const server = app.listen(PORT, async () => {
  logger.info(`API escuchando en http://localhost:${PORT}/api (frontend en http://localhost:${PORT})`);
  // Chequeo al arrancar: avisa de inmediato si la BD no responde o faltan migraciones
  try {
    const estado = await estadoBaseDeDatos();
    if (estado.listo) logger.info('Base de datos lista (esquema suelos, migraciones al día)');
    else logger.warn('La base de datos no está lista. Ejecute: npm run db:check', estado);
  } catch (error) {
    logger.error(`No se pudo conectar a la base de datos: ${error.message}`);
  }
});

// Errores que no pasaron por Express: se registran para poder diagnosticarlos
process.on('unhandledRejection', (error) => logger.error(`Promesa rechazada sin manejar: ${error?.message}`, { stack: error?.stack }));
process.on('uncaughtException', (error) => {
  logger.error(`Excepción no capturada: ${error.message}`, { stack: error.stack });
  process.exit(1);
});

function cerrar() {
  logger.info('Cerrando el servidor...');
  server.close(() => pool.end().then(() => process.exit(0)));
}
process.on('SIGINT', cerrar);
process.on('SIGTERM', cerrar);
