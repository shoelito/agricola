// Funciones compartidas por todas las páginas

const API = '/api';

// Hace una petición a la API y devuelve el JSON.
// Si la API responde con error, lanza un Error con el mensaje que mandó el backend.
async function pedir(ruta, metodo = 'GET', datos = null) {
  const opciones = { method: metodo, headers: {} };

  if (datos !== null) {
    opciones.headers['Content-Type'] = 'application/json';
    opciones.body = JSON.stringify(datos);
  }

  const respuesta = await fetch(API + ruta, opciones);

  // 204 = se borró bien, no trae contenido
  if (respuesta.status === 204) {
    return null;
  }

  const json = await respuesta.json();

  if (!respuesta.ok) {
    let texto = json.error || 'Ocurrió un error';
    if (json.detalles && json.detalles.length > 0) {
      texto += ': ' + json.detalles.join(', ');
    }
    throw new Error(texto);
  }

  return json;
}

// Muestra un mensaje arriba de la página (tipo = 'exito' o 'error')
function mostrarMensaje(texto, tipo = 'exito') {
  const caja = document.getElementById('mensaje');
  caja.textContent = texto;
  caja.className = tipo;
  window.scrollTo({ top: 0, behavior: 'smooth' });

  if (tipo === 'exito') {
    setTimeout(() => {
      caja.className = '';
    }, 3000);
  }
}

// Lee los campos de un formulario y los devuelve como objeto.
// Los campos vacíos se mandan como null para que el backend los limpie.
function leerFormulario(formulario) {
  const datos = {};
  const campos = new FormData(formulario);
  for (const [nombre, valor] of campos.entries()) {
    datos[nombre] = valor.trim() === '' ? null : valor.trim();
  }
  return datos;
}

// Llena un formulario con los datos de un registro (para editar)
function llenarFormulario(formulario, registro) {
  for (const campo of formulario.elements) {
    if (campo.name && registro[campo.name] !== undefined) {
      campo.value = registro[campo.name] ?? '';
    }
  }
}

// Evita que se inyecte HTML al mostrar texto que viene de la base de datos
function escapar(texto) {
  if (texto === null || texto === undefined) return '';
  return String(texto)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

// Lee un parámetro de la URL, por ejemplo ?id=3
function parametro(nombre) {
  return new URLSearchParams(window.location.search).get(nombre);
}

// 1234.5 -> "1 234,5"
function formatoNumero(numero) {
  if (numero === null || numero === undefined) return '-';
  return Number(numero).toLocaleString('es-CR');
}

// Gramos a texto legible: 2500 -> "2 500 g (2,5 kg)"
function formatoGramos(gramos) {
  if (gramos === null || gramos === undefined) return '-';
  if (gramos >= 1000) {
    return formatoNumero(gramos) + ' g (' + formatoNumero(gramos / 1000) + ' kg)';
  }
  return formatoNumero(gramos) + ' g';
}

// "2026-09-10" -> "10/09/2026"
function formatoFecha(fecha) {
  if (!fecha) return '-';
  const [anio, mes, dia] = fecha.split('-');
  return `${dia}/${mes}/${anio}`;
}

// Fecha de hoy en formato AAAA-MM-DD (para los input type="date")
function hoy() {
  const fecha = new Date();
  const mes = String(fecha.getMonth() + 1).padStart(2, '0');
  const dia = String(fecha.getDate()).padStart(2, '0');
  return `${fecha.getFullYear()}-${mes}-${dia}`;
}

// Marca en el menú la página en la que estamos
document.addEventListener('DOMContentLoaded', () => {
  const pagina = document.body.dataset.pagina;
  const enlace = document.querySelector(`nav a[data-pagina="${pagina}"]`);
  if (enlace) enlace.classList.add('activo');
});
