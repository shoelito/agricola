/**
 * Utilidades de base de datos. La estructura de la base (esquema `suelos`) la mantiene
 * quien diseñó la BD; este proyecto solo le aplica sus migraciones.
 *
 *   node scripts/db.js check    -> verifica la conexión, el esquema y las migraciones pendientes
 *   node scripts/db.js migrar   -> aplica las migraciones de src/db/migraciones (idempotentes)
 */
const fs = require('node:fs');
const path = require('node:path');
const { pool, transaccion, configuracion } = require('../src/db/pool');
const { DIR_MIGRACIONES, migraciones, estadoBaseDeDatos } = require('../src/db/verificacion');

async function check() {
  const { host, port, database, user } = configuracion();
  console.log(`Conectando a ${user}@${host}:${port}/${database}...`);
  const estado = await estadoBaseDeDatos();
  if (!estado.esquema) {
    console.error('No se encontró el esquema "suelos" en la base de datos.');
    return false;
  }
  console.log('Esquema "suelos": encontrado.');
  if (estado.migracionesPendientes.length) {
    console.log(`Migraciones pendientes: ${estado.migracionesPendientes.join(', ')}`);
    console.log('Ejecute: npm run db:migrar');
    return false;
  }
  console.log('Migraciones: todas aplicadas. La base está lista.');
  return true;
}

async function migrar() {
  const estado = await estadoBaseDeDatos();
  if (!estado.esquema) throw new Error('No se encontró el esquema "suelos" en la base de datos');
  for (const archivo of migraciones()) {
    const sql = fs.readFileSync(path.join(DIR_MIGRACIONES, archivo), 'utf8');
    await transaccion((client) => client.query(sql));
    console.log(`Aplicada: ${archivo}`);
  }
  return check();
}

const comandos = { check, migrar };

async function main() {
  const comando = comandos[process.argv[2]];
  if (!comando) {
    console.error('Uso: node scripts/db.js <check|migrar>');
    process.exitCode = 1;
    return;
  }
  const ok = await comando();
  if (!ok) process.exitCode = 1;
}

main()
  .catch((error) => {
    console.error('Error:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
