const { HttpError } = require('../utils/httpError');
const { logger } = require('../utils/logger');

function rutaNoEncontrada(req, res) {
  res.status(404).json({ error: `Ruta no encontrada: ${req.method} ${req.originalUrl}` });
}

/** Mensajes para las restricciones CHECK de la base `suelos` que el usuario puede provocar. */
const MENSAJES_CHECK = {
  ck_productor_correo: 'El correo no tiene un formato válido',
  ck_productor_ident: 'La identificación debe tener al menos 5 caracteres',
  ck_parcela_area: 'El área debe ser mayor que 0',
  ck_parcela_coords: 'Latitud y longitud deben indicarse juntas',
  ck_analisis_lab: 'Si el origen de los datos es "laboratorio", indique id_laboratorio',
  ck_analisis_fechas: 'La fecha de recepción no puede ser posterior a la del análisis',
  ck_muestra_prof: 'profundidad_hasta debe ser mayor que profundidad_desde',
  ck_cultivo_dosis: 'gramos_fertilizante y m2_base deben ser mayores que 0 e indicarse juntos',
  ck_cultivo_ciclo: 'El ciclo de producción debe ser mayor que 0 días',
};

/**
 * Mensajes para los índices UNIQUE de la base. Ojo: incluyen registros dados de baja,
 * así que un productor o cultivo inactivo también "ocupa" su identificación o nombre.
 */
const MENSAJES_UNICOS = {
  ux_productor_identificacion: 'Ya existe un productor con esa identificación. Si está dado de baja, reactívelo con estado "activo"',
  ux_productor_correo: 'Ya existe un productor con ese correo',
  ux_cultivo_nombre_variedad: 'Ya existe un cultivo con ese nombre y variedad. Si está dado de baja, reactívelo con activo = true',
  ux_parcela_prod_nombre: 'El productor ya tiene una parcela con ese nombre',
  ux_muestra_parcela_codigo: 'La parcela ya tiene una muestra con ese código',
  parametro_suelo_codigo_key: 'Ya existe un nutriente con ese código',
};

/**
 * Cómo responder a cada código de error de PostgreSQL: (err, req) => [status, cuerpo].
 * Los P0001..SU004 los lanzan los triggers de la base (RAISE EXCEPTION ... USING ERRCODE);
 * sus mensajes ya están en español y explican la regla, así que se devuelven tal cual.
 */
const regla = (status) => (err) => [status, { error: err.message }];
const formatoInvalido = () => [400, { error: 'Un valor tiene un formato inválido o está fuera de rango' }];
const referencia = (err, req) => (req.method === 'DELETE'
  ? [409, { error: 'No se puede eliminar: hay registros que dependen de este', detalle: err.detail }]
  : [400, { error: 'Se hace referencia a un registro que no existe', detalle: err.detail }]);

const RESPUESTAS_POSTGRES = {
  P0001: regla(409), // borrado físico no permitido
  P0002: regla(400), // fechas inválidas (futuras, análisis antes del muestreo...)
  P0003: regla(409), // análisis validado o anulado: no se puede modificar
  P0005: regla(400), // unidad incompatible
  SU004: regla(400), // tipo de dato del parámetro
  23505: (err) => [409, { error: MENSAJES_UNICOS[err.constraint] ?? 'Ya existe un registro con ese valor', detalle: err.detail }],
  23001: referencia, // restrict_violation
  23503: referencia, // foreign_key_violation
  23502: (err) => [400, { error: `Falta un valor obligatorio: ${err.column}` }],
  23514: (err) => [400, { error: MENSAJES_CHECK[err.constraint] ?? 'Un valor no cumple las restricciones permitidas', detalle: err.constraint }],
  '22P02': formatoInvalido,
  22003: formatoInvalido,
  22007: formatoInvalido,
  22008: formatoInvalido,
};

/** Errores de infraestructura: se registran completos (con stack) para poder diagnosticarlos. */
const ERRORES_INTERNOS = {
  42703: [500, 'La base de datos no tiene la estructura esperada. Ejecute: npm run db:check'], // columna inexistente
  '42P01': [500, 'La base de datos no tiene la estructura esperada. Ejecute: npm run db:check'], // tabla inexistente
  ECONNREFUSED: [503, 'La base de datos no está disponible'],
  '28P01': [503, 'La base de datos no está disponible'], // contraseña incorrecta
  '3D000': [503, 'La base de datos no está disponible'], // base inexistente
};

// Express reconoce el manejador de errores porque recibe 4 parámetros.
// eslint-disable-next-line no-unused-vars
function manejadorErrores(err, req, res, next) {
  // El motivo queda en la línea de log de la petición (middlewares/registro.js)
  res.locals.errorRegistrado = err.message;

  if (err instanceof HttpError) {
    return res.status(err.status).json({ error: err.message, ...(err.detalles && { detalles: err.detalles }) });
  }
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'El cuerpo de la petición no es un JSON válido' });
  }

  const respuesta = Object.hasOwn(RESPUESTAS_POSTGRES, err.code) && RESPUESTAS_POSTGRES[err.code];
  if (respuesta) {
    const [status, cuerpo] = respuesta(err, req);
    return res.status(status).json(cuerpo);
  }

  // Error inesperado: se registra con stack y se devuelve el id para buscarlo en los logs
  const [status, mensaje] = (Object.hasOwn(ERRORES_INTERNOS, err.code) && ERRORES_INTERNOS[err.code])
    || [500, 'Error interno del servidor'];
  logger.error(`${mensaje}: ${err.message}`, { id_peticion: req.id, codigo: err.code, stack: err.stack });
  return res.status(status).json({ error: mensaje, id_peticion: req.id });
}

module.exports = { rutaNoEncontrada, manejadorErrores };
