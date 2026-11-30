const { pool, transaccion } = require('../db/pool');
const { idUnidad } = require('../db/referencias');
const { insertarFila, actualizarFila } = require('../db/sql');
const { HttpError } = require('../utils/httpError');
const { validar, parsearId, incluirInactivos } = require('../utils/validar');
const {
  parsearCoordenadas, validarRangoCoordenadas, formatearCoordenadas, areaEnM2,
} = require('../utils/conversiones');

const esquema = {
  nombre_parcela:  { tipo: 'texto', requerido: true, max: 100 },      // columna: nombre
  ubicacion:       { tipo: 'texto', max: 250 },                       // columna: ubicacion_textual
  area:            { tipo: 'numero', requerido: true, min: 0.0001, maxValor: 99999999 }, // m²
  coordenadas_gps: { tipo: 'texto', max: 255 },                       // "lat, lon" -> latitud / longitud
  latitud:         { tipo: 'numero', min: -90, maxValor: 90 },
  longitud:        { tipo: 'numero', min: -180, maxValor: 180 },
  id_productor:    { tipo: 'entero', requerido: true },
  estado:          { tipo: 'texto', valores: ['activa', 'inactiva'] },
};

const SELECT = `
  SELECT p.id_parcela, p.nombre AS nombre_parcela, p.ubicacion_textual AS ubicacion,
         p.area AS area_registrada, u.simbolo AS unidad_area,
         p.latitud, p.longitud, p.id_productor, p.estado
  FROM parcela p
  JOIN unidad_medida u ON u.id_unidad = p.id_unidad_area`;

/** Fila de la BD -> formato de la API (área siempre en m²) */
function aApi(fila) {
  return {
    id_parcela: fila.id_parcela,
    nombre_parcela: fila.nombre_parcela,
    ubicacion: fila.ubicacion,
    area: areaEnM2(fila.area_registrada, fila.unidad_area),
    area_registrada: fila.area_registrada,
    unidad_area: fila.unidad_area,
    coordenadas_gps: formatearCoordenadas(fila.latitud, fila.longitud),
    latitud: fila.latitud,
    longitud: fila.longitud,
    id_productor: fila.id_productor,
    estado: fila.estado,
  };
}

async function buscar(id, db = pool) {
  const { rows } = await db.query(`${SELECT} WHERE p.id_parcela = $1`, [id]);
  return rows[0] ? aApi(rows[0]) : null;
}

async function listarFiltradas({ idProductor = null, inactivas = false }) {
  const { rows } = await pool.query(
    `${SELECT}
     WHERE ($1::int IS NULL OR p.id_productor = $1)
       AND ($2 OR p.estado = 'activa')
     ORDER BY p.nombre`,
    [idProductor, inactivas],
  );
  return rows.map(aApi);
}

async function verificarProductorActivo(db, idProductor) {
  const { rows } = await db.query('SELECT estado FROM productor WHERE id_productor = $1', [idProductor]);
  if (rows.length === 0) throw new HttpError(400, 'El productor indicado no existe');
  if (rows[0].estado !== 'activo') throw new HttpError(400, 'El productor indicado está inactivo');
}

/**
 * Convierte los campos de la API a columnas de suelos.parcela.
 * Las coordenadas pueden venir como texto (coordenadas_gps) o como latitud/longitud.
 */
async function aColumnas(db, datos) {
  const columnas = {};
  if ('nombre_parcela' in datos) columnas.nombre = datos.nombre_parcela;
  if ('ubicacion' in datos) columnas.ubicacion_textual = datos.ubicacion;
  if ('id_productor' in datos) columnas.id_productor = datos.id_productor;
  if ('estado' in datos) columnas.estado = datos.estado;
  if ('area' in datos) {
    columnas.area = datos.area;
    columnas.id_unidad_area = await idUnidad(db, 'm2'); // la API siempre recibe m²
  }

  if ('coordenadas_gps' in datos) {
    const coordenadas = datos.coordenadas_gps === null
      ? { latitud: null, longitud: null }
      : parsearCoordenadas(datos.coordenadas_gps);
    Object.assign(columnas, coordenadas);
  } else if ('latitud' in datos || 'longitud' in datos) {
    if ((datos.latitud ?? null) === null !== ((datos.longitud ?? null) === null)) {
      throw new HttpError(400, 'Datos inválidos', ['latitud y longitud deben enviarse juntas']);
    }
    if (datos.latitud !== null) validarRangoCoordenadas(datos.latitud, datos.longitud);
    columnas.latitud = datos.latitud;
    columnas.longitud = datos.longitud;
  }
  return columnas;
}

async function listar(req, res) {
  const idProductor = req.query.id_productor === undefined ? null : parsearId(req.query.id_productor, 'id_productor');
  res.json(await listarFiltradas({ idProductor, inactivas: incluirInactivos(req) }));
}

/** GET /productores/:id/parcelas */
async function listarDeProductor(req, res) {
  const idProductor = parsearId(req.params.id);
  const { rowCount } = await pool.query('SELECT 1 FROM productor WHERE id_productor = $1', [idProductor]);
  if (rowCount === 0) throw new HttpError(404, 'Productor no encontrado');
  res.json(await listarFiltradas({ idProductor, inactivas: incluirInactivos(req) }));
}

async function obtener(req, res) {
  const parcela = await buscar(parsearId(req.params.id));
  if (!parcela) throw new HttpError(404, 'Parcela no encontrada');
  res.json(parcela);
}

async function crear(req, res) {
  const datos = validar(req.body, esquema);
  const parcela = await transaccion(async (client) => {
    await verificarProductorActivo(client, datos.id_productor);
    const { id_parcela: id } = await insertarFila(client, 'parcela', await aColumnas(client, datos), 'id_parcela');
    return buscar(id, client);
  });
  res.status(201).json(parcela);
}

/** Actualización parcial: solo se modifican los campos enviados. */
async function actualizar(req, res) {
  const id = parsearId(req.params.id);
  const datos = validar(req.body, esquema, { parcial: true });
  if (Object.keys(datos).length === 0) throw new HttpError(400, 'No se envió ningún campo para actualizar');

  const parcela = await transaccion(async (client) => {
    if (!(await buscar(id, client))) throw new HttpError(404, 'Parcela no encontrada');
    if (datos.id_productor) await verificarProductorActivo(client, datos.id_productor);
    await actualizarFila(client, 'parcela', 'id_parcela', id, await aColumnas(client, datos));
    return buscar(id, client);
  });
  res.json(parcela);
}

/** DELETE: la BD no permite borrar; la parcela pasa a estado 'inactiva' y conserva su historial. */
async function eliminar(req, res) {
  const id = parsearId(req.params.id);
  await transaccion(async (client) => {
    if (!(await buscar(id, client))) throw new HttpError(404, 'Parcela no encontrada');
    await client.query("UPDATE parcela SET estado = 'inactiva' WHERE id_parcela = $1 AND estado <> 'inactiva'", [id]);
  });
  res.status(204).end();
}

module.exports = { listar, listarDeProductor, obtener, crear, actualizar, eliminar, buscar };
