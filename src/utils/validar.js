const { HttpError } = require('./httpError');

/**
 * Valida y normaliza el cuerpo de una petición según un esquema.
 *
 * Esquema: { campo: { tipo, requerido, ...reglas } }
 *   tipo: 'texto' | 'correo' | 'numero' | 'entero' | 'fecha' | 'booleano'
 *   max / minLargo:  largo máximo / mínimo (texto, correo)
 *   valores:         lista de valores permitidos (texto)
 *   min / maxValor:  rango permitido (numero)
 *
 * Con { parcial: true } (actualizaciones) no se exigen los campos requeridos,
 * solo se validan los que vengan.
 *
 * Devuelve un objeto que contiene únicamente los campos del esquema.
 */
function validar(body, esquema, { parcial = false } = {}) {
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new HttpError(400, 'El cuerpo de la petición debe ser un objeto JSON');
  }

  const datos = {};
  const errores = [];
  for (const [campo, reglas] of Object.entries(esquema)) {
    const valor = typeof body[campo] === 'string' ? body[campo].trim() : body[campo];
    const resultado = validarCampo(campo, valor, reglas, parcial);
    if (resultado.error) errores.push(resultado.error);
    else if (resultado.incluir) datos[campo] = resultado.valor;
  }

  if (errores.length > 0) throw new HttpError(400, 'Datos inválidos', errores);
  return datos;
}

/** Valida un campo: { error } o { incluir, valor }. Un campo vacío se guarda como null. */
function validarCampo(campo, valor, reglas, parcial) {
  if (valor === undefined) {
    return reglas.requerido && !parcial ? { error: `${campo} es obligatorio` } : { incluir: false };
  }
  if (valor === null || valor === '') {
    return reglas.requerido ? { error: `${campo} es obligatorio` } : { incluir: true, valor: null };
  }
  const validador = Object.hasOwn(VALIDADORES, reglas.tipo) ? VALIDADORES[reglas.tipo] : null;
  if (!validador) return { error: `${campo}: tipo de validación desconocido` };
  const error = validador(campo, valor, reglas);
  return error ? { error } : { incluir: true, valor: normalizar(valor, reglas.tipo) };
}

function normalizar(valor, tipo) {
  if (tipo === 'numero' || tipo === 'entero') return Number(valor);
  if (tipo === 'booleano') return valor === true || valor === 'true';
  return String(valor);
}

/**
 * Formato básico de correo: algo@dominio.ext, sin espacios.
 * Se valida sin expresión regular para evitar retrocesos costosos (ReDoS) con textos largos.
 */
function esCorreo(texto) {
  if (/\s/.test(texto)) return false;
  const partes = texto.split('@');
  if (partes.length !== 2 || partes[0] === '') return false;
  const dominio = partes[1];
  const punto = dominio.lastIndexOf('.');
  return punto > 0 && punto < dominio.length - 1;
}

function validarTexto(campo, valor, reglas) {
  if (typeof valor !== 'string' && typeof valor !== 'number') return `${campo} debe ser texto`;
  const texto = String(valor);
  if (reglas.max && texto.length > reglas.max) return `${campo} admite máximo ${reglas.max} caracteres`;
  if (reglas.minLargo && texto.length < reglas.minLargo) return `${campo} debe tener al menos ${reglas.minLargo} caracteres`;
  if (reglas.valores && !reglas.valores.includes(texto)) return `${campo} debe ser uno de: ${reglas.valores.join(', ')}`;
  return null;
}

function validarRango(campo, n, reglas) {
  if (reglas.min !== undefined && n < reglas.min) return `${campo} debe ser mayor o igual a ${reglas.min}`;
  if (reglas.maxValor !== undefined && n > reglas.maxValor) return `${campo} debe ser menor o igual a ${reglas.maxValor}`;
  return null;
}

/** Fechas AAAA-MM-DD reales (descarta 2026-02-30, que Date "corre" al mes siguiente) */
function esFecha(valor) {
  if (typeof valor !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(valor)) return false;
  const fecha = new Date(`${valor}T00:00:00Z`);
  return !Number.isNaN(fecha.getTime()) && fecha.toISOString().startsWith(valor);
}

/** Un validador por tipo: devuelve el mensaje de error o null si el valor es válido. */
const VALIDADORES = {
  texto: validarTexto,
  correo: (campo, valor, reglas) => validarTexto(campo, valor, reglas)
    ?? (esCorreo(String(valor)) ? null : `${campo} no tiene un formato de correo válido`),
  numero: (campo, valor, reglas) => {
    const n = Number(valor);
    if (typeof valor === 'boolean' || !Number.isFinite(n)) return `${campo} debe ser un número`;
    return validarRango(campo, n, reglas);
  },
  entero: (campo, valor, reglas) => {
    const n = Number(valor);
    if (typeof valor === 'boolean' || !Number.isInteger(n) || n <= 0) return `${campo} debe ser un entero positivo`;
    return validarRango(campo, n, reglas);
  },
  fecha: (campo, valor) => (esFecha(valor) ? null : `${campo} debe ser una fecha válida con formato AAAA-MM-DD`),
  booleano: (campo, valor) => ([true, false, 'true', 'false'].includes(valor) ? null : `${campo} debe ser true o false`),
};

/** Convierte un parámetro de ruta (/:id) a entero positivo o responde 400. */
function parsearId(valor, nombre = 'id') {
  const n = Number(valor);
  if (!Number.isInteger(n) || n <= 0) throw new HttpError(400, `${nombre} debe ser un entero positivo`);
  return n;
}

/** ?incluir_inactivos=true en la URL */
function incluirInactivos(req) {
  return req.query.incluir_inactivos === 'true';
}

module.exports = { validar, parsearId, incluirInactivos };
