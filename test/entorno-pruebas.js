/**
 * Entorno de pruebas de integración y E2E.
 *
 * Usa la base de pruebas de docker-compose.pruebas.yml (puerto 55433) y, antes de cada
 * archivo de pruebas, la recrea desde test/fixtures/base_suelos.sql (copia de la base del
 * proyecto con datos ficticios) y le aplica las migraciones. Así cada prueba empieza
 * siempre desde el mismo estado conocido.
 *
 * Se puede cambiar la conexión con TEST_DB_HOST, TEST_DB_PORT, TEST_DB_USER y TEST_DB_PASSWORD.
 */
const fs = require('node:fs');
const path = require('node:path');

const CONEXION = {
  DB_HOST: process.env.TEST_DB_HOST || 'localhost',
  DB_PORT: process.env.TEST_DB_PORT || '55433',
  DB_USER: process.env.TEST_DB_USER || 'admin',
  DB_PASSWORD: process.env.TEST_DB_PASSWORD || 'pruebas',
  DB_NAME: 'analisis_suelos_pruebas',
  APP_ID_USUARIO: '1',
  LOG_LEVEL: process.env.LOG_LEVEL || 'silencio',
};

// Debe ir antes de cargar la app: la conexión se configura al importar src/db/pool.js
Object.assign(process.env, CONEXION);

const { Client } = require('pg');

const FIXTURE = path.join(__dirname, 'fixtures', 'base_suelos.sql');

async function conectar(database) {
  const client = new Client({
    host: CONEXION.DB_HOST,
    port: Number(CONEXION.DB_PORT),
    user: CONEXION.DB_USER,
    password: CONEXION.DB_PASSWORD,
    database,
  });
  try {
    await client.connect();
  } catch (error) {
    throw new Error(
      `No se pudo conectar a la base de pruebas (${CONEXION.DB_HOST}:${CONEXION.DB_PORT}). `
      + `Levántela con: docker compose -f docker-compose.pruebas.yml up -d\n${error.message}`,
      { cause: error },
    );
  }
  return client;
}

/** Recrea la base de pruebas desde el fixture y aplica las migraciones del proyecto. */
async function prepararBase() {
  const admin = await conectar('postgres');
  try {
    // Roles que usan las políticas de seguridad (RLS) de la base original
    await admin.query(`
      DO $$ BEGIN
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_admin_suelos') THEN CREATE ROLE rol_admin_suelos; END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_tecnico_suelos') THEN CREATE ROLE rol_tecnico_suelos; END IF;
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_productor_suelos') THEN CREATE ROLE rol_productor_suelos; END IF;
      END $$;`);
    await admin.query(`DROP DATABASE IF EXISTS ${CONEXION.DB_NAME} WITH (FORCE)`);
    await admin.query(`CREATE DATABASE ${CONEXION.DB_NAME}`);
  } finally {
    await admin.end();
  }

  const base = await conectar(CONEXION.DB_NAME);
  try {
    await base.query(fs.readFileSync(FIXTURE, 'utf8'));
    const { DIR_MIGRACIONES, migraciones } = require('../src/db/verificacion');
    for (const archivo of migraciones()) {
      await base.query(fs.readFileSync(path.join(DIR_MIGRACIONES, archivo), 'utf8'));
    }
  } finally {
    await base.end();
  }
}

/** Levanta la app en un puerto libre y devuelve un cliente HTTP sencillo. */
async function iniciarApp() {
  const app = require('../src/app');
  const { pool } = require('../src/db/pool');
  const servidor = await new Promise((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  const base = `http://localhost:${servidor.address().port}`;

  async function pedir(metodo, ruta, cuerpo) {
    const respuesta = await fetch(base + '/api' + ruta, {
      method: metodo,
      headers: cuerpo === undefined ? {} : { 'Content-Type': 'application/json' },
      body: cuerpo === undefined ? undefined : JSON.stringify(cuerpo),
    });
    const texto = await respuesta.text();
    return { status: respuesta.status, body: texto ? JSON.parse(texto) : null, headers: respuesta.headers };
  }

  async function cerrar() {
    await new Promise((resolve) => servidor.close(resolve));
    await pool.end();
  }

  return { base, pedir, cerrar, pool };
}

module.exports = { CONEXION, prepararBase, iniciarApp };
