// CRUD de los catálogos: cultivos y nutrientes

// ===================== CULTIVOS =====================

const formCultivo = document.getElementById('formCultivo');
const tablaCultivos = document.getElementById('tablaCultivos');
const btnCancelarCultivo = document.getElementById('btnCancelarCultivo');
let cultivos = [];

async function cargarCultivos() {
  try {
    cultivos = await pedir('/cultivos');
  } catch (error) {
    mostrarMensaje(error.message, 'error');
    return;
  }

  if (cultivos.length === 0) {
    tablaCultivos.innerHTML = '<tr><td colspan="5" class="vacio">No hay cultivos registrados</td></tr>';
    return;
  }

  let filas = '';
  for (const c of cultivos) {
    const dosis = c.gramos_fertilizante && c.m2_base
      ? `${formatoNumero(c.gramos_fertilizante)} g por cada ${formatoNumero(c.m2_base)} m²`
      : 'Sin dosis';
    filas += `
      <tr>
        <td>${escapar(c.nombre_cultivo)}</td>
        <td>${dosis}</td>
        <td>${escapar(c.ciclo_produccion) || '-'}</td>
        <td>${escapar(c.requerimientos_suelo) || '-'}</td>
        <td class="acciones">
          <button class="chico secundario" onclick="editarCultivo(${c.id_cultivo})">Editar</button>
          <button class="chico peligro" onclick="eliminarCultivo(${c.id_cultivo})">Eliminar</button>
        </td>
      </tr>`;
  }
  tablaCultivos.innerHTML = filas;
}

formCultivo.addEventListener('submit', async (evento) => {
  evento.preventDefault();
  const datos = leerFormulario(formCultivo);
  const id = document.getElementById('idCultivo').value;

  try {
    if (id) {
      await pedir('/cultivos/' + id, 'PUT', datos);
      mostrarMensaje('Cultivo actualizado');
    } else {
      await pedir('/cultivos', 'POST', datos);
      mostrarMensaje('Cultivo registrado');
    }
    limpiarCultivo();
    cargarCultivos();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
});

function editarCultivo(id) {
  llenarFormulario(formCultivo, cultivos.find((c) => c.id_cultivo === id));
  document.getElementById('idCultivo').value = id;
  document.getElementById('tituloCultivo').textContent = 'Editar cultivo';
  btnCancelarCultivo.classList.remove('oculto');
  formCultivo.scrollIntoView({ behavior: 'smooth' });
}

async function eliminarCultivo(id) {
  const cultivo = cultivos.find((c) => c.id_cultivo === id);
  if (!confirm(`¿Dar de baja el cultivo "${cultivo.nombre_cultivo}"?\n\nLas recomendaciones que lo usaban se conservan.`)) return;

  try {
    await pedir('/cultivos/' + id, 'DELETE');
    mostrarMensaje('Cultivo dado de baja');
    cargarCultivos();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

function limpiarCultivo() {
  formCultivo.reset();
  document.getElementById('idCultivo').value = '';
  document.getElementById('tituloCultivo').textContent = 'Nuevo cultivo';
  btnCancelarCultivo.classList.add('oculto');
}

btnCancelarCultivo.addEventListener('click', limpiarCultivo);

// ===================== NUTRIENTES =====================

const formNutriente = document.getElementById('formNutriente');
const tablaNutrientes = document.getElementById('tablaNutrientes');
const btnCancelarNutriente = document.getElementById('btnCancelarNutriente');
let nutrientes = [];

async function cargarNutrientes() {
  try {
    nutrientes = await pedir('/nutrientes');
  } catch (error) {
    mostrarMensaje(error.message, 'error');
    return;
  }

  if (nutrientes.length === 0) {
    tablaNutrientes.innerHTML = '<tr><td colspan="3" class="vacio">No hay nutrientes registrados</td></tr>';
    return;
  }

  let filas = '';
  for (const n of nutrientes) {
    filas += `
      <tr>
        <td>${escapar(n.nombre)}</td>
        <td>${escapar(n.unidad_medida) || '-'}</td>
        <td class="acciones">
          <button class="chico secundario" onclick="editarNutriente(${n.id_nutriente})">Editar</button>
          <button class="chico peligro" onclick="eliminarNutriente(${n.id_nutriente})">Eliminar</button>
        </td>
      </tr>`;
  }
  tablaNutrientes.innerHTML = filas;
}

formNutriente.addEventListener('submit', async (evento) => {
  evento.preventDefault();
  const datos = leerFormulario(formNutriente);
  const id = document.getElementById('idNutriente').value;

  try {
    if (id) {
      await pedir('/nutrientes/' + id, 'PUT', datos);
      mostrarMensaje('Nutriente actualizado');
    } else {
      await pedir('/nutrientes', 'POST', datos);
      mostrarMensaje('Nutriente registrado');
    }
    limpiarNutriente();
    cargarNutrientes();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
});

function editarNutriente(id) {
  llenarFormulario(formNutriente, nutrientes.find((n) => n.id_nutriente === id));
  document.getElementById('idNutriente').value = id;
  document.getElementById('tituloNutriente').textContent = 'Editar nutriente';
  btnCancelarNutriente.classList.remove('oculto');
  formNutriente.scrollIntoView({ behavior: 'smooth' });
}

async function eliminarNutriente(id) {
  const nutriente = nutrientes.find((n) => n.id_nutriente === id);
  if (!confirm(`¿Dar de baja el nutriente "${nutriente.nombre}"?\n\nLos análisis que ya lo registraron lo conservan.`)) return;

  try {
    await pedir('/nutrientes/' + id, 'DELETE');
    mostrarMensaje('Nutriente dado de baja');
    cargarNutrientes();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

function limpiarNutriente() {
  formNutriente.reset();
  document.getElementById('idNutriente').value = '';
  document.getElementById('tituloNutriente').textContent = 'Nuevo nutriente';
  btnCancelarNutriente.classList.add('oculto');
}

btnCancelarNutriente.addEventListener('click', limpiarNutriente);

// La unidad debe ser una del catálogo de la base de datos (GET /unidades)
async function cargarUnidades() {
  try {
    const unidades = await pedir('/unidades');
    const combo = document.getElementById('unidad_medida');
    for (const u of unidades) {
      combo.insertAdjacentHTML('beforeend',
        `<option value="${escapar(u.simbolo)}">${escapar(u.simbolo)} - ${escapar(u.nombre)}</option>`);
    }
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

cargarCultivos();
cargarNutrientes();
cargarUnidades();
