const { randomUUID } = require('node:crypto');
const { logger } = require('../utils/logger');

const FORMATO_ID = /^[\w-]{8,64}$/;

/**
 * Asigna un identificador a cada petición (X-Request-Id) y registra, al terminar,
 * el método, la ruta, el código de respuesta y la duración.
 *   2xx/3xx -> info, 4xx -> warn, 5xx -> error
 * Si el cliente envía su propio X-Request-Id válido, se reutiliza (permite seguir una
 * petición desde el frontend hasta la base de datos).
 */
function registroPeticiones(req, res, next) {
  const recibido = req.get('X-Request-Id');
  req.id = recibido && FORMATO_ID.test(recibido) ? recibido : randomUUID();
  res.set('X-Request-Id', req.id);

  const inicio = process.hrtime.bigint();
  res.on('finish', () => {
    const ms = Number(process.hrtime.bigint() - inicio) / 1e6;
    let nivel = 'info';
    if (res.statusCode >= 500) nivel = 'error';
    else if (res.statusCode >= 400) nivel = 'warn';
    logger[nivel](`${req.method} ${req.originalUrl} ${res.statusCode} ${ms.toFixed(1)} ms`, {
      id_peticion: req.id,
      ...(res.locals.errorRegistrado && { error: res.locals.errorRegistrado }),
    });
  });
  next();
}

module.exports = { registroPeticiones };
