// Detalle de un análisis y sus recomendaciones de fertilización
// Se abre así: detalle-analisis.html?id=1

const idAnalisis = parametro('id');
const formulario = document.getElementById('formRecomendacion');
const comboCultivo = document.getElementById('id_cultivo');
const campoGramos = document.getElementById('gramos_fertilizante');
const campoM2 = document.getElementById('m2_base');
const vistaPrevia = document.getElementById('vistaPrevia');

let parcela = null;
let cultivos = [];

// Valores de tipo_recomendacion que acepta la base de datos
const TIPOS = { fertilizacion: 'Fertilización', enmienda: 'Enmienda', manejo: 'Manejo', cultivo: 'Cultivo', otra: 'Otra' };

if (!idAnalisis) {
  window.location.href = 'parcelas.html';
}

async function cargarAnalisis() {
  const analisis = await pedir('/analisis/' + idAnalisis);
  parcela = await pedir('/parcelas/' + analisis.id_parcela);

  document.getElementById('enlaceVolver').href = 'analisis.html?parcela=' + parcela.id_parcela;
  document.getElementById('titulo').textContent = 'Análisis del ' + formatoFecha(analisis.fecha_analisis);
  document.getElementById('subtitulo').textContent = 'Parcela "' + parcela.nombre_parcela + '"';

  // pH: debajo de 5.5 se considera ácido
  const ph = document.getElementById('ph');
  if (analisis.ph !== null) {
    ph.textContent = analisis.ph + (analisis.ph < 5.5 ? ' (ácido)' : '');
    ph.className = 'valor ' + (analisis.ph < 5.5 ? 'ph-bajo' : 'ph-ok');
  }
  document.getElementById('materia').textContent = analisis.materia_organica !== null ? analisis.materia_organica + ' %' : '-';
  document.getElementById('humedad').textContent = analisis.humedad !== null ? analisis.humedad + ' %' : '-';
  document.getElementById('textura').textContent = analisis.textura || '-';
  document.getElementById('area').textContent = formatoNumero(parcela.area) + ' m²';
  document.getElementById('observaciones').textContent = analisis.observaciones ? 'Observaciones: ' + analisis.observaciones : '';

  // Tabla de nutrientes
  const tabla = document.getElementById('tablaNutrientes');
  if (analisis.detalles.length === 0) {
    tabla.innerHTML = '<tr><td colspan="3" class="vacio">Sin nutrientes registrados</td></tr>';
  } else {
    let filas = '';
    for (const d of analisis.detalles) {
      filas += `<tr><td>${escapar(d.nutriente)}</td><td>${escapar(d.valor)}</td><td>${escapar(d.unidad_medida) || '-'}</td></tr>`;
    }
    tabla.innerHTML = filas;
  }

  mostrarRecomendaciones(analisis.recomendaciones);
}

function mostrarRecomendaciones(lista) {
  const contenedor = document.getElementById('listaRecomendaciones');
  if (lista.length === 0) {
    contenedor.innerHTML = '<p class="vacio">Todavía no hay recomendaciones para este análisis</p>';
    return;
  }

  let html = '';
  for (const r of lista) {
    html += `
      <div class="recomendacion">
        <div class="fila-titulo" style="margin-bottom: 4px;">
          <span class="cantidad">${formatoGramos(r.cantidad_fertilizante_g)}</span>
          <button class="chico peligro" onclick="eliminarRecomendacion(${r.id_recomendacion})">Eliminar</button>
        </div>
        <div>${escapar(r.descripcion).replace(/\n/g, '<br>')}</div>
        <div class="info">
          ${escapar(TIPOS[r.tipo_recomendacion] ?? r.tipo_recomendacion)} · ${formatoFecha(r.fecha)}
          ${r.nombre_cultivo ? ' · Cultivo: ' + escapar(r.nombre_cultivo) : ''}
        </div>
      </div>`;
  }
  contenedor.innerHTML = html;
}

async function cargarCultivos() {
  cultivos = await pedir('/cultivos');
  let opciones = '<option value="">Sin cultivo (escribir dosis)</option>';
  for (const c of cultivos) {
    opciones += `<option value="${c.id_cultivo}">${escapar(c.nombre_cultivo)}</option>`;
  }
  comboCultivo.innerHTML = opciones;
}

// Muestra el cálculo antes de guardar, igual que lo hace el backend:
// cantidad = (área / m2_base) × gramos
function actualizarVistaPrevia() {
  const cultivo = cultivos.find((c) => c.id_cultivo === Number(comboCultivo.value));

  // Si el usuario no escribe la dosis, se usa la del cultivo (se muestra como placeholder)
  campoGramos.placeholder = cultivo?.gramos_fertilizante ?? '';
  campoM2.placeholder = cultivo?.m2_base ?? '';

  const gramos = campoGramos.value ? Number(campoGramos.value) : cultivo?.gramos_fertilizante;
  const m2 = campoM2.value ? Number(campoM2.value) : cultivo?.m2_base;

  if (!gramos || !m2 || !parcela) {
    vistaPrevia.textContent = 'Elija un cultivo o escriba la dosis para ver el cálculo.';
    return;
  }

  const cantidad = (parcela.area / m2) * gramos;
  vistaPrevia.innerHTML =
    `Cálculo: (${formatoNumero(parcela.area)} m² ÷ ${formatoNumero(m2)} m²) × ${formatoNumero(gramos)} g = ` +
    `<strong>${formatoGramos(Math.round(cantidad * 100) / 100)}</strong>`;
}

comboCultivo.addEventListener('change', actualizarVistaPrevia);
campoGramos.addEventListener('input', actualizarVistaPrevia);
campoM2.addEventListener('input', actualizarVistaPrevia);

formulario.addEventListener('submit', async (evento) => {
  evento.preventDefault();

  // Solo mandamos los campos que tengan algo, así el backend usa la dosis del cultivo si falta
  const datos = {};
  for (const [campo, valor] of Object.entries(leerFormulario(formulario))) {
    if (valor !== null) datos[campo] = valor;
  }

  try {
    await pedir('/analisis/' + idAnalisis + '/recomendaciones', 'POST', datos);
    mostrarMensaje('Recomendación generada');
    formulario.reset();
    actualizarVistaPrevia();
    const lista = await pedir('/analisis/' + idAnalisis + '/recomendaciones');
    mostrarRecomendaciones(lista);
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
});

async function eliminarRecomendacion(id) {
  if (!confirm('¿Anular esta recomendación?')) return;
  try {
    await pedir('/recomendaciones/' + id, 'DELETE');
    mostrarMensaje('Recomendación anulada');
    const lista = await pedir('/analisis/' + idAnalisis + '/recomendaciones');
    mostrarRecomendaciones(lista);
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

async function iniciar() {
  try {
    await cargarCultivos();
    await cargarAnalisis();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

iniciar();
