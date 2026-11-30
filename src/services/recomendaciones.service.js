/**
 * Lógica de recomendaciones de fertilización.
 *
 * Regla: se aplican `gramos` de fertilizante por cada `m2Base` m² de parcela.
 *   cantidad (g) = (área / m2Base) × gramos
 *
 * Ejemplo: parcela de 500 m², dosis 50 g por cada 10 m²  ->  (500 / 10) × 50 = 2500 g
 *
 * La base de datos guarda la dosis por área en kg/ha (detalle_recomendacion.dosis):
 *   1 g/m² = 10 kg/ha
 */
const { redondear } = require('../utils/conversiones');

function verificarPositivos(valores) {
  for (const [nombre, valor] of Object.entries(valores)) {
    if (!Number.isFinite(valor) || valor <= 0) {
      throw new RangeError(`${nombre} debe ser un número mayor que 0`);
    }
  }
}

function calcularFertilizante({ area, gramos, m2Base }) {
  verificarPositivos({ area, gramos, m2Base });
  return redondear((area / m2Base) * gramos);
}

/** 50 g cada 10 m² -> 50 kg/ha (4 decimales, como la columna dosis) */
function dosisKgPorHa({ gramos, m2Base }) {
  verificarPositivos({ gramos, m2Base });
  return redondear((gramos / m2Base) * 10, 4);
}

/** Gramos totales a partir de la dosis guardada en kg/ha y el área en m² */
function gramosDesdeDosis({ areaM2, dosisKgHa }) {
  if (areaM2 == null || dosisKgHa == null) return null;
  return redondear((areaM2 * dosisKgHa) / 10);
}

/** 2500 -> "2500 g (2.5 kg)" ; 350 -> "350 g" */
function formatearGramos(gramos) {
  return gramos >= 1000 ? `${gramos} g (${redondear(gramos / 1000)} kg)` : `${gramos} g`;
}

function generarDescripcion({ cantidad, area, gramos, m2Base, nombreParcela, nombreCultivo }) {
  const cultivo = nombreCultivo ? ` para el cultivo de ${nombreCultivo}` : '';
  return `Aplicar ${formatearGramos(cantidad)} de fertilizante en la parcela "${nombreParcela}" `
    + `(${area} m²)${cultivo}, a razón de ${gramos} g por cada ${m2Base} m².`;
}

function generarJustificacion({ area, gramos, m2Base, dosisKgHa, nombreCultivo }) {
  const origen = nombreCultivo ? `configurada para el cultivo ${nombreCultivo}` : 'indicada por el usuario';
  return `Cálculo por área: (${area} m² ÷ ${m2Base} m²) × ${gramos} g. `
    + `Dosis ${origen}: ${gramos} g por cada ${m2Base} m² (${dosisKgHa} kg/ha).`;
}

module.exports = {
  calcularFertilizante,
  dosisKgPorHa,
  gramosDesdeDosis,
  formatearGramos,
  generarDescripcion,
  generarJustificacion,
};
