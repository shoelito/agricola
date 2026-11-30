/**
 * Conversiones entre el formato de la API y el formato de la base de datos `suelos`.
 */
const { HttpError } = require('./httpError');

/** "10.3236, -84.4271" -> { latitud: 10.3236, longitud: -84.4271 } */
function parsearCoordenadas(texto) {
  const partes = String(texto).trim().split(/[\s,;]+/).filter(Boolean);
  const [latitud, longitud] = partes.map(Number);
  if (partes.length !== 2 || !Number.isFinite(latitud) || !Number.isFinite(longitud)) {
    throw new HttpError(400, 'Datos inválidos', ['coordenadas_gps debe tener el formato "latitud, longitud" (ej: 10.3236, -84.4271)']);
  }
  validarRangoCoordenadas(latitud, longitud);
  return { latitud, longitud };
}

function validarRangoCoordenadas(latitud, longitud) {
  const errores = [];
  if (latitud < -90 || latitud > 90) errores.push('la latitud debe estar entre -90 y 90');
  if (longitud < -180 || longitud > 180) errores.push('la longitud debe estar entre -180 y 180');
  if (errores.length) throw new HttpError(400, 'Datos inválidos', errores);
}

function formatearCoordenadas(latitud, longitud) {
  return latitud == null || longitud == null ? null : `${latitud}, ${longitud}`;
}

/** Área guardada en la unidad de la parcela ('ha' o 'm2') -> m² */
function areaEnM2(area, simboloUnidad) {
  if (area == null) return null;
  return simboloUnidad === 'ha' ? redondear(area * 10000, 4) : area;
}

/** "120 días" | "120" | 120 -> 120 */
function parsearCicloDias(valor) {
  const coincidencia = String(valor).match(/\d+/);
  const dias = coincidencia ? Number(coincidencia[0]) : NaN;
  if (!Number.isInteger(dias) || dias <= 0 || dias > 32767) {
    throw new HttpError(400, 'Datos inválidos', ['ciclo_produccion debe indicar la cantidad de días (ej: 120 días)']);
  }
  return dias;
}

const TIPOS_RECOMENDACION = ['fertilizacion', 'enmienda', 'manejo', 'cultivo', 'otra'];

function quitarTildes(texto) {
  return String(texto).normalize('NFD').replace(/[̀-ͯ]/g, '');
}

/** "Fertilización" -> "fertilizacion" (valores permitidos por la BD) */
function normalizarTipoRecomendacion(texto) {
  const tipo = quitarTildes(texto).trim().toLowerCase();
  if (!TIPOS_RECOMENDACION.includes(tipo)) {
    throw new HttpError(400, 'Datos inválidos', [`tipo_recomendacion debe ser uno de: ${TIPOS_RECOMENDACION.join(', ')}`]);
  }
  return tipo;
}

/** "Fósforo (P)" -> "FOSFORO_P" (código único de parametro_suelo) */
function generarCodigo(nombre) {
  // Partir por cualquier carácter no alfanumérico y unir con "_" (sin "_" al inicio ni al final)
  const partes = quitarTildes(nombre).toUpperCase().split(/[^A-Z0-9]/).filter(Boolean);
  return partes.join('_').slice(0, 26) || 'PARAMETRO';
}

/** "12,5" -> 12.5 ; devuelve null si no es un número decimal (no acepta "0x10", "Infinity"...) */
function parsearNumero(texto) {
  const limpio = String(texto).trim().replace(',', '.');
  if (limpio === '' || !/^[-+\d.eE]+$/.test(limpio)) return null; // solo caracteres de un número decimal
  const numero = Number(limpio);
  return Number.isFinite(numero) ? numero : null;
}

function redondear(numero, decimales = 2) {
  const factor = 10 ** decimales;
  return Math.round(numero * factor) / factor;
}

module.exports = {
  parsearCoordenadas,
  validarRangoCoordenadas,
  formatearCoordenadas,
  areaEnM2,
  parsearCicloDias,
  TIPOS_RECOMENDACION,
  normalizarTipoRecomendacion,
  generarCodigo,
  parsearNumero,
  quitarTildes,
  redondear,
};
