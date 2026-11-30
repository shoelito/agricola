/**
 * Consultas a los catálogos de la base (unidades y parámetros) que usan varios controladores.
 */

/**
 * Parámetros que la API expone como campos propios del análisis
 * (ph, materia_organica, humedad, textura). El resto de parametro_suelo
 * son los "nutrientes" que van en la lista `detalles`.
 */
const PARAMETROS_BASE = {
  ph: 'PH',
  materia_organica: 'MO',
  humedad: 'HUMEDAD',
  textura: 'TEXTURA',
};
const CODIGOS_BASE = Object.values(PARAMETROS_BASE);

/** id de una unidad por su símbolo ('m2', 'cm', 'kg/ha'...). Si falta, es un problema de la BD. */
async function idUnidad(db, simbolo) {
  const { rows } = await db.query('SELECT id_unidad FROM unidad_medida WHERE simbolo = $1', [simbolo]);
  if (rows.length === 0) throw new Error(`Falta la unidad "${simbolo}" en la tabla unidad_medida`);
  return rows[0].id_unidad;
}

const SELECT_PARAMETRO = `
  SELECT id_parametro, codigo, nombre, tipo_dato, id_unidad_predeterminada, activo
  FROM parametro_suelo`;

/** { PH: {...}, MO: {...} } */
async function parametrosBase(db) {
  const { rows } = await db.query(`${SELECT_PARAMETRO} WHERE codigo = ANY($1)`, [CODIGOS_BASE]);
  const porCodigo = Object.fromEntries(rows.map((p) => [p.codigo, p]));
  const faltantes = CODIGOS_BASE.filter((codigo) => !porCodigo[codigo]);
  if (faltantes.length) throw new Error(`Faltan parámetros base en parametro_suelo: ${faltantes.join(', ')}`);
  return porCodigo;
}

/** Map id_parametro -> parámetro, solo de los ids pedidos */
async function parametrosPorId(db, ids) {
  const { rows } = await db.query(`${SELECT_PARAMETRO} WHERE id_parametro = ANY($1)`, [ids]);
  return new Map(rows.map((p) => [p.id_parametro, p]));
}

module.exports = { PARAMETROS_BASE, CODIGOS_BASE, idUnidad, parametrosBase, parametrosPorId };
