// CRUD de parcelas, con filtro por productor

const formulario = document.getElementById('formParcela');
const tabla = document.getElementById('tablaParcelas');
const comboProductor = document.getElementById('id_productor');
const filtro = document.getElementById('filtroProductor');
const btnCancelar = document.getElementById('btnCancelar');

let parcelas = [];
let productores = [];

// Llena los dos combos de productores (el del formulario y el del filtro)
async function cargarProductores() {
  productores = await pedir('/productores');

  let opciones = '';
  for (const p of productores) {
    opciones += `<option value="${p.id_productor}">${escapar(p.nombre)} ${escapar(p.apellido)}</option>`;
  }

  comboProductor.innerHTML = '<option value="">Seleccione...</option>' + opciones;
  filtro.innerHTML = '<option value="">Todos los productores</option>' + opciones;

  // Si venimos desde la página de productores (?productor=1) filtramos de una vez
  const desdeUrl = parametro('productor');
  if (desdeUrl) {
    filtro.value = desdeUrl;
    comboProductor.value = desdeUrl;
  }
}

async function cargarParcelas() {
  try {
    let ruta = '/parcelas';
    if (filtro.value) {
      ruta += '?id_productor=' + filtro.value;
    }
    parcelas = await pedir(ruta);
    mostrarTabla();
  } catch (error) {
    tabla.innerHTML = '<tr><td colspan="5" class="vacio">No se pudieron cargar las parcelas</td></tr>';
    mostrarMensaje(error.message, 'error');
  }
}

function nombreProductor(id) {
  const p = productores.find((x) => x.id_productor === id);
  return p ? `${p.nombre} ${p.apellido}` : '-';
}

function mostrarTabla() {
  if (parcelas.length === 0) {
    tabla.innerHTML = '<tr><td colspan="5" class="vacio">No hay parcelas registradas</td></tr>';
    return;
  }

  let filas = '';
  for (const p of parcelas) {
    filas += `
      <tr>
        <td>${escapar(p.nombre_parcela)}</td>
        <td>${escapar(nombreProductor(p.id_productor))}</td>
        <td>${formatoNumero(p.area)} m²</td>
        <td>${escapar(p.ubicacion) || '-'}</td>
        <td class="acciones">
          <a class="boton chico" href="analisis.html?parcela=${p.id_parcela}">Análisis</a>
          <button class="chico secundario" onclick="editar(${p.id_parcela})">Editar</button>
          <button class="chico peligro" onclick="eliminar(${p.id_parcela})">Eliminar</button>
        </td>
      </tr>`;
  }
  tabla.innerHTML = filas;
}

formulario.addEventListener('submit', async (evento) => {
  evento.preventDefault();
  const datos = leerFormulario(formulario);
  const id = document.getElementById('idParcela').value;

  try {
    if (id) {
      await pedir('/parcelas/' + id, 'PUT', datos);
      mostrarMensaje('Parcela actualizada');
    } else {
      await pedir('/parcelas', 'POST', datos);
      mostrarMensaje('Parcela registrada');
    }
    limpiarFormulario();
    cargarParcelas();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
});

function editar(id) {
  const parcela = parcelas.find((p) => p.id_parcela === id);
  llenarFormulario(formulario, parcela);
  document.getElementById('idParcela').value = id;
  document.getElementById('tituloFormulario').textContent = 'Editar parcela';
  btnCancelar.classList.remove('oculto');
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

async function eliminar(id) {
  const parcela = parcelas.find((p) => p.id_parcela === id);
  if (!confirm(`¿Dar de baja la parcela "${parcela.nombre_parcela}"?\n\nSus análisis se conservan como historial.`)) return;

  try {
    await pedir('/parcelas/' + id, 'DELETE');
    mostrarMensaje('Parcela dada de baja');
    cargarParcelas();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

function limpiarFormulario() {
  formulario.reset();
  document.getElementById('idParcela').value = '';
  document.getElementById('tituloFormulario').textContent = 'Nueva parcela';
  btnCancelar.classList.add('oculto');
  if (filtro.value) comboProductor.value = filtro.value;
}

btnCancelar.addEventListener('click', limpiarFormulario);
filtro.addEventListener('change', () => {
  if (!document.getElementById('idParcela').value) comboProductor.value = filtro.value;
  cargarParcelas();
});

async function iniciar() {
  try {
    await cargarProductores();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
  cargarParcelas();
}

iniciar();
