/**
 * Pruebas de integración del sistema: salud, errores, auditoría y contrato OpenAPI.
 * La prueba de contrato valida que cada respuesta real coincida con el esquema
 * documentado en openapi.yaml (lo que ve el frontend).
 */
const path = require('node:path');
const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const SwaggerParser = require('@apidevtools/swagger-parser');
const Ajv = require('ajv');
const addFormats = require('ajv-formats');
const { prepararBase, iniciarApp } = require('../entorno-pruebas');

let api;
let spec;
const ajv = addFormats(new Ajv({ strict: false, allErrors: true }));

before(async () => {
  await prepararBase();
  api = await iniciarApp();
  spec = await SwaggerParser.dereference(path.join(__dirname, '..', '..', 'openapi.yaml'));
});
after(() => api.cerrar());

let validadas = 0;

/** Llama a la API y valida la respuesta contra el esquema documentado para ese código. */
async function llamarYValidar(metodo, ruta, plantilla, cuerpo, esperado) {
  validadas++;
  const r = await api.pedir(metodo, ruta, cuerpo);
  assert.equal(r.status, esperado, `${metodo} ${ruta}: ${JSON.stringify(r.body)}`);
  const respuesta = spec.paths[plantilla]?.[metodo.toLowerCase()]?.responses?.[String(r.status)];
  assert.ok(respuesta, `${metodo} ${plantilla} -> ${r.status} no está documentado`);
  const esquema = respuesta.content?.['application/json']?.schema;
  if (!esquema) {
    assert.equal(r.body, null, 'la respuesta debía venir sin cuerpo');
  } else {
    assert.ok(ajv.validate(esquema, r.body), `${metodo} ${plantilla}: ${ajv.errorsText(ajv.errors)}`);
  }
  return r.body;
}

describe('Sistema', () => {
  it('CP-40 /health informa la base conectada y sin migraciones pendientes', async () => {
    const r = await api.pedir('GET', '/health');
    assert.equal(r.status, 200);
    assert.deepEqual(r.body.migracionesPendientes, []);
  });

  it('CP-41 cada respuesta trae un identificador de petición (X-Request-Id)', async () => {
    const r = await api.pedir('GET', '/health');
    assert.match(r.headers.get('x-request-id'), /^[0-9a-f-]{36}$/);
  });

  it('CP-42 JSON malformado responde 400 y una ruta inexistente 404', async () => {
    const malo = await fetch(`${api.base}/api/productores`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{malo' });
    assert.equal(malo.status, 400);
    assert.equal((await api.pedir('GET', '/no-existe')).status, 404);
  });

  it('CP-43 los cambios quedan auditados con el usuario de la aplicación y nunca se borra físicamente', async () => {
    await api.pedir('POST', '/productores', { nombre: 'Auditado', apellido: 'X', identificacion: '700000001' });
    const { rows: [fila] } = await api.pool.query(
      "SELECT id_usuario, accion FROM historial_cambios WHERE entidad = 'productor' ORDER BY id_evento DESC LIMIT 1",
    );
    assert.deepEqual(fila, { id_usuario: 1, accion: 'INSERT' });
    const { rows: [{ borrados }] } = await api.pool.query("SELECT count(*)::int AS borrados FROM historial_cambios WHERE accion = 'DELETE'");
    assert.equal(borrados, 0);
  });
});

describe('Contrato OpenAPI: las respuestas reales coinciden con la documentación', () => {
  it('CP-44 productores, parcelas, análisis, recomendaciones y catálogos cumplen su esquema', async () => {
    const L = llamarYValidar;
    await L('GET', '/health', '/health', undefined, 200);
    await L('GET', '/unidades', '/unidades', undefined, 200);
    const p = await L('POST', '/productores', '/productores', { nombre: 'Ana', apellido: 'Mora', identificacion: '205550555' }, 201);
    await L('POST', '/productores', '/productores', { nombre: 'Ana', apellido: 'Mora', identificacion: '205550555' }, 409);
    await L('POST', '/productores', '/productores', {}, 400);
    await L('GET', '/productores', '/productores', undefined, 200);
    await L('GET', `/productores/${p.id_productor}`, '/productores/{id}', undefined, 200);
    await L('PUT', `/productores/${p.id_productor}`, '/productores/{id}', { telefono: '8888' }, 200);
    await L('GET', '/productores/9999', '/productores/{id}', undefined, 404);
    const pa = await L('POST', '/parcelas', '/parcelas', { nombre_parcela: 'Lote', area: 500, coordenadas_gps: '10.1, -84.2', id_productor: p.id_productor }, 201);
    await L('GET', '/parcelas', '/parcelas', undefined, 200);
    await L('GET', `/productores/${p.id_productor}/parcelas`, '/productores/{id}/parcelas', undefined, 200);
    await L('PUT', `/parcelas/${pa.id_parcela}`, '/parcelas/{id}', { area: 750 }, 200);
    const a = await L('POST', `/parcelas/${pa.id_parcela}/analisis`, '/parcelas/{id}/analisis', { fecha_analisis: '2026-10-01', ph: 6.1, detalles: [{ id_nutriente: 5, valor: '0.2' }] }, 201);
    await L('GET', `/parcelas/${pa.id_parcela}/analisis`, '/parcelas/{id}/analisis', undefined, 200);
    await L('PUT', `/analisis/${a.id_analisis}`, '/analisis/{id}', { ph: 6.4 }, 200);
    const r = await L('POST', `/analisis/${a.id_analisis}/recomendaciones`, '/analisis/{id}/recomendaciones', { gramos_fertilizante: 50, m2_base: 10 }, 201);
    await L('GET', `/analisis/${a.id_analisis}/recomendaciones`, '/analisis/{id}/recomendaciones', undefined, 200);
    await L('GET', `/analisis/${a.id_analisis}`, '/analisis/{id}', undefined, 200);
    await L('GET', `/recomendaciones/${r.id_recomendacion}`, '/recomendaciones/{id}', undefined, 200);
    await L('DELETE', `/recomendaciones/${r.id_recomendacion}`, '/recomendaciones/{id}', undefined, 204);
    await L('GET', '/nutrientes', '/nutrientes', undefined, 200);
    await L('GET', '/cultivos', '/cultivos', undefined, 200);
    await L('GET', '/cultivos/1', '/cultivos/{id}', undefined, 200);
    await L('DELETE', `/analisis/${a.id_analisis}`, '/analisis/{id}', undefined, 204);
    await L('PUT', `/analisis/${a.id_analisis}`, '/analisis/{id}', { ph: 7 }, 409);
    assert.equal(validadas, 26, 'cantidad de respuestas validadas contra el contrato');
  });
});
