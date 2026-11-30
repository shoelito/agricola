// Página de inicio: muestra los totales y si la API está conectada

async function cargarInicio() {
  try {
    const salud = await pedir('/health');
    document.getElementById('estado').textContent = '✅ API funcionando y base de datos ' + salud.baseDeDatos + '.';
  } catch (error) {
    document.getElementById('estado').textContent = '❌ No se pudo conectar con la API o la base de datos: ' + error.message;
    return;
  }

  try {
    const [productores, parcelas, cultivos, nutrientes] = await Promise.all([
      pedir('/productores'),
      pedir('/parcelas'),
      pedir('/cultivos'),
      pedir('/nutrientes'),
    ]);

    document.getElementById('totalProductores').textContent = productores.length;
    document.getElementById('totalParcelas').textContent = parcelas.length;
    document.getElementById('totalCultivos').textContent = cultivos.length;
    document.getElementById('totalNutrientes').textContent = nutrientes.length;
  } catch (error) {
    mostrarMensaje(error.message, 'error');
  }
}

cargarInicio();
