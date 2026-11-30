// Gráfico de línea en SVG (sin librerías) para ver la evolución de un parámetro del suelo.
// Uso: graficoEvolucion(contenedor, { titulo, unidad, puntos: [{ fecha, valor }], rango: { min, max, etiqueta } })
//   - puntos en orden cronológico (de la fecha más antigua a la más reciente)
//   - rango (opcional): franja de referencia; los puntos fuera de ella se marcan como "fuera de rango"

const SVG_NS = 'http://www.w3.org/2000/svg';

function elementoSvg(etiqueta, atributos, texto) {
  const el = document.createElementNS(SVG_NS, etiqueta);
  for (const [nombre, valor] of Object.entries(atributos)) el.setAttribute(nombre, valor);
  if (texto !== undefined) el.textContent = texto;
  return el;
}

function graficoEvolucion(contenedor, { titulo, unidad, puntos, rango }) {
  const tarjeta = document.createElement('figure');
  tarjeta.className = 'grafico';
  tarjeta.innerHTML = `<figcaption>${escapar(titulo)}${unidad ? ' <span>(' + escapar(unidad) + ')</span>' : ''}</figcaption>`;
  contenedor.appendChild(tarjeta);

  if (puntos.length === 0) {
    tarjeta.insertAdjacentHTML('beforeend', '<p class="vacio">Sin datos registrados</p>');
    return;
  }

  const ancho = 320;
  const alto = 170;
  const margen = { arriba: 18, derecha: 16, abajo: 30, izquierda: 40 };
  const anchoUtil = ancho - margen.izquierda - margen.derecha;
  const altoUtil = alto - margen.arriba - margen.abajo;

  // Escala vertical: incluye los valores y la franja de referencia, con un poco de aire
  const valores = puntos.map((p) => p.valor).concat(rango ? [rango.min, rango.max] : []);
  let minimo = Math.min(...valores);
  let maximo = Math.max(...valores);
  if (minimo === maximo) { minimo -= 1; maximo += 1; }
  const aire = (maximo - minimo) * 0.15;
  minimo = Math.max(0, minimo - aire);
  maximo += aire;

  const x = (i) => margen.izquierda + (puntos.length === 1 ? anchoUtil / 2 : (i * anchoUtil) / (puntos.length - 1));
  const y = (v) => margen.arriba + altoUtil - ((v - minimo) / (maximo - minimo)) * altoUtil;

  const svg = elementoSvg('svg', {
    viewBox: `0 0 ${ancho} ${alto}`, role: 'img',
    'aria-label': `${titulo}: ${puntos.map((p) => formatoFecha(p.fecha) + ' ' + p.valor).join(', ')}`,
  });

  // Franja de referencia
  if (rango) {
    svg.appendChild(elementoSvg('rect', {
      x: margen.izquierda, y: y(rango.max), width: anchoUtil, height: y(rango.min) - y(rango.max), class: 'grafico-rango',
    }));
    svg.appendChild(elementoSvg('text', { x: ancho - margen.derecha, y: y(rango.max) - 3, class: 'grafico-rango-texto', 'text-anchor': 'end' }, rango.etiqueta));
  }

  // Eje vertical: 3 marcas (mínimo, medio, máximo) con guías suaves
  for (const v of [minimo, (minimo + maximo) / 2, maximo]) {
    svg.appendChild(elementoSvg('line', { x1: margen.izquierda, x2: ancho - margen.derecha, y1: y(v), y2: y(v), class: 'grafico-guia' }));
    svg.appendChild(elementoSvg('text', { x: margen.izquierda - 6, y: y(v) + 4, 'text-anchor': 'end', class: 'grafico-eje' }, formatoNumero(Math.round(v * 10) / 10)));
  }

  // Eje horizontal: fecha del primer y del último análisis
  svg.appendChild(elementoSvg('text', { x: x(0), y: alto - 8, 'text-anchor': puntos.length === 1 ? 'middle' : 'start', class: 'grafico-eje' }, formatoFecha(puntos[0].fecha)));
  if (puntos.length > 1) {
    svg.appendChild(elementoSvg('text', { x: x(puntos.length - 1), y: alto - 8, 'text-anchor': 'end', class: 'grafico-eje' }, formatoFecha(puntos.at(-1).fecha)));
  }

  // Línea y puntos (con tooltip nativo al pasar el mouse)
  if (puntos.length > 1) {
    svg.appendChild(elementoSvg('polyline', { points: puntos.map((p, i) => `${x(i)},${y(p.valor)}`).join(' '), class: 'grafico-linea' }));
  }
  puntos.forEach((p, i) => {
    const fuera = rango && (p.valor < rango.min || p.valor > rango.max);
    const punto = elementoSvg('circle', { cx: x(i), cy: y(p.valor), r: 4.5, class: fuera ? 'grafico-punto fuera' : 'grafico-punto' });
    punto.appendChild(elementoSvg('title', {}, `${formatoFecha(p.fecha)}: ${p.valor}${unidad ? ' ' + unidad : ''}${fuera ? ' (fuera de rango)' : ''}`));
    svg.appendChild(punto);
  });

  // Valor del último análisis, rotulado
  const ultimo = puntos.at(-1);
  svg.appendChild(elementoSvg('text', {
    x: x(puntos.length - 1), y: y(ultimo.valor) - 10, 'text-anchor': puntos.length === 1 ? 'middle' : 'end', class: 'grafico-valor',
  }, String(ultimo.valor)));

  tarjeta.appendChild(svg);

  // Interpretación en texto (no depende del color)
  const fueraDeRango = rango ? puntos.filter((p) => p.valor < rango.min || p.valor > rango.max).length : 0;
  if (rango) {
    const texto = fueraDeRango === 0
      ? 'Todos los análisis dentro del rango de referencia.'
      : `${fueraDeRango} de ${puntos.length} análisis fuera del rango de referencia (${rango.min} - ${rango.max}).`;
    tarjeta.insertAdjacentHTML('beforeend', `<p class="grafico-nota">${texto}</p>`);
  }
}
