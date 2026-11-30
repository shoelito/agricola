// CRUD de productores

const formulario = document.getElementById('formProductor');
const tabla = document.getElementById('tablaProductores');
const btnCancelar = document.getElementById('btnCancelar');

let productores = [];

async function cargarProductores() {
  try {
    productores = await pedir('/productores');
    mostrarTabla();
  } catch (error) {
    tabla.innerHTML = '<tr><td colspan="5" class="vacio">No se pudieron cargar los productores</td></tr>';
    mostrarMensaje(error.message, 'error');
  }
}

function mostrarTabla() {
  if (productores.length === 0) {
    tabla.innerHTML = '<tr><td colspan="5" class="vacio">Todavía no hay productores registrados</td></tr>';
    return;
  }

  let filas = '';
  for (const p of productores) {
    filas += `
      <tr>
        <td>${escapar(p.nombre)} ${escapar(p.apellido)}</td>
        <td>${escapar(p.identificacion)}</td>
        <td>${escapar(p.telefono) || '-'}</td>
        <td>${escapar(p.correo) || '-'}</td>
        <td class="acciones">
          <a class="boton chico secundario" href="parcelas.html?productor=${p.id_productor}">Parcelas</a>
          <button class="chico secundario" onclick="editar(${p.id_productor})">Editar</button>
          <button class="chico peligro" onclick="eliminar(${p.id_productor})">Eliminar</button>
        </td>
      </tr>`;
  }
  tabla.innerHTML = filas;
}

formulario.addEventListener('submit', async (evento) => {
  evento.preventDefault();
  const datos = leerFormulario(formulario);
  const id = document.getElementById('idProductor').value;

  try {
    if (id) {
      await pedir('/productores/' + id, 'PUT', datos);
      mostrarMensaje('Productor actualizado');
    } else {
      await pedir('/productores', 'POST', datos);
      mostrarMensaje('Productor registrado');
    }
    limpiarFormulario();
    cargarProductores();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
});

function editar(id) {
  const productor = productores.find((p) => p.id_productor === id);
  llenarFormulario(formulario, productor);
  document.getElementById('idProductor').value = id;
  document.getElementById('tituloFormulario').textContent = 'Editar productor';
  btnCancelar.classList.remove('oculto');
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

async function eliminar(id) {
  const productor = productores.find((p) => p.id_productor === id);
  const seguro = confirm(
    `¿Dar de baja a ${productor.nombre} ${productor.apellido}?\n\nSus parcelas también quedarán inactivas. Los análisis se conservan como historial.`
  );
  if (!seguro) return;

  try {
    await pedir('/productores/' + id, 'DELETE');
    mostrarMensaje('Productor dado de baja');
    cargarProductores();
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

function limpiarFormulario() {
  formulario.reset();
  document.getElementById('idProductor').value = '';
  document.getElementById('tituloFormulario').textContent = 'Nuevo productor';
  btnCancelar.classList.add('oculto');
}

btnCancelar.addEventListener('click', limpiarFormulario);

cargarProductores();
