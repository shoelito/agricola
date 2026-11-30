require('dotenv').config({ quiet: true });
const { Pool, types } = require('pg');

// NUMERIC llega como texto por defecto; lo convertimos a número para que el
// frontend pueda graficarlo directamente.
types.setTypeParser(types.builtins.NUMERIC, (valor) => (valor === null ? null : parseFloat(valor)));
// DATE se devuelve tal cual ('2026-11-23') para evitar corrimientos por zona horaria.
types.setTypeParser(types.builtins.DATE, (valor) => valor);

/** Esquema de la base de datos del proyecto. Todas las consultas lo usan por defecto. */
const ESQUEMA = 'suelos';

/**
 * Usuario del sistema (tabla suelos.usuario) con el que se registran los cambios.
 * La base audita cada cambio en historial_cambios y exige un autor en muestras y
 * recomendaciones. Como la aplicación todavía no tiene inicio de sesión, se usa uno fijo.
 */
const ID_USUARIO_APP = Number(process.env.APP_ID_USUARIO) || 1;

function configuracion() {
  return {
    host: process.env.DB_HOST || 'localhost',
    port: Number(process.env.DB_PORT) || 5432,
    user: process.env.DB_USER || 'postgres',
    password: process.env.DB_PASSWORD || 'postgres',
    database: process.env.DB_NAME || 'analisis_suelos',
    options: `-c search_path=${ESQUEMA}`,
  };
}

const pool = new Pool(configuracion());

/**
 * Ejecuta `fn(client)` dentro de una transacción.
 * Antes de empezar indica a la base qué usuario hace los cambios (auditoría).
 * Si algo falla se hace ROLLBACK y se relanza el error.
 */
async function transaccion(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query("SELECT set_config('app.id_usuario', $1, true)", [String(ID_USUARIO_APP)]);
    const resultado = await fn(client);
    await client.query('COMMIT');
    return resultado;
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

module.exports = { pool, transaccion, configuracion, ESQUEMA, ID_USUARIO_APP };
