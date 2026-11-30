/**
 * Ayudantes para armar INSERT y UPDATE parametrizados.
 * Los nombres de tabla y columna vienen siempre del código (nunca del cliente) y los
 * valores van como parámetros ($1, $2...), así que no hay riesgo de inyección SQL.
 */

function marcadores(cantidad, desde = 1) {
  return Array.from({ length: cantidad }, (_, i) => `$${i + desde}`);
}

/** INSERT INTO tabla (columnas) VALUES (...) RETURNING retorno */
async function insertarFila(db, tabla, columnas, retorno) {
  const nombres = Object.keys(columnas);
  const { rows } = await db.query(
    `INSERT INTO ${tabla} (${nombres.join(', ')}) VALUES (${marcadores(nombres.length).join(', ')}) RETURNING ${retorno}`,
    Object.values(columnas),
  );
  return rows[0];
}

/** UPDATE tabla SET columnas WHERE columnaId = id. No hace nada si no hay columnas. */
async function actualizarFila(db, tabla, columnaId, id, columnas) {
  const nombres = Object.keys(columnas);
  if (nombres.length === 0) return 0;
  const asignaciones = nombres.map((nombre, i) => `${nombre} = $${i + 1}`).join(', ');
  const { rowCount } = await db.query(
    `UPDATE ${tabla} SET ${asignaciones} WHERE ${columnaId} = $${nombres.length + 1}`,
    [...Object.values(columnas), id],
  );
  return rowCount;
}

/** Copia de `datos` solo con los campos indicados, opcionalmente renombrados: { campoApi: 'columna' } */
function elegir(datos, campos) {
  const resultado = {};
  for (const [campo, columna] of Object.entries(campos)) {
    if (Object.hasOwn(datos, campo)) resultado[columna] = datos[campo];
  }
  return resultado;
}

module.exports = { insertarFila, actualizarFila, elegir };
