/**
 * Análisis de suelo sobre el esquema `suelos`:
 *
 *   parcela -> muestra_suelo -> analisis_suelo -> resultado_analisis (un registro por parámetro)
 *
 * La API mantiene el formato sencillo del frontend: cada análisis trae ph, materia_organica,
 * humedad y textura como campos, y el resto de parámetros en `detalles`. La muestra se crea
 * automáticamente al registrar el análisis.
 *
 * Reglas que impone la base de datos:
 *   - No se borra nada: DELETE anula el análisis (estado = 'anulado').
 *   - Un análisis 'validado' o 'anulado' ya no se puede modificar.
 *   - La fecha del análisis no puede ser futura ni anterior a la del muestreo.
 */
const { pool, transaccion, ID_USUARIO_APP } = require('../db/pool');
const { PARAMETROS_BASE, CODIGOS_BASE, idUnidad, parametrosBase, parametrosPorId } = require('../db/referencias');
const { actualizarFila } = require('../db/sql');
const { HttpError } = require('../utils/httpError');
const { validar, parsearId, incluirInactivos } = require('../utils/validar');
const { parsearNumero } = require('../utils/conversiones');

const ESTADOS_EDITABLES = ['borrador', 'registrado', 'validado'];

const esquemaAnalisis = {
  fecha_analisis:    { tipo: 'fecha' },                            // por defecto: hoy
  ph:                { tipo: 'numero', min: 0, maxValor: 14 },
  materia_organica:  { tipo: 'numero', min: 0, maxValor: 100 },    // %
  humedad:           { tipo: 'numero', min: 0, maxValor: 100 },    // %
  textura:           { tipo: 'texto', max: 200 },
  observaciones:     { tipo: 'texto' },
  estado:            { tipo: 'texto', valores: ESTADOS_EDITABLES }, // por defecto: registrado
  origen_datos:      { tipo: 'texto', valores: ['manual', 'laboratorio', 'importado'] },
  id_laboratorio:    { tipo: 'entero' },
  id_tecnico:        { tipo: 'entero' },
  // Datos de la muestra de suelo
  fecha_muestreo:    { tipo: 'fecha' },                            // por defecto: la fecha del análisis
  codigo_muestra:    { tipo: 'texto', max: 40 },                   // por defecto: M-AAAAMMDD-001
  profundidad_desde: { tipo: 'numero', min: 0, maxValor: 99999 },  // cm, por defecto 0
  profundidad_hasta: { tipo: 'numero', min: 0.01, maxValor: 99999 }, // cm, por defecto 20
};

const esquemaDetalle = {
  id_nutriente: { tipo: 'entero', requerido: true },
  valor:        { tipo: 'texto', requerido: true, max: 200 },
};

/** Campos de la API que se guardan en analisis_suelo */
const CAMPOS_ANALISIS = ['fecha_analisis', 'observaciones', 'estado', 'origen_datos', 'id_laboratorio', 'id_tecnico'];
/** Columnas NOT NULL: si llegan vacías se ignoran en lugar de borrarlas */
const NO_NULOS = ['fecha_analisis', 'estado', 'origen_datos'];
/** Campos de la API que se guardan en muestra_suelo */
const CAMPOS_MUESTRA = ['fecha_muestreo', 'codigo_muestra', 'profundidad_desde', 'profundidad_hasta'];

// ---------------------------------------------------------------- Lectura

const SELECT_ANALISIS = `
  SELECT a.id_analisis, m.id_parcela, a.fecha_analisis, a.estado, a.origen_datos, a.observaciones,
         a.id_laboratorio, l.nombre AS laboratorio, a.id_tecnico,
         m.id_muestra, m.codigo_muestra, m.fecha_muestreo, m.profundidad_desde, m.profundidad_hasta,
         up.simbolo AS unidad_profundidad,
         COALESCE(
           json_agg(
             json_build_object(
               'id_detalle',        r.id_resultado,
               'id_nutriente',      p.id_parametro,
               'codigo',            p.codigo,
               'nutriente',         p.nombre,
               'categoria',         c.nombre,
               'valor',             COALESCE(r.valor_texto, trim_scale(r.valor_numerico)::text),
               'valor_numerico',    r.valor_numerico,
               'unidad_medida',     u.simbolo,
               'indicador_calidad', r.indicador_calidad
             ) ORDER BY c.id_categoria, p.nombre
           ) FILTER (WHERE r.id_resultado IS NOT NULL),
           '[]'
         ) AS resultados
  FROM analisis_suelo a
  JOIN muestra_suelo m       ON m.id_muestra = a.id_muestra
  JOIN unidad_medida up      ON up.id_unidad = m.id_unidad_profundidad
  LEFT JOIN laboratorio l    ON l.id_laboratorio = a.id_laboratorio
  LEFT JOIN resultado_analisis r ON r.id_analisis = a.id_analisis AND r.numero_replica = 1
  LEFT JOIN parametro_suelo p    ON p.id_parametro = r.id_parametro
  LEFT JOIN categoria_parametro c ON c.id_categoria = p.id_categoria
  LEFT JOIN unidad_medida u      ON u.id_unidad = r.id_unidad`;

const GROUP_BY = 'GROUP BY a.id_analisis, m.id_muestra, up.simbolo, l.nombre';

/** Fila de la BD -> formato de la API */
function aApi({ resultados, ...analisis }) {
  const porCodigo = Object.fromEntries(resultados.map((r) => [r.codigo, r]));
  return {
    ...analisis,
    ph: porCodigo[PARAMETROS_BASE.ph]?.valor_numerico ?? null,
    materia_organica: porCodigo[PARAMETROS_BASE.materia_organica]?.valor_numerico ?? null,
    humedad: porCodigo[PARAMETROS_BASE.humedad]?.valor_numerico ?? null,
    textura: porCodigo[PARAMETROS_BASE.textura]?.valor ?? null,
    detalles: resultados.filter((r) => !CODIGOS_BASE.includes(r.codigo)),
  };
}

async function buscar(id, db = pool) {
  const { rows } = await db.query(`${SELECT_ANALISIS} WHERE a.id_analisis = $1 ${GROUP_BY}`, [id]);
  return rows[0] ? aApi(rows[0]) : null;
}

// ---------------------------------------------------------------- Resultados

function validarDetalles(detalles) {
  if (!Array.isArray(detalles)) throw new HttpError(400, 'detalles debe ser una lista');
  const validados = detalles.map((detalle, i) => {
    try {
      return validar(detalle, esquemaDetalle);
    } catch (error) {
      if (error instanceof HttpError) throw new HttpError(400, `Detalle #${i + 1} inválido`, error.detalles ?? [error.message]);
      throw error;
    }
  });
  const ids = validados.map((d) => d.id_nutriente);
  if (new Set(ids).size !== ids.length) throw new HttpError(400, 'Un nutriente aparece más de una vez en detalles');
  return validados;
}

/** Convierte el valor recibido al formato de resultado_analisis según el tipo del parámetro. */
function aResultado(parametro, valor) {
  if (parametro.tipo_dato === 'texto') {
    return { valor_numerico: null, valor_texto: String(valor), id_unidad: null };
  }
  const numero = typeof valor === 'number' ? valor : parsearNumero(valor);
  if (numero === null) throw new HttpError(400, 'Datos inválidos', [`el valor de "${parametro.nombre}" debe ser numérico`]);
  return { valor_numerico: numero, valor_texto: null, id_unidad: parametro.id_unidad_predeterminada };
}

/**
 * Arma la lista de resultados a guardar: { parametro, valor } a partir de los campos base
 * (ph, materia_organica...) y de `detalles`. Un valor null significa "quitar".
 */
async function resultadosPedidos(db, datos, detalles) {
  const base = await parametrosBase(db);
  const pedidos = [];
  for (const [campo, codigo] of Object.entries(PARAMETROS_BASE)) {
    if (campo in datos) pedidos.push({ parametro: base[codigo], valor: datos[campo] });
  }

  if (detalles?.length) {
    const parametros = await parametrosPorId(db, detalles.map((d) => d.id_nutriente));
    for (const { id_nutriente, valor } of detalles) {
      const parametro = parametros.get(id_nutriente);
      if (!parametro) throw new HttpError(400, `El nutriente ${id_nutriente} no existe`);
      if (CODIGOS_BASE.includes(parametro.codigo)) {
        const campo = Object.keys(PARAMETROS_BASE).find((k) => PARAMETROS_BASE[k] === parametro.codigo);
        throw new HttpError(400, `"${parametro.nombre}" se envía en el campo ${campo}, no en detalles`);
      }
      if (!parametro.activo) throw new HttpError(400, `El nutriente "${parametro.nombre}" está inactivo`);
      pedidos.push({ parametro, valor });
    }
  }
  return pedidos;
}

/**
 * Guarda los resultados que cambiaron (réplica 1). Solo escribe lo que es distinto,
 * para no tocar registros sin necesidad (cada cambio queda auditado).
 * La BD no permite borrar resultados: quitar uno ya registrado responde 409.
 */
async function guardarResultados(db, idAnalisis, pedidos) {
  const { rows } = await db.query(
    'SELECT id_parametro, valor_numerico, valor_texto FROM resultado_analisis WHERE id_analisis = $1 AND numero_replica = 1',
    [idAnalisis],
  );
  const actuales = new Map(rows.map((r) => [r.id_parametro, r]));

  for (const { parametro, valor } of pedidos) {
    const actual = actuales.get(parametro.id_parametro);
    if (valor === null) {
      if (actual) {
        throw new HttpError(409, `No se puede quitar el resultado de "${parametro.nombre}": la base no permite borrar resultados. `
          + 'Corrija el valor, o anule el análisis y registre uno nuevo.');
      }
      continue;
    }
    const nuevo = aResultado(parametro, valor);
    if (!actual) {
      await db.query(
        `INSERT INTO resultado_analisis (id_analisis, id_parametro, numero_replica, valor_numerico, valor_texto, id_unidad)
         VALUES ($1, $2, 1, $3, $4, $5)`,
        [idAnalisis, parametro.id_parametro, nuevo.valor_numerico, nuevo.valor_texto, nuevo.id_unidad],
      );
    } else if (actual.valor_numerico !== nuevo.valor_numerico || actual.valor_texto !== nuevo.valor_texto) {
      await db.query(
        `UPDATE resultado_analisis SET valor_numerico = $3, valor_texto = $4, id_unidad = $5
         WHERE id_analisis = $1 AND id_parametro = $2 AND numero_replica = 1`,
        [idAnalisis, parametro.id_parametro, nuevo.valor_numerico, nuevo.valor_texto, nuevo.id_unidad],
      );
    }
  }
}

// ---------------------------------------------------------------- Muestra

/** M-20261130-001, M-20261130-002... (único por parcela) */
async function codigoMuestraDisponible(db, idParcela, fecha) {
  const prefijo = `M-${fecha.replaceAll('-', '')}-`;
  for (let n = 1; ; n++) {
    const codigo = prefijo + String(n).padStart(3, '0');
    const { rowCount } = await db.query(
      'SELECT 1 FROM muestra_suelo WHERE id_parcela = $1 AND codigo_muestra = $2',
      [idParcela, codigo],
    );
    if (rowCount === 0) return codigo;
  }
}

// ---------------------------------------------------------------- Endpoints

/** GET /parcelas/:id/analisis — historial, del más reciente al más antiguo (sin anulados). */
async function historialParcela(req, res) {
  const idParcela = parsearId(req.params.id);
  const { rowCount } = await pool.query('SELECT 1 FROM parcela WHERE id_parcela = $1', [idParcela]);
  if (rowCount === 0) throw new HttpError(404, 'Parcela no encontrada');

  const { rows } = await pool.query(
    `${SELECT_ANALISIS}
     WHERE m.id_parcela = $1 AND ($2 OR a.estado <> 'anulado')
     ${GROUP_BY}
     ORDER BY a.fecha_analisis DESC, a.id_analisis DESC`,
    [idParcela, incluirInactivos(req)],
  );
  res.json(rows.map(aApi));
}

/** POST /parcelas/:id/analisis — crea la muestra, el análisis y sus resultados. */
async function crear(req, res) {
  const idParcela = parsearId(req.params.id);
  const datos = validar(req.body, esquemaAnalisis);
  const detalles = validarDetalles(req.body.detalles ?? []);

  const analisis = await transaccion(async (client) => {
    const { rows: [parcela] } = await client.query(
      'SELECT estado FROM parcela WHERE id_parcela = $1 FOR UPDATE', // bloquea para generar el código sin choques
      [idParcela],
    );
    if (!parcela) throw new HttpError(404, 'Parcela no encontrada');
    if (parcela.estado !== 'activa') throw new HttpError(409, 'La parcela está inactiva');

    const pedidos = await resultadosPedidos(client, datos, detalles);
    const { rows: [{ hoy }] } = await client.query("SELECT to_char(CURRENT_DATE, 'YYYY-MM-DD') AS hoy");
    const fechaAnalisis = datos.fecha_analisis ?? hoy;
    const fechaMuestreo = datos.fecha_muestreo ?? fechaAnalisis;

    const { rows: [muestra] } = await client.query(
      `INSERT INTO muestra_suelo (id_parcela, codigo_muestra, fecha_muestreo, profundidad_desde, profundidad_hasta,
                                  id_unidad_profundidad, id_usuario_registra)
       VALUES ($1, $2, $3, $4, $5, $6, $7)
       RETURNING id_muestra`,
      [
        idParcela,
        datos.codigo_muestra ?? await codigoMuestraDisponible(client, idParcela, fechaMuestreo),
        fechaMuestreo,
        datos.profundidad_desde ?? 0,
        datos.profundidad_hasta ?? 20,
        await idUnidad(client, 'cm'),
        ID_USUARIO_APP,
      ],
    );

    const { rows: [nuevo] } = await client.query(
      `INSERT INTO analisis_suelo (id_muestra, fecha_analisis, estado, origen_datos, observaciones, id_laboratorio, id_tecnico)
       VALUES ($1, $2, $3, $4, $5, $6, $7)
       RETURNING id_analisis`,
      [
        muestra.id_muestra,
        fechaAnalisis,
        datos.estado ?? 'registrado',
        datos.origen_datos ?? (datos.id_laboratorio ? 'laboratorio' : 'manual'),
        datos.observaciones ?? null,
        datos.id_laboratorio ?? null,
        datos.id_tecnico ?? null,
      ],
    );

    // Al crear, los null simplemente no se registran
    await guardarResultados(client, nuevo.id_analisis, pedidos.filter((p) => p.valor !== null));
    return buscar(nuevo.id_analisis, client);
  });

  res.status(201).json(analisis);
}

/** GET /analisis/:id — análisis con resultados y recomendaciones vigentes. */
async function obtener(req, res) {
  const id = parsearId(req.params.id);
  const analisis = await buscar(id);
  if (!analisis) throw new HttpError(404, 'Análisis no encontrado');
  const { listarDeAnalisis } = require('./recomendaciones.controller');
  res.json({ ...analisis, recomendaciones: await listarDeAnalisis(id) });
}

/**
 * PUT /analisis/:id — actualización parcial.
 * `detalles` agrega o corrige nutrientes; los ya registrados no se pueden quitar.
 */
async function actualizar(req, res) {
  const id = parsearId(req.params.id);
  const datos = validar(req.body, esquemaAnalisis, { parcial: true });
  const detalles = req.body.detalles === undefined ? undefined : validarDetalles(req.body.detalles);
  if (Object.keys(datos).length === 0 && detalles === undefined) {
    throw new HttpError(400, 'No se envió ningún campo para actualizar');
  }

  const analisis = await transaccion(async (client) => {
    const { rows: [actual] } = await client.query(
      `SELECT a.estado, a.fecha_analisis, a.id_muestra, m.fecha_muestreo
       FROM analisis_suelo a JOIN muestra_suelo m ON m.id_muestra = a.id_muestra
       WHERE a.id_analisis = $1 FOR UPDATE OF a`,
      [id],
    );
    if (!actual) throw new HttpError(404, 'Análisis no encontrado');
    if (actual.estado === 'anulado') throw new HttpError(409, 'El análisis está anulado y no puede modificarse');

    // Si el muestreo tenía la misma fecha que el análisis (lo normal al registrarlo desde la API)
    // y solo se cambia la fecha del análisis, el muestreo la acompaña.
    if (datos.fecha_analisis && !('fecha_muestreo' in datos) && actual.fecha_muestreo === actual.fecha_analisis) {
      datos.fecha_muestreo = datos.fecha_analisis;
    }

    const pedidos = await resultadosPedidos(client, datos, detalles);
    if (detalles !== undefined) {
      // Lo que no venga en la lista y ya estaba registrado se intentaría "quitar"
      const enviados = new Set(detalles.map((d) => d.id_nutriente));
      const { rows: registrados } = await client.query(
        `SELECT r.id_parametro, p.nombre FROM resultado_analisis r
         JOIN parametro_suelo p ON p.id_parametro = r.id_parametro
         WHERE r.id_analisis = $1 AND r.numero_replica = 1 AND p.codigo <> ALL($2)`,
        [id, CODIGOS_BASE],
      );
      const quitados = registrados.filter((r) => !enviados.has(r.id_parametro));
      if (quitados.length > 0) {
        throw new HttpError(409, `No se pueden quitar resultados ya registrados (${quitados.map((q) => q.nombre).join(', ')}): `
          + 'la base no permite borrarlos. Corrija el valor, o anule el análisis y registre uno nuevo.');
      }
    }

    const conValor = (campos, admiteNulo) => Object.fromEntries(
      campos.filter((c) => c in datos && (datos[c] !== null || admiteNulo(c))).map((c) => [c, datos[c]]),
    );
    const actualizarMuestra = () => actualizarFila(client, 'muestra_suelo', 'id_muestra', actual.id_muestra,
      conValor(CAMPOS_MUESTRA, () => false));
    const actualizarAnalisis = () => actualizarFila(client, 'analisis_suelo', 'id_analisis', id,
      conValor(CAMPOS_ANALISIS, (c) => !NO_NULOS.includes(c)));

    // Los resultados van antes que el estado, por si el mismo PUT valida el análisis
    await guardarResultados(client, id, pedidos);
    // El orden importa por la regla "muestreo <= análisis": si el muestreo se adelanta, va primero
    if (datos.fecha_muestreo && datos.fecha_muestreo <= actual.fecha_muestreo) {
      await actualizarMuestra();
      await actualizarAnalisis();
    } else {
      await actualizarAnalisis();
      await actualizarMuestra();
    }
    return buscar(id, client);
  });

  res.json(analisis);
}

/** DELETE /analisis/:id — la BD no permite borrar: el análisis queda 'anulado'. */
async function eliminar(req, res) {
  const id = parsearId(req.params.id);
  await transaccion(async (client) => {
    const { rowCount } = await client.query('SELECT 1 FROM analisis_suelo WHERE id_analisis = $1', [id]);
    if (rowCount === 0) throw new HttpError(404, 'Análisis no encontrado');
    await client.query("UPDATE analisis_suelo SET estado = 'anulado' WHERE id_analisis = $1 AND estado <> 'anulado'", [id]);
  });
  res.status(204).end();
}

module.exports = { historialParcela, crear, obtener, actualizar, eliminar };
