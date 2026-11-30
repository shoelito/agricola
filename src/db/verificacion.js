/**
 * Migraciones de este proyecto sobre la base `suelos` y verificación de que estén aplicadas.
 * Cada migración es un archivo .sql idempotente en src/db/migraciones/ (se puede ejecutar varias veces).
 */
const fs = require('node:fs');
const path = require('node:path');
const { pool, ESQUEMA } = require('./pool');

const DIR_MIGRACIONES = path.join(__dirname, 'migraciones');

/** Cómo saber si cada migración ya está aplicada */
const COMPROBACIONES = {
  '001_dosis_cultivo.sql': `
    SELECT count(*) = 2 AS aplicada FROM information_schema.columns
    WHERE table_schema = 'suelos' AND table_name = 'cultivo'
      AND column_name IN ('gramos_fertilizante', 'm2_base')`,
};

function migraciones() {
  return fs.readdirSync(DIR_MIGRACIONES).filter((archivo) => archivo.endsWith('.sql')).sort();
}

async function migracionesPendientes(db = pool) {
  const pendientes = [];
  for (const archivo of migraciones()) {
    const consulta = COMPROBACIONES[archivo];
    const aplicada = consulta ? (await db.query(consulta)).rows[0].aplicada : false;
    if (!aplicada) pendientes.push(archivo);
  }
  return pendientes;
}

async function estadoBaseDeDatos(db = pool) {
  const { rowCount } = await db.query('SELECT 1 FROM information_schema.schemata WHERE schema_name = $1', [ESQUEMA]);
  const esquema = rowCount > 0;
  const pendientes = esquema ? await migracionesPendientes(db) : [];
  return { esquema, migracionesPendientes: pendientes, listo: esquema && pendientes.length === 0 };
}

module.exports = { DIR_MIGRACIONES, migraciones, migracionesPendientes, estadoBaseDeDatos };
