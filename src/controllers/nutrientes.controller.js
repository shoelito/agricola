/**
 * "Nutrientes" de la API = parámetros de suelo (tabla parametro_suelo), excepto los
 * parámetros base (pH, materia orgánica, humedad y textura), que el análisis
 * maneja como campos propios.
 */
const { pool, transaccion } = require('../db/pool');
const { CODIGOS_BASE } = require('../db/referencias');
const { actualizarFila, elegir } = require('../db/sql');
const { HttpError } = require('../utils/httpError');
const { validar, parsearId, incluirInactivos } = require('../utils/validar');
const { generarCodigo } = require('../utils/conversiones');

const CATEGORIAS = ['fisico', 'quimico', 'biologico'];
const TIPOS_DATO = ['numerico', 'texto'];

const esquema = {
  nombre:        { tipo: 'texto', requerido: true, max: 100 },
  unidad_medida: { tipo: 'texto', max: 20 },                       // símbolo de unidad_medida (GET /unidades)
  codigo:        { tipo: 'texto', max: 30 },                       // se genera del nombre si no se envía
  categoria:     { tipo: 'texto', valores: CATEGORIAS },           // por defecto: quimico
  tipo_dato:     { tipo: 'texto', valores: TIPOS_DATO },           // por defecto: numerico si tiene unidad
  descripcion:   { tipo: 'texto', max: 300 },
  activo:        { tipo: 'booleano' },
};

const SELECT = `
  SELECT p.id_parametro AS id_nutriente, p.nombre, u.simbolo AS unidad_medida, p.codigo,
         c.nombre AS categoria, p.tipo_dato, p.descripcion, p.activo
  FROM parametro_suelo p
  JOIN categoria_parametro c ON c.id_categoria = p.id_categoria
  LEFT JOIN unidad_medida u  ON u.id_unidad = p.id_unidad_predeterminada`;

async function buscar(id, db = pool) {
  const { rows } = await db.query(`${SELECT} WHERE p.id_parametro = $1`, [id]);
  return rows[0] ?? null;
}

async function buscarEditable(db, id) {
  const nutriente = await buscar(id, db);
  if (!nutriente) throw new HttpError(404, 'Nutriente no encontrado');
  if (CODIGOS_BASE.includes(nutriente.codigo)) {
    throw new HttpError(409, `"${nutriente.nombre}" es un parámetro base del análisis y no se puede modificar aquí`);
  }
  return nutriente;
}

async function idUnidadPorSimbolo(db, simbolo) {
  const { rows } = await db.query(
    'SELECT id_unidad FROM unidad_medida WHERE lower(simbolo) = lower($1) AND activo',
    [simbolo],
  );
  if (rows.length > 0) return rows[0].id_unidad;
  const { rows: validas } = await db.query('SELECT simbolo FROM unidad_medida WHERE activo ORDER BY simbolo');
  throw new HttpError(400, 'Datos inválidos', [
    `unidad_medida "${simbolo}" no existe. Use una de: ${validas.map((u) => u.simbolo).join(', ')}`,
  ]);
}

async function idCategoria(db, nombre) {
  const { rows } = await db.query('SELECT id_categoria FROM categoria_parametro WHERE nombre = $1', [nombre]);
  return rows[0].id_categoria;
}

/** Código único: si ya existe, agrega _2, _3... */
async function codigoDisponible(db, nombre) {
  const base = generarCodigo(nombre);
  for (let n = 1; ; n++) {
    const codigo = n === 1 ? base : `${base}_${n}`;
    const { rowCount } = await db.query('SELECT 1 FROM parametro_suelo WHERE codigo = $1', [codigo]);
    if (rowCount === 0) return codigo;
  }
}

async function verificarNombre(db, nombre, idExcluir = null) {
  const { rowCount } = await db.query(
    'SELECT 1 FROM parametro_suelo WHERE lower(nombre) = lower($1) AND activo AND id_parametro IS DISTINCT FROM $2',
    [nombre, idExcluir],
  );
  if (rowCount > 0) throw new HttpError(409, 'Ya existe un nutriente activo con ese nombre');
}

function verificarUnidadSegunTipo(tipoDato, idUnidad) {
  if (tipoDato === 'numerico' && idUnidad == null) {
    throw new HttpError(400, 'Datos inválidos', ['un nutriente numérico necesita unidad_medida']);
  }
}

async function listar(req, res) {
  const { rows } = await pool.query(
    `${SELECT}
     WHERE p.codigo <> ALL($1) AND ($2 OR p.activo)
     ORDER BY c.id_categoria, p.nombre`,
    [CODIGOS_BASE, incluirInactivos(req)],
  );
  res.json(rows);
}

async function obtener(req, res) {
  const nutriente = await buscar(parsearId(req.params.id));
  if (!nutriente) throw new HttpError(404, 'Nutriente no encontrado');
  res.json(nutriente);
}

async function crear(req, res) {
  const datos = validar(req.body, esquema);
  const nutriente = await transaccion(async (client) => {
    await verificarNombre(client, datos.nombre);
    const idUnidad = datos.unidad_medida ? await idUnidadPorSimbolo(client, datos.unidad_medida) : null;
    const tipoDato = datos.tipo_dato ?? (idUnidad ? 'numerico' : 'texto');
    verificarUnidadSegunTipo(tipoDato, idUnidad);

    const { rows } = await client.query(
      `INSERT INTO parametro_suelo (id_categoria, codigo, nombre, descripcion, id_unidad_predeterminada, tipo_dato, activo)
       VALUES ($1, $2, $3, $4, $5, $6, COALESCE($7, true))
       RETURNING id_parametro`,
      [
        await idCategoria(client, datos.categoria ?? 'quimico'),
        datos.codigo ? datos.codigo.toUpperCase() : await codigoDisponible(client, datos.nombre),
        datos.nombre,
        datos.descripcion ?? null,
        idUnidad,
        tipoDato,
        datos.activo ?? null,
      ],
    );
    return buscar(rows[0].id_parametro, client);
  });
  res.status(201).json(nutriente);
}

async function actualizar(req, res) {
  const id = parsearId(req.params.id);
  const datos = validar(req.body, esquema, { parcial: true });
  if (Object.keys(datos).length === 0) throw new HttpError(400, 'No se envió ningún campo para actualizar');

  const nutriente = await transaccion(async (client) => {
    const actual = await buscarEditable(client, id);
    if ('nombre' in datos) await verificarNombre(client, datos.nombre, id);

    const columnas = elegir(datos, { nombre: 'nombre', descripcion: 'descripcion' });
    if (datos.codigo) columnas.codigo = datos.codigo.toUpperCase();
    if (datos.categoria) columnas.id_categoria = await idCategoria(client, datos.categoria);
    if (datos.activo != null) columnas.activo = datos.activo;
    Object.assign(columnas, await cambiosDeUnidadYTipo(client, id, datos, actual));

    await actualizarFila(client, 'parametro_suelo', 'id_parametro', id, columnas);
    return buscar(id, client);
  });
  res.json(nutriente);
}

/**
 * Columnas a cambiar si se modifica la unidad o el tipo de dato.
 * No se permite si el nutriente ya tiene resultados: quedarían inconsistentes.
 */
async function cambiosDeUnidadYTipo(db, id, datos, actual) {
  const cambiaUnidad = 'unidad_medida' in datos
    && (datos.unidad_medida ?? '').toLowerCase() !== (actual.unidad_medida ?? '').toLowerCase();
  const cambiaTipo = Boolean(datos.tipo_dato) && datos.tipo_dato !== actual.tipo_dato;
  if (!cambiaUnidad && !cambiaTipo) return {};

  const { rowCount } = await db.query('SELECT 1 FROM resultado_analisis WHERE id_parametro = $1 LIMIT 1', [id]);
  if (rowCount > 0) {
    throw new HttpError(409, 'No se puede cambiar la unidad ni el tipo de un nutriente que ya tiene resultados registrados');
  }
  const idUnidad = datos.unidad_medida ? await idUnidadPorSimbolo(db, datos.unidad_medida) : null;
  const tipoDato = cambiaTipo ? datos.tipo_dato : actual.tipo_dato;
  verificarUnidadSegunTipo(tipoDato, cambiaUnidad ? idUnidad : actual.unidad_medida);

  const cambios = {};
  if (cambiaUnidad) cambios.id_unidad_predeterminada = idUnidad;
  if (cambiaTipo) cambios.tipo_dato = tipoDato;
  return cambios;
}

/** DELETE: baja lógica (activo = false). Los resultados ya registrados se conservan. */
async function eliminar(req, res) {
  const id = parsearId(req.params.id);
  await transaccion(async (client) => {
    await buscarEditable(client, id);
    await client.query('UPDATE parametro_suelo SET activo = false WHERE id_parametro = $1 AND activo', [id]);
  });
  res.status(204).end();
}

/** GET /unidades — unidades válidas para unidad_medida */
async function listarUnidades(req, res) {
  const { rows } = await pool.query(
    `SELECT id_unidad, simbolo, nombre, magnitud FROM unidad_medida
     WHERE activo AND ($1::text IS NULL OR magnitud = $1)
     ORDER BY magnitud, simbolo`,
    [req.query.magnitud ?? null],
  );
  res.json(rows);
}

module.exports = { listar, obtener, crear, actualizar, eliminar, listarUnidades };
