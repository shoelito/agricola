const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  parsearCoordenadas, formatearCoordenadas, areaEnM2, parsearCicloDias,
  normalizarTipoRecomendacion, generarCodigo, parsearNumero,
} = require('../../src/utils/conversiones');
const { HttpError } = require('../../src/utils/httpError');

test('coordenadas: acepta "lat, lon", "lat lon" y "lat;lon"', () => {
  assert.deepEqual(parsearCoordenadas('10.3236, -84.4271'), { latitud: 10.3236, longitud: -84.4271 });
  assert.deepEqual(parsearCoordenadas(' 9.9 -84 '), { latitud: 9.9, longitud: -84 });
  assert.deepEqual(parsearCoordenadas('9.9;-84'), { latitud: 9.9, longitud: -84 });
});

test('coordenadas: rechaza formatos y rangos inválidos', () => {
  for (const malo of ['abc', '10.3', '10, 20, 30', '95, 10', '10, 200']) {
    assert.throws(() => parsearCoordenadas(malo), HttpError, malo);
  }
});

test('coordenadas: se devuelven como texto', () => {
  assert.equal(formatearCoordenadas(10, -84.01), '10, -84.01');
  assert.equal(formatearCoordenadas(null, null), null);
});

test('área: las hectáreas se convierten a m²', () => {
  assert.equal(areaEnM2(2.5, 'ha'), 25000);
  assert.equal(areaEnM2(1.2345, 'ha'), 12345);
  assert.equal(areaEnM2(500, 'm2'), 500);
  assert.equal(areaEnM2(null, 'ha'), null);
});

test('ciclo de producción: extrae los días', () => {
  assert.equal(parsearCicloDias('120 días'), 120);
  assert.equal(parsearCicloDias('90'), 90);
  assert.equal(parsearCicloDias(45), 45);
  assert.throws(() => parsearCicloDias('Perenne'), HttpError);
  assert.throws(() => parsearCicloDias('0 días'), HttpError);
});

test('tipo de recomendación: normaliza tildes y mayúsculas', () => {
  assert.equal(normalizarTipoRecomendacion('Fertilización'), 'fertilizacion');
  assert.equal(normalizarTipoRecomendacion(' ENMIENDA '), 'enmienda');
  assert.throws(() => normalizarTipoRecomendacion('riego'), HttpError);
});

test('código de parámetro: generado desde el nombre', () => {
  assert.equal(generarCodigo('Fósforo (P)'), 'FOSFORO_P');
  assert.equal(generarCodigo('Boro'), 'BORO');
  assert.equal(generarCodigo('***'), 'PARAMETRO');
});

test('números: acepta coma decimal y rechaza texto', () => {
  assert.equal(parsearNumero('12,5'), 12.5);
  assert.equal(parsearNumero(' 0.15 '), 0.15);
  assert.equal(parsearNumero('8'), 8);
  assert.equal(parsearNumero('10 alto'), null);
  assert.equal(parsearNumero(''), null);
});
