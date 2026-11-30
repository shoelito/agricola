const { pool, transaccion } = require('../db/pool');
const { insertarFila, actualizarFila } = require('../db/sql');
const { HttpError } = require('../utils/httpError');
const { validar, parsearId, incluirInactivos } = require('../utils/validar');
const { parsearCicloDias } = require('../utils/conversiones');

const esquema = {
  nombre_cultivo:       { tipo: 'texto', requerido: true, max: 100 },   // columna: nombre
  variedad:             { tipo: 'texto', max: 100 },
  requerimientos_suelo: { tipo: 'texto', max: 500 },                    // columna: descripcion
  ciclo_produccion:     { tipo: 'texto', max: 100 },                    // "120 días" -> ciclo_dias
  ciclo_dias:           { tipo: 'entero', maxValor: 32767 },
  // Dosis de fertilizante: "gramos_fertilizante g por cada m2_base m²" (columnas agregadas por migración)
  gramos_fertilizante:  { tipo: 'numero', min: 0.01, maxValor: 99999999 },
  m2_base:              { tipo: 'numero', min: 0.01, maxValor: 99999999 },
  activo:               { tipo: 'booleano' },
};

const SELECT = `
  SELECT id_cultivo, nombre AS nombre_cultivo, variedad, descripcion AS requerimientos_suelo,
         ciclo_dias, gramos_fertilizante, m2_base, activo
  FROM cultivo`;

function aApi(fila) {
  return { ...fila, ciclo_produccion: fila.ciclo_dias ? `${fila.ciclo_dias} días` : null };
}

async function buscar(id, db = pool) {
  const { rows } = await db.query(`${SELECT} WHERE id_cultivo = $1`, [id]);
  return rows[0] ? aApi(rows[0]) : null;
}

/** Rangos de suelo que necesita el cultivo (tabla requerimiento_cultivo, vigentes hoy). */
async function requerimientos(id) {
  const { rows } = await pool.query(
    `SELECT p.id_parametro AS id_nutriente, p.codigo, p.nombre AS parametro,
            r.valor_min, r.valor_max, u.simbolo AS unidad_medida, r.condicion_etapa, r.fuente_referencia
     FROM requerimiento_cultivo r
     JOIN parametro_suelo p ON p.id_parametro = r.id_parametro
     JOIN unidad_medida u   ON u.id_unidad = r.id_unidad
     WHERE r.id_cultivo = $1
       AND r.vigencia_desde <= CURRENT_DATE
       AND (r.vigencia_hasta IS NULL OR r.vigencia_hasta >= CURRENT_DATE)
     ORDER BY p.nombre, r.condicion_etapa`,
    [id],
  );
  return rows;
}

/** Campos de la API -> columnas de suelos.cultivo */
function aColumnas(datos) {
  const columnas = {};
  if ('nombre_cultivo' in datos) columnas.nombre = datos.nombre_cultivo;
  if ('variedad' in datos) columnas.variedad = datos.variedad;
  if ('requerimientos_suelo' in datos) columnas.descripcion = datos.requerimientos_suelo;
  if ('ciclo_dias' in datos) columnas.ciclo_dias = datos.ciclo_dias;
  else if ('ciclo_produccion' in datos) {
    columnas.ciclo_dias = datos.ciclo_produccion === null ? null : parsearCicloDias(datos.ciclo_produccion);
  }
  if ('gramos_fertilizante' in datos) columnas.gramos_fertilizante = datos.gramos_fertilizante;
  if ('m2_base' in datos) columnas.m2_base = datos.m2_base;
  if ('activo' in datos && datos.activo !== null) columnas.activo = datos.activo;
  return columnas;
}

/** La dosis se usa completa o no se usa: gramos y m² van juntos. */
function verificarDosis(cultivo) {
  if ((cultivo.gramos_fertilizante == null) !== (cultivo.m2_base == null)) {
    throw new HttpError(400, 'Datos inválidos', ['gramos_fertilizante y m2_base deben indicarse juntos']);
  }
}

// Nombre + variedad es único en la BD (índice ux_cultivo_nombre_variedad), incluso entre
// cultivos dados de baja. Si se repite, la BD responde y se devuelve 409.

async function listar(req, res) {
  const where = incluirInactivos(req) ? '' : 'WHERE activo';
  const { rows } = await pool.query(`${SELECT} ${where} ORDER BY nombre, variedad NULLS FIRST`);
  res.json(rows.map(aApi));
}

async function obtener(req, res) {
  const id = parsearId(req.params.id);
  const cultivo = await buscar(id);
  if (!cultivo) throw new HttpError(404, 'Cultivo no encontrado');
  res.json({ ...cultivo, requerimientos: await requerimientos(id) });
}

async function crear(req, res) {
  const columnas = aColumnas(validar(req.body, esquema));
  verificarDosis(columnas);
  const cultivo = await transaccion(async (client) => {
    const { id_cultivo: id } = await insertarFila(client, 'cultivo', columnas, 'id_cultivo');
    return buscar(id, client);
  });
  res.status(201).json(cultivo);
}

async function actualizar(req, res) {
  const id = parsearId(req.params.id);
  const columnas = aColumnas(validar(req.body, esquema, { parcial: true }));
  if (Object.keys(columnas).length === 0) throw new HttpError(400, 'No se envió ningún campo para actualizar');

  const cultivo = await transaccion(async (client) => {
    const actual = await buscar(id, client);
    if (!actual) throw new HttpError(404, 'Cultivo no encontrado');
    verificarDosis({ gramos_fertilizante: actual.gramos_fertilizante, m2_base: actual.m2_base, ...columnas });
    await actualizarFila(client, 'cultivo', 'id_cultivo', id, columnas);
    return buscar(id, client);
  });
  res.json(cultivo);
}

/** DELETE: baja lógica (activo = false). Las recomendaciones que lo usan se conservan. */
async function eliminar(req, res) {
  const id = parsearId(req.params.id);
  await transaccion(async (client) => {
    if (!(await buscar(id, client))) throw new HttpError(404, 'Cultivo no encontrado');
    await client.query('UPDATE cultivo SET activo = false WHERE id_cultivo = $1 AND activo', [id]);
  });
  res.status(204).end();
}

module.exports = { listar, obtener, crear, actualizar, eliminar };
