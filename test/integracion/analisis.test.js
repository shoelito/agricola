/**
 * Pruebas de integración: registro, consulta e historial de análisis (RF-03, RF-06).
 */
const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { prepararBase, iniciarApp } = require('../entorno-pruebas');

let api;
let idParcela;
before(async () => {
  await prepararBase();
  api = await iniciarApp();
  const r = await api.pedir('POST', '/parcelas', { nombre_parcela: 'Lote Pruebas', area: 500, id_productor: 2 });
  idParcela = r.body.id_parcela;
});
after(() => api.cerrar());

describe('RF-03 Registro de análisis de suelos', () => {
  let idAnalisis;

  it('CP-16 registra un análisis con datos físicos, químicos y nutrientes', async () => {
    const r = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, {
      fecha_analisis: '2026-10-01', ph: '6.1', materia_organica: '3.2', humedad: '25', textura: 'Franco',
      detalles: [{ id_nutriente: 5, valor: '0,2' }, { id_nutriente: 6, valor: '10' }],
    });
    assert.equal(r.status, 201);
    assert.equal(r.body.ph, 6.1);
    assert.equal(r.body.textura, 'Franco');
    assert.equal(r.body.estado, 'registrado');
    assert.equal(r.body.detalles.length, 2);
    assert.equal(r.body.detalles.find((d) => d.id_nutriente === 5).valor, '0.2');
    idAnalisis = r.body.id_analisis;
  });

  it('CP-17 crea la muestra de suelo con un código único por parcela y fecha', async () => {
    const r1 = await api.pedir('GET', `/analisis/${idAnalisis}`);
    assert.equal(r1.body.codigo_muestra, 'M-20261001-001');
    const r2 = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { fecha_analisis: '2026-10-01', ph: 6 });
    assert.equal(r2.body.codigo_muestra, 'M-20261001-002');
  });

  it('CP-18 rechaza pH fuera de 0-14 y valores no numéricos (400)', async () => {
    assert.equal((await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { ph: 20 })).status, 400);
    const r = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { detalles: [{ id_nutriente: 6, valor: 'alto' }] });
    assert.equal(r.status, 400);
  });

  it('CP-19 rechaza fechas futuras y análisis anteriores al muestreo (400, reglas de la BD)', async () => {
    const futura = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { fecha_analisis: '2099-01-01' });
    assert.equal(futura.status, 400);
    assert.match(futura.body.error, /futura/);
    const antes = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { fecha_analisis: '2026-10-01', fecha_muestreo: '2026-10-05' });
    assert.equal(antes.status, 400);
  });

  it('CP-20 rechaza nutrientes repetidos o inexistentes (400) sin dejar datos a medias', async () => {
    const repetido = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, {
      detalles: [{ id_nutriente: 5, valor: '1' }, { id_nutriente: 5, valor: '2' }],
    });
    assert.equal(repetido.status, 400);
    const inexistente = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { ph: 6, detalles: [{ id_nutriente: 999, valor: '1' }] });
    assert.equal(inexistente.status, 400);
    const historial = await api.pedir('GET', `/parcelas/${idParcela}/analisis`);
    assert.equal(historial.body.length, 2, 'la transacción no dejó análisis incompletos');
  });

  it('CP-21 corrige valores y agrega nutrientes con PUT', async () => {
    const r = await api.pedir('PUT', `/analisis/${idAnalisis}`, {
      ph: 6.4, detalles: [{ id_nutriente: 5, valor: '0.2' }, { id_nutriente: 6, valor: '11' }, { id_nutriente: 7, valor: '0.4' }],
    });
    assert.equal(r.status, 200);
    assert.equal(r.body.ph, 6.4);
    assert.equal(r.body.detalles.length, 3);
  });

  it('CP-22 no permite quitar resultados ya registrados (409)', async () => {
    const r = await api.pedir('PUT', `/analisis/${idAnalisis}`, { detalles: [{ id_nutriente: 5, valor: '0.2' }] });
    assert.equal(r.status, 409);
    assert.equal((await api.pedir('PUT', `/analisis/${idAnalisis}`, { ph: null })).status, 409);
  });

  it('CP-23 un análisis validado ya no se puede modificar (409, trigger de la BD)', async () => {
    const otro = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { fecha_analisis: '2026-10-02', ph: 6 });
    assert.equal((await api.pedir('PUT', `/analisis/${otro.body.id_analisis}`, { estado: 'validado' })).status, 200);
    const r = await api.pedir('PUT', `/analisis/${otro.body.id_analisis}`, { ph: 7 });
    assert.equal(r.status, 409);
  });

  it('CP-24 anular un análisis lo saca del historial pero lo conserva', async () => {
    const otro = await api.pedir('POST', `/parcelas/${idParcela}/analisis`, { fecha_analisis: '2026-10-03', ph: 6 });
    assert.equal((await api.pedir('DELETE', `/analisis/${otro.body.id_analisis}`)).status, 204);
    assert.equal((await api.pedir('GET', `/analisis/${otro.body.id_analisis}`)).body.estado, 'anulado');
    const historial = await api.pedir('GET', `/parcelas/${idParcela}/analisis`);
    assert.ok(!historial.body.some((a) => a.id_analisis === otro.body.id_analisis));
  });
});

describe('RF-06 Consulta de historial de análisis por parcela', () => {
  it('CP-25 devuelve el historial ordenado del más reciente al más antiguo', async () => {
    const r = await api.pedir('GET', '/parcelas/1/analisis');
    assert.equal(r.status, 200);
    const fechas = r.body.map((a) => a.fecha_analisis);
    assert.deepEqual(fechas, [...fechas].sort().reverse());
  });

  it('CP-26 muestra los parámetros base como campos y el resto como detalles con su unidad', async () => {
    const r = await api.pedir('GET', '/analisis/2');
    assert.equal(r.body.ph, 5.5);
    assert.equal(r.body.textura, 'Textura ficticia');
    assert.deepEqual(r.body.detalles.map((d) => [d.nutriente, d.unidad_medida]), [['Fósforo', 'mg/kg']]);
  });

  it('CP-27 responde 404 para el historial de una parcela inexistente', async () => {
    assert.equal((await api.pedir('GET', '/parcelas/99999/analisis')).status, 404);
  });
});
