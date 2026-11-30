// Historial de análisis de una parcela y formulario para registrar/editar análisis
// Se abre así: analisis.html?parcela=1

const idParcela = parametro('parcela');
const formulario = document.getElementById('formAnalisis');
const tabla = document.getElementById('tablaAnalisis');
const listaNutrientes = document.getElementById('listaNutrientes');
const btnCancelar = document.getElementById('btnCancelar');

let nutrientes = [];   // catálogo
let historial = [];

// Si no viene la parcela en la URL no hay nada que mostrar
if (!idParcela) {
  window.location.href = 'parcelas.html';
}

async function cargarParcela() {
  const parcela = await pedir('/parcelas/' + idParcela);
  const productor = await pedir('/productores/' + parcela.id_productor);
  document.getElementById('tituloParcela').textContent = 'Análisis de "' + parcela.nombre_parcela + '"';
  document.getElementById('infoParcela').textContent =
    `${productor.nombre} ${productor.apellido} · ${formatoNumero(parcela.area)} m²` +
    (parcela.ubicacion ? ' · ' + parcela.ubicacion : '');
  document.title = parcela.nombre_parcela + ' - Análisis de Suelos';
}

async function cargarHistorial() {
  try {
    historial = await pedir('/parcelas/' + idParcela + '/analisis');
    mostrarTabla();
    mostrarGraficos();
  } catch (error) {
    tabla.innerHTML = '<tr><td colspan="7" class="vacio">No se pudo cargar el historial</td></tr>';
    mostrarMensaje(error.message, 'error');
  }
}

// Rangos de referencia generales (orientativos; cada cultivo tiene los suyos en Catálogos)
const GRAFICOS = [
  { campo: 'ph', titulo: 'pH', unidad: '', rango: { min: 5.5, max: 7, etiqueta: 'adecuado 5.5 - 7.0' } },
  { campo: 'materia_organica', titulo: 'Materia orgánica', unidad: '%', rango: { min: 3, max: 5, etiqueta: 'adecuado 3 - 5 %' } },
  { campo: 'humedad', titulo: 'Humedad', unidad: '%' },
];

// Gráficos de evolución: el historial viene del más reciente al más antiguo, se invierte
function mostrarGraficos() {
  const contenedor = document.getElementById('graficos');
  contenedor.innerHTML = '';
  const cronologico = [...historial].reverse();
  for (const g of GRAFICOS) {
    const puntos = cronologico
      .filter((a) => a[g.campo] !== null)
      .map((a) => ({ fecha: a.fecha_analisis, valor: a[g.campo] }));
    graficoEvolucion(contenedor, { titulo: g.titulo, unidad: g.unidad, puntos, rango: g.rango });
  }
}

function mostrarTabla() {
  if (historial.length === 0) {
    tabla.innerHTML = '<tr><td colspan="7" class="vacio">Esta parcela todavía no tiene análisis</td></tr>';
    return;
  }

  let filas = '';
  for (const a of historial) {
    const textoNutrientes = a.detalles
      .map((d) => `${escapar(d.nutriente)}: ${escapar(d.valor)}`)
      .join('<br>');

    filas += `
      <tr>
        <td>${formatoFecha(a.fecha_analisis)}</td>
        <td>${a.ph ?? '-'}</td>
        <td>${a.materia_organica !== null ? a.materia_organica + ' %' : '-'}</td>
        <td>${a.humedad !== null ? a.humedad + ' %' : '-'}</td>
        <td>${escapar(a.textura) || '-'}</td>
        <td>${textoNutrientes || '-'}</td>
        <td class="acciones">
          <a class="boton chico" href="detalle-analisis.html?id=${a.id_analisis}">Ver</a>
          <button class="chico secundario" onclick="editar(${a.id_analisis})">Editar</button>
          <button class="chico peligro" onclick="eliminar(${a.id_analisis})">Eliminar</button>
        </td>
      </tr>`;
  }
  tabla.innerHTML = filas;
}

// ---------- Filas de nutrientes del formulario ----------

function agregarFilaNutriente(idNutriente = '', valor = '') {
  let opciones = '<option value="">Nutriente...</option>';
  for (const n of nutrientes) {
    const unidad = n.unidad_medida ? ` (${escapar(n.unidad_medida)})` : '';
    opciones += `<option value="${n.id_nutriente}">${escapar(n.nombre)}${unidad}</option>`;
  }

  const fila = document.createElement('div');
  fila.className = 'fila-nutriente';
  fila.innerHTML = `
    <select class="nutriente">${opciones}</select>
    <input type="text" class="valor" placeholder="Valor" maxlength="50">
    <button type="button" class="chico secundario" title="Quitar">✕</button>
  `;
  fila.querySelector('.nutriente').value = idNutriente;
  fila.querySelector('.valor').value = valor;
  fila.querySelector('button').addEventListener('click', () => fila.remove());

  listaNutrientes.appendChild(fila);
}

// Recorre las filas y arma la lista "detalles" que pide la API
function leerNutrientes() {
  const detalles = [];
  for (const fila of listaNutrientes.querySelectorAll('.fila-nutriente')) {
    const id = fila.querySelector('.nutriente').value;
    const valor = fila.querySelector('.valor').value.trim();
    if (id && valor) {
      detalles.push({ id_nutriente: Number(id), valor: valor });
    }
  }
  return detalles;
}

// ---------- Guardar, editar y eliminar ----------

formulario.addEventListener('submit', async (evento) => {
  evento.preventDefault();
  const datos = leerFormulario(formulario);
  datos.detalles = leerNutrientes();
  // Si la fecha queda vacía no la mandamos (el backend usa la fecha de hoy)
  if (!datos.fecha_analisis) delete datos.fecha_analisis;
  const id = document.getElementById('idAnalisis').value;

  try {
    if (id) {
      await pedir('/analisis/' + id, 'PUT', datos);
      mostrarMensaje('Análisis actualizado');
    } else {
      await pedir('/parcelas/' + idParcela + '/analisis', 'POST', datos);
      mostrarMensaje('Análisis registrado');
    }
    limpiarFormulario();
    cargarHistorial();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
});

function editar(id) {
  const analisis = historial.find((a) => a.id_analisis === id);
  llenarFormulario(formulario, analisis);
  document.getElementById('idAnalisis').value = id;

  listaNutrientes.innerHTML = '';
  for (const d of analisis.detalles) {
    agregarFilaNutriente(d.id_nutriente, d.valor);
  }
  if (analisis.detalles.length === 0) agregarFilaNutriente();

  document.getElementById('tituloFormulario').textContent = 'Editar análisis del ' + formatoFecha(analisis.fecha_analisis);
  btnCancelar.classList.remove('oculto');
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

async function eliminar(id) {
  if (!confirm('¿Anular este análisis?\n\nQuedará en el registro como anulado y ya no se podrá modificar.')) return;

  try {
    await pedir('/analisis/' + id, 'DELETE');
    mostrarMensaje('Análisis anulado');
    cargarHistorial();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

function limpiarFormulario() {
  formulario.reset();
  document.getElementById('idAnalisis').value = '';
  document.getElementById('fecha_analisis').value = hoy();
  document.getElementById('tituloFormulario').textContent = 'Registrar análisis';
  btnCancelar.classList.add('oculto');
  listaNutrientes.innerHTML = '';
  agregarFilaNutriente();
}

btnCancelar.addEventListener('click', limpiarFormulario);
document.getElementById('btnAgregarNutriente').addEventListener('click', () => agregarFilaNutriente());

async function iniciar() {
  try {
    await cargarParcela();
    nutrientes = await pedir('/nutrientes');
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
  limpiarFormulario();
  cargarHistorial();
}

iniciar();
