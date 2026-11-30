/**
 * Pruebas de integración: recomendaciones (RF-05) y catálogos de cultivos y nutrientes.
 */
const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { prepararBase, iniciarApp } = require('../entorno-pruebas');

let api;
let idAnalisis;
before(async () => {
  await prepararBase();
  api = await iniciarApp();
  const parcela = await api.pedir('POST', '/parcelas', { nombre_parcela: 'Lote 500', area: 500, id_productor: 2 });
  const analisis = await api.pedir('POST', `/parcelas/${parcela.body.id_parcela}/analisis`, { fecha_analisis: '2026-10-01', ph: 5.2 });
  idAnalisis = analisis.body.id_analisis;
});
after(() => api.cerrar());

describe('RF-05 Recomendaciones de fertilización', () => {
  let idCultivo;
  let idRecomendacion;

  it('CP-28 calcula la cantidad según el área: 500 m² a 50 g cada 10 m² = 2500 g', async () => {
    const r = await api.pedir('POST', `/analisis/${idAnalisis}/recomendaciones`, { gramos_fertilizante: 50, m2_base: 10 });
    assert.equal(r.status, 201);
    assert.equal(r.body.cantidad_fertilizante_g, 2500);
    assert.equal(r.body.dosis_kg_ha, 50);
    assert.equal(r.body.estado, 'emitida');
    assert.match(r.body.justificacion, /\(500 m² ÷ 10 m²\) × 50 g/);
    idRecomendacion = r.body.id_recomendacion;
  });

  it('CP-29 usa la dosis configurada en el cultivo cuando no se envía una', async () => {
    const cultivo = await api.pedir('POST', '/cultivos', { nombre_cultivo: 'Maíz', ciclo_produccion: '120 días', gramos_fertilizante: 35, m2_base: 1 });
    idCultivo = cultivo.body.id_cultivo;
    const r = await api.pedir('POST', `/analisis/${idAnalisis}/recomendaciones`, { id_cultivo: idCultivo, tipo_recomendacion: 'Fertilización' });
    assert.equal(r.status, 201);
    assert.equal(r.body.cantidad_fertilizante_g, 17500);
    assert.equal(r.body.nombre_cultivo, 'Maíz');
    assert.equal(r.body.tipo_recomendacion, 'fertilizacion');
  });

  it('CP-30 calcula sobre el área en m² aunque la parcela esté registrada en hectáreas', async () => {
    const r = await api.pedir('POST', '/analisis/2/recomendaciones', { gramos_fertilizante: 1, m2_base: 1 });
    assert.equal(r.body.cantidad_fertilizante_g, 25000); // 2.5 ha = 25 000 m²
  });

  it('CP-31 sin dosis disponible responde 400; con cultivo inexistente 404; tipo inválido 400', async () => {
    assert.equal((await api.pedir('POST', `/analisis/${idAnalisis}/recomendaciones`, {})).status, 400);
    assert.equal((await api.pedir('POST', `/analisis/${idAnalisis}/recomendaciones`, { id_cultivo: 9999 })).status, 404);
    const tipo = await api.pedir('POST', `/analisis/${idAnalisis}/recomendaciones`, { gramos_fertilizante: 1, m2_base: 1, tipo_recomendacion: 'riego' });
    assert.equal(tipo.status, 400);
  });

  it('CP-32 anular una recomendación la saca del listado', async () => {
    assert.equal((await api.pedir('DELETE', `/recomendaciones/${idRecomendacion}`)).status, 204);
    const lista = await api.pedir('GET', `/analisis/${idAnalisis}/recomendaciones`);
    assert.ok(!lista.body.some((r) => r.id_recomendacion === idRecomendacion));
  });

  it('CP-33 un análisis anulado no recibe recomendaciones (409)', async () => {
    const otro = await api.pedir('POST', '/parcelas/3/analisis', { ph: 6 });
    await api.pedir('DELETE', `/analisis/${otro.body.id_analisis}`);
    const r = await api.pedir('POST', `/analisis/${otro.body.id_analisis}/recomendaciones`, { gramos_fertilizante: 1, m2_base: 1 });
    assert.equal(r.status, 409);
  });

  it('CP-34 dar de baja el cultivo conserva el nombre en sus recomendaciones', async () => {
    assert.equal((await api.pedir('DELETE', `/cultivos/${idCultivo}`)).status, 204);
    const lista = await api.pedir('GET', `/analisis/${idAnalisis}/recomendaciones`);
    assert.equal(lista.body[0].nombre_cultivo, 'Maíz');
  });
});

describe('Catálogos de cultivos y nutrientes', () => {
  it('CP-35 la dosis del cultivo debe indicarse completa (gramos y m² juntos)', async () => {
    const r = await api.pedir('POST', '/cultivos', { nombre_cultivo: 'Frijol', gramos_fertilizante: 20 });
    assert.equal(r.status, 400);
  });

  it('CP-36 el cultivo muestra sus requerimientos de suelo vigentes', async () => {
    const r = await api.pedir('GET', '/cultivos/1');
    assert.equal(r.body.requerimientos.length, 3);
  });

  it('CP-37 los nutrientes no incluyen los parámetros base (pH, MO, humedad, textura)', async () => {
    const r = await api.pedir('GET', '/nutrientes');
    assert.ok(!r.body.some((n) => ['PH', 'MO', 'HUMEDAD', 'TEXTURA'].includes(n.codigo)));
  });

  it('CP-38 crea un nutriente validando la unidad contra el catálogo', async () => {
    const ok = await api.pedir('POST', '/nutrientes', { nombre: 'Boro', unidad_medida: 'MG/KG' });
    assert.equal(ok.status, 201);
    assert.equal(ok.body.unidad_medida, 'mg/kg');
    assert.equal(ok.body.codigo, 'BORO');
    const mala = await api.pedir('POST', '/nutrientes', { nombre: 'Azufre', unidad_medida: 'cmol(+)/L' });
    assert.equal(mala.status, 400);
    assert.match(mala.body.detalles[0], /Use una de/);
  });

  it('CP-39 protege los parámetros base y la unidad de nutrientes con resultados (409)', async () => {
    assert.equal((await api.pedir('DELETE', '/nutrientes/1')).status, 409);
    assert.equal((await api.pedir('PUT', '/nutrientes/6', { unidad_medida: 'ppm' })).status, 409);
  });
});
