/**
 * Pruebas de integración: productores y parcelas (RF-01, RF-02).
 * Requiere la base de pruebas: docker compose -f docker-compose.pruebas.yml up -d
 */
const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { prepararBase, iniciarApp } = require('../entorno-pruebas');

let api;
before(async () => {
  await prepararBase();
  api = await iniciarApp();
});
after(() => api.cerrar());

describe('RF-01 Registro de productores', () => {
  let idProductor;

  it('CP-01 registra un productor con datos válidos (201)', async () => {
    const r = await api.pedir('POST', '/productores', {
      nombre: 'Ana', apellido: 'Mora', identificacion: '205550555', telefono: '8888-1111', correo: 'ana@correo.com',
    });
    assert.equal(r.status, 201);
    assert.equal(r.body.apellido, 'Mora');
    assert.equal(r.body.estado, 'activo');
    idProductor = r.body.id_productor;
  });

  it('CP-02 rechaza campos obligatorios vacíos (400 con detalle por campo)', async () => {
    const r = await api.pedir('POST', '/productores', { nombre: '' });
    assert.equal(r.status, 400);
    assert.deepEqual(r.body.detalles, ['nombre es obligatorio', 'apellido es obligatorio', 'identificacion es obligatorio']);
  });

  it('CP-03 rechaza identificación de menos de 5 caracteres y correo inválido (400)', async () => {
    const r = await api.pedir('POST', '/productores', { nombre: 'X', apellido: 'Y', identificacion: '123', correo: 'malo' });
    assert.equal(r.status, 400);
    assert.equal(r.body.detalles.length, 2);
  });

  it('CP-04 no permite repetir la identificación, sin importar mayúsculas (409)', async () => {
    const r = await api.pedir('POST', '/productores', { nombre: 'B', apellido: 'C', identificacion: 'demo-0001' });
    assert.equal(r.status, 409);
    assert.match(r.body.error, /identificación/);
  });

  it('CP-05 actualiza solo los campos enviados (PUT parcial)', async () => {
    const r = await api.pedir('PUT', `/productores/${idProductor}`, { telefono: '8888-2222' });
    assert.equal(r.status, 200);
    assert.equal(r.body.telefono, '8888-2222');
    assert.equal(r.body.nombre, 'Ana');
  });

  it('CP-06 responde 404 para un productor inexistente y 400 para un id inválido', async () => {
    assert.equal((await api.pedir('GET', '/productores/99999')).status, 404);
    assert.equal((await api.pedir('GET', '/productores/abc')).status, 400);
  });

  it('CP-07 la baja es lógica: queda inactivo, sus parcelas también y desaparece del listado', async () => {
    const parcela = await api.pedir('POST', '/parcelas', { nombre_parcela: 'Lote A', area: 100, id_productor: idProductor });
    assert.equal((await api.pedir('DELETE', `/productores/${idProductor}`)).status, 204);
    assert.equal((await api.pedir('GET', `/productores/${idProductor}`)).body.estado, 'inactivo');
    assert.equal((await api.pedir('GET', `/parcelas/${parcela.body.id_parcela}`)).body.estado, 'inactiva');
    const lista = await api.pedir('GET', '/productores');
    assert.ok(!lista.body.some((p) => p.id_productor === idProductor));
    const conInactivos = await api.pedir('GET', '/productores?incluir_inactivos=true');
    assert.ok(conInactivos.body.some((p) => p.id_productor === idProductor));
  });

  it('CP-08 un productor dado de baja se puede reactivar', async () => {
    const r = await api.pedir('PUT', `/productores/${idProductor}`, { estado: 'activo' });
    assert.equal(r.status, 200);
    assert.equal(r.body.estado, 'activo');
  });
});

describe('RF-02 Gestión de parcelas y ubicación geográfica', () => {
  it('CP-09 crea una parcela con área en m² y coordenadas GPS en texto', async () => {
    const r = await api.pedir('POST', '/parcelas', {
      nombre_parcela: 'Lote Sur', area: '500', coordenadas_gps: '10.3236, -84.4271', id_productor: 1,
    });
    assert.equal(r.status, 201);
    assert.equal(r.body.area, 500);
    assert.equal(r.body.latitud, 10.3236);
    assert.equal(r.body.longitud, -84.4271);
  });

  it('CP-10 convierte a m² el área de parcelas registradas en hectáreas', async () => {
    const r = await api.pedir('GET', '/parcelas/1');
    assert.equal(r.body.unidad_area, 'ha');
    assert.equal(r.body.area_registrada, 2.5);
    assert.equal(r.body.area, 25000);
  });

  it('CP-11 rechaza coordenadas con formato o rango inválido (400)', async () => {
    for (const coordenadas of ['cerca del río', '95, 10', '10']) {
      const r = await api.pedir('POST', '/parcelas', { nombre_parcela: 'X', area: 1, coordenadas_gps: coordenadas, id_productor: 1 });
      assert.equal(r.status, 400, coordenadas);
    }
  });

  it('CP-12 rechaza área cero o negativa (400)', async () => {
    const r = await api.pedir('POST', '/parcelas', { nombre_parcela: 'X', area: 0, id_productor: 1 });
    assert.equal(r.status, 400);
  });

  it('CP-13 no permite dos parcelas con el mismo nombre para un productor (409)', async () => {
    const r = await api.pedir('POST', '/parcelas', { nombre_parcela: 'DEMO Parcela Norte', area: 1, id_productor: 1 });
    assert.equal(r.status, 409);
  });

  it('CP-14 no permite crear parcelas para un productor inexistente (400)', async () => {
    const r = await api.pedir('POST', '/parcelas', { nombre_parcela: 'X', area: 1, id_productor: 99999 });
    assert.equal(r.status, 400);
  });

  it('CP-15 filtra las parcelas por productor', async () => {
    const r = await api.pedir('GET', '/parcelas?id_productor=2');
    assert.ok(r.body.length > 0);
    assert.ok(r.body.every((p) => p.id_productor === 2));
  });
});
