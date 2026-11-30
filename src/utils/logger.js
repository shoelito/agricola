/**
 * Registro (logs) de la aplicación para la depuración en línea.
 *
 *   LOG_LEVEL  = debug | info (por defecto) | warn | error | silencio
 *   LOG_FORMAT = texto (por defecto, legible en consola) | json (una línea JSON por evento,
 *                para enviarlo a una herramienta de monitoreo o filtrarlo con jq)
 *
 * Cada evento de una petición lleva su id_peticion (cabecera X-Request-Id), con el que
 * se puede seguir todo lo que pasó en esa petición.
 */
const NIVELES = { debug: 10, info: 20, warn: 30, error: 40, silencio: 99 };

function nivelActual() {
  const configurado = process.env.LOG_LEVEL;
  return Object.hasOwn(NIVELES, configurado) ? NIVELES[configurado] : NIVELES.info;
}

function escribir(nivel, mensaje, datos = {}) {
  if (NIVELES[nivel] < nivelActual()) return;
  const fecha = new Date().toISOString();
  const salida = nivel === 'error' || nivel === 'warn' ? process.stderr : process.stdout;

  if (process.env.LOG_FORMAT === 'json') {
    salida.write(`${JSON.stringify({ fecha, nivel, mensaje, ...datos })}\n`);
    return;
  }
  const { id_peticion: id, stack, ...resto } = datos;
  const extra = Object.keys(resto).length ? ` ${JSON.stringify(resto)}` : '';
  const etiquetaId = id ? '[' + id.slice(0, 8) + '] ' : '';
  salida.write(`${fecha} ${nivel.toUpperCase().padEnd(5)} ${etiquetaId}${mensaje}${extra}\n`);
  if (stack) salida.write(`${stack}\n`);
}

const logger = {
  debug: (mensaje, datos) => escribir('debug', mensaje, datos),
  info: (mensaje, datos) => escribir('info', mensaje, datos),
  warn: (mensaje, datos) => escribir('warn', mensaje, datos),
  error: (mensaje, datos) => escribir('error', mensaje, datos),
};

module.exports = { logger, NIVELES };
