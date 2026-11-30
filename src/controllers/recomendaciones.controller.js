/**
 * Recomendaciones sobre el esquema `suelos`:
 *   recomendacion (texto, justificación, autor) + detalle_recomendacion (acción y dosis en kg/ha).
 * La cantidad total en gramos se calcula con la dosis y el área de la parcela.
 */
const { pool, transaccion, ID_USUARIO_APP } = require('../db/pool');
const { idUnidad } = require('../db/referencias');
const { HttpError } = require('../utils/httpError');
const { validar, parsearId, incluirInactivos } = require('../utils/validar');
const { areaEnM2, normalizarTipoRecomendacion } = require('../utils/conversiones');
const {
  calcularFertilizante, dosisKgPorHa, gramosDesdeDosis, generarDescripcion, generarJustificacion,
} = require('../services/recomendaciones.service');

const esquema = {
  id_cultivo:          { tipo: 'entero' },                       // opcional
  gramos_fertilizante: { tipo: 'numero', min: 0.01 },           // si no se envía, se usa la del cultivo
  m2_base:             { tipo: 'numero', min: 0.01 },           // si no se envía, se usa la del cultivo
  tipo_recomendacion:  { tipo: 'texto', max: 20 },               // por defecto: fertilizacion
  insumo_sugerido:     { tipo: 'texto', max: 150 },              // ej: "Fórmula 10-30-10"
  descripcion:         { tipo: 'texto' },                        // nota adicional opcional
};

const SELECT = `
  SELECT r.id_recomendacion, r.id_analisis, r.id_cultivo, c.nombre AS nombre_cultivo,
         r.tipo AS tipo_recomendacion, r.descripcion, r.justificacion, r.fecha, r.estado,
         p.area AS area_registrada, ua.simbolo AS unidad_area,
         COALESCE(
           json_agg(
             json_build_object(
               'id_detalle_recomendacion', d.id_detalle_recomendacion,
               'accion',          d.accion,
               'insumo_sugerido', d.insumo_sugerido,
               'dosis',           d.dosis,
               'unidad_dosis',    ud.simbolo,
               'frecuencia',      d.frecuencia,
               'observaciones',   d.observaciones
             ) ORDER BY d.id_detalle_recomendacion
           ) FILTER (WHERE d.id_detalle_recomendacion IS NOT NULL),
           '[]'
         ) AS detalles
  FROM recomendacion r
  JOIN analisis_suelo a  ON a.id_analisis = r.id_analisis
  JOIN muestra_suelo m   ON m.id_muestra = a.id_muestra
  JOIN parcela p         ON p.id_parcela = m.id_parcela
  JOIN unidad_medida ua  ON ua.id_unidad = p.id_unidad_area
  LEFT JOIN cultivo c    ON c.id_cultivo = r.id_cultivo
  LEFT JOIN detalle_recomendacion d ON d.id_recomendacion = r.id_recomendacion
  LEFT JOIN unidad_medida ud        ON ud.id_unidad = d.id_unidad_dosis`;

const GROUP_BY = 'GROUP BY r.id_recomendacion, c.nombre, p.area, ua.simbolo';

/** Fila de la BD -> formato de la API (con la cantidad total en gramos) */
function aApi({ area_registrada, unidad_area, ...fila }) {
  const dosis = fila.detalles.filter((d) => d.unidad_dosis === 'kg/ha' && d.dosis != null);
  const dosisKgHa = dosis.length ? dosis.reduce((total, d) => total + d.dosis, 0) : null;
  return {
    ...fila,
    dosis_kg_ha: dosisKgHa,
    cantidad_fertilizante_g: gramosDesdeDosis({ areaM2: areaEnM2(area_registrada, unidad_area), dosisKgHa }),
  };
}

async function buscar(id, db = pool) {
  const { rows } = await db.query(`${SELECT} WHERE r.id_recomendacion = $1 ${GROUP_BY}`, [id]);
  return rows[0] ? aApi(rows[0]) : null;
}

/** También lo usa GET /analisis/:id */
async function listarDeAnalisis(idAnalisis, inactivas = false) {
  const { rows } = await pool.query(
    `${SELECT}
     WHERE r.id_analisis = $1 AND ($2 OR r.estado <> 'anulada')
     ${GROUP_BY}
     ORDER BY r.fecha DESC, r.id_recomendacion DESC`,
    [idAnalisis, inactivas],
  );
  return rows.map(aApi);
}

/**
 * POST /analisis/:id/recomendaciones
 *
 * Calcula la cantidad de fertilizante según el área de la parcela del análisis
 * y la guarda como recomendación emitida. La dosis se toma, en este orden:
 *   1. de gramos_fertilizante / m2_base enviados en el cuerpo, o
 *   2. de la dosis configurada en el cultivo (id_cultivo).
 */
/** Análisis con el nombre y el área de su parcela. 404 si no existe, 409 si está anulado. */
async function cargarAnalisis(db, idAnalisis) {
  const { rows: [analisis] } = await db.query(
    `SELECT a.estado, p.nombre AS nombre_parcela, p.area, u.simbolo AS unidad_area
     FROM analisis_suelo a
     JOIN muestra_suelo m ON m.id_muestra = a.id_muestra
     JOIN parcela p       ON p.id_parcela = m.id_parcela
     JOIN unidad_medida u ON u.id_unidad = p.id_unidad_area
     WHERE a.id_analisis = $1`,
    [idAnalisis],
  );
  if (!analisis) throw new HttpError(404, 'Análisis no encontrado');
  if (analisis.estado === 'anulado') throw new HttpError(409, 'El análisis está anulado: no se le pueden agregar recomendaciones');
  return analisis;
}

/** Cultivo activo indicado en la petición, o null si no se indicó. */
async function cargarCultivo(db, idCultivo) {
  if (!idCultivo) return null;
  const { rows: [cultivo] } = await db.query(
    'SELECT id_cultivo, nombre, activo, gramos_fertilizante, m2_base FROM cultivo WHERE id_cultivo = $1',
    [idCultivo],
  );
  if (!cultivo) throw new HttpError(404, 'Cultivo no encontrado');
  if (!cultivo.activo) throw new HttpError(400, 'El cultivo está inactivo');
  return cultivo;
}

/** Dosis a usar: la enviada en la petición o, si no, la configurada en el cultivo. */
function resolverDosis(datos, cultivo) {
  const gramos = datos.gramos_fertilizante ?? cultivo?.gramos_fertilizante;
  const m2Base = datos.m2_base ?? cultivo?.m2_base;
  if (gramos == null || m2Base == null) {
    throw new HttpError(
      400,
      'No hay dosis para calcular: envíe gramos_fertilizante y m2_base, o un id_cultivo que tenga la dosis configurada',
    );
  }
  const delCultivo = Boolean(cultivo) && datos.gramos_fertilizante == null && datos.m2_base == null;
  return { gramos, m2Base, delCultivo };
}

async function generar(req, res) {
  const idAnalisis = parsearId(req.params.id);
  const datos = validar(req.body ?? {}, esquema);
  const tipo = normalizarTipoRecomendacion(datos.tipo_recomendacion ?? 'fertilizacion');

  const recomendacion = await transaccion(async (client) => {
    const analisis = await cargarAnalisis(client, idAnalisis);
    const cultivo = await cargarCultivo(client, datos.id_cultivo);
    const { gramos, m2Base, delCultivo } = resolverDosis(datos, cultivo);

    const area = areaEnM2(analisis.area, analisis.unidad_area);
    const cantidad = calcularFertilizante({ area, gramos, m2Base });
    const dosisKgHa = dosisKgPorHa({ gramos, m2Base });
    const usaDosisDelCultivo = delCultivo;

    let descripcion = generarDescripcion({
      cantidad, area, gramos, m2Base, nombreParcela: analisis.nombre_parcela, nombreCultivo: cultivo?.nombre,
    });
    if (datos.descripcion) descripcion += `\nNota: ${datos.descripcion}`;

    const { rows: [nueva] } = await client.query(
      `INSERT INTO recomendacion (id_analisis, id_cultivo, id_usuario_autor, tipo, descripcion, justificacion, estado)
       VALUES ($1, $2, $3, $4, $5, $6, 'emitida')
       RETURNING id_recomendacion`,
      [
        idAnalisis,
        cultivo ? cultivo.id_cultivo : null,
        ID_USUARIO_APP,
        tipo,
        descripcion,
        generarJustificacion({ area, gramos, m2Base, dosisKgHa, nombreCultivo: usaDosisDelCultivo ? cultivo.nombre : null }),
      ],
    );

    await client.query(
      `INSERT INTO detalle_recomendacion (id_recomendacion, accion, insumo_sugerido, dosis, id_unidad_dosis, observaciones)
       VALUES ($1, $2, $3, $4, $5, $6)`,
      [
        nueva.id_recomendacion,
        'Aplicar fertilizante en toda la parcela',
        datos.insumo_sugerido ?? null,
        dosisKgHa,
        await idUnidad(client, 'kg/ha'),
        `Cantidad total: ${cantidad} g para ${area} m²`,
      ],
    );

    return buscar(nueva.id_recomendacion, client);
  });

  res.status(201).json(recomendacion);
}

/** GET /analisis/:id/recomendaciones (sin anuladas) */
async function listarPorAnalisis(req, res) {
  const idAnalisis = parsearId(req.params.id);
  const { rowCount } = await pool.query('SELECT 1 FROM analisis_suelo WHERE id_analisis = $1', [idAnalisis]);
  if (rowCount === 0) throw new HttpError(404, 'Análisis no encontrado');
  res.json(await listarDeAnalisis(idAnalisis, incluirInactivos(req)));
}

/** GET /recomendaciones/:id */
async function obtener(req, res) {
  const recomendacion = await buscar(parsearId(req.params.id));
  if (!recomendacion) throw new HttpError(404, 'Recomendación no encontrada');
  res.json(recomendacion);
}

/** DELETE /recomendaciones/:id — la BD no permite borrar: queda 'anulada'. */
async function eliminar(req, res) {
  const id = parsearId(req.params.id);
  await transaccion(async (client) => {
    const { rowCount } = await client.query('SELECT 1 FROM recomendacion WHERE id_recomendacion = $1', [id]);
    if (rowCount === 0) throw new HttpError(404, 'Recomendación no encontrada');
    await client.query("UPDATE recomendacion SET estado = 'anulada' WHERE id_recomendacion = $1 AND estado <> 'anulada'", [id]);
  });
  res.status(204).end();
}

module.exports = { generar, listarPorAnalisis, listarDeAnalisis, obtener, eliminar };
