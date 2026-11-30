const { pool, transaccion } = require('../db/pool');
const { insertarFila, actualizarFila, elegir } = require('../db/sql');
const { HttpError } = require('../utils/httpError');
const { validar, parsearId, incluirInactivos } = require('../utils/validar');

const esquema = {
  nombre:         { tipo: 'texto', requerido: true, max: 80 },
  apellido:       { tipo: 'texto', requerido: true, max: 100 },   // columna: apellidos
  identificacion: { tipo: 'texto', requerido: true, minLargo: 5, max: 30 },
  telefono:       { tipo: 'texto', max: 25 },
  correo:         { tipo: 'correo', max: 150 },
  direccion:      { tipo: 'texto', max: 250 },
  estado:         { tipo: 'texto', valores: ['activo', 'inactivo'] },
};

/** Campo de la API -> columna de suelos.productor */
const COLUMNAS = {
  nombre: 'nombre', apellido: 'apellidos', identificacion: 'identificacion',
  telefono: 'telefono', correo: 'correo', direccion: 'direccion', estado: 'estado',
};

const SELECT = `
  SELECT id_productor, nombre, apellidos AS apellido, identificacion,
         telefono, correo, direccion, estado
  FROM productor`;

async function buscar(id, db = pool) {
  const { rows } = await db.query(`${SELECT} WHERE id_productor = $1`, [id]);
  return rows[0] ?? null;
}

// La identificación y el correo son únicos en la BD (índices ux_productor_*), incluso
// entre productores dados de baja. Si se repiten, la BD responde y se devuelve 409.

async function listar(req, res) {
  const where = incluirInactivos(req) ? '' : "WHERE estado = 'activo'";
  const { rows } = await pool.query(`${SELECT} ${where} ORDER BY apellidos, nombre`);
  res.json(rows);
}

async function obtener(req, res) {
  const productor = await buscar(parsearId(req.params.id));
  if (!productor) throw new HttpError(404, 'Productor no encontrado');
  res.json(productor);
}

async function crear(req, res) {
  const datos = validar(req.body, esquema);
  const productor = await transaccion(async (client) => {
    const { id_productor: id } = await insertarFila(client, 'productor', elegir(datos, COLUMNAS), 'id_productor');
    return buscar(id, client);
  });
  res.status(201).json(productor);
}

/** Actualización parcial: solo se modifican los campos enviados. */
async function actualizar(req, res) {
  const id = parsearId(req.params.id);
  const datos = validar(req.body, esquema, { parcial: true });
  if (Object.keys(datos).length === 0) throw new HttpError(400, 'No se envió ningún campo para actualizar');

  const productor = await transaccion(async (client) => {
    if (!(await buscar(id, client))) throw new HttpError(404, 'Productor no encontrado');
    await actualizarFila(client, 'productor', 'id_productor', id, elegir(datos, COLUMNAS));
    return buscar(id, client);
  });
  res.json(productor);
}

/**
 * DELETE: la BD no permite borrar, así que se da de baja (estado = 'inactivo')
 * junto con sus parcelas. Los análisis se conservan como historial.
 */
async function eliminar(req, res) {
  const id = parsearId(req.params.id);
  await transaccion(async (client) => {
    if (!(await buscar(id, client))) throw new HttpError(404, 'Productor no encontrado');
    await client.query("UPDATE productor SET estado = 'inactivo' WHERE id_productor = $1 AND estado <> 'inactivo'", [id]);
    await client.query("UPDATE parcela SET estado = 'inactiva' WHERE id_productor = $1 AND estado <> 'inactiva'", [id]);
  });
  res.status(204).end();
}

module.exports = { listar, obtener, crear, actualizar, eliminar, buscar };
