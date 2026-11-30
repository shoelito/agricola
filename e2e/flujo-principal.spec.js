/**
 * Pruebas E2E: el flujo principal del sistema tal como lo usa un productor o técnico,
 * en un navegador real (Chromium). Cada caso guarda una captura como evidencia.
 */
const path = require('node:path');
const { test, expect } = require('@playwright/test');

const CAPTURAS = path.join(__dirname, '..', 'entregables', 'capturas');
const captura = (page, nombre) => page.screenshot({ path: path.join(CAPTURAS, `${nombre}.png`), fullPage: true });

// Acepta automáticamente los cuadros de confirmación (confirm) del frontend
test.beforeEach(({ page }) => page.on('dialog', (dialogo) => dialogo.accept()));

test.describe.serial('Flujo principal', () => {
  test('CP-45 la página de inicio confirma la conexión y muestra los totales', async ({ page }) => {
    await page.goto('/');
    await expect(page.locator('#estado')).toContainText('API funcionando');
    await expect(page.locator('#totalProductores')).toHaveText('2');
    await captura(page, 'e2e-01-inicio');
  });

  test('CP-46 registra un productor desde el formulario', async ({ page }) => {
    await page.goto('/productores.html');
    await page.fill('#nombre', 'María');
    await page.fill('#apellido', 'Solano Rojas');
    await page.fill('#identificacion', '304440444');
    await page.fill('#telefono', '8777-1234');
    await page.fill('#correo', 'maria.solano@correo.com');
    await page.fill('#direccion', 'Zarcero, Alajuela');
    await page.click('button[type=submit]');
    await expect(page.locator('#mensaje')).toContainText('registrado');
    await expect(page.locator('table')).toContainText('Solano Rojas');
    await captura(page, 'e2e-02-productor-registrado');
  });

  test('CP-47 muestra los errores de validación de la API en pantalla', async ({ page }) => {
    await page.goto('/productores.html');
    await page.fill('#nombre', 'Pedro');
    await page.fill('#apellido', 'Vargas');
    await page.fill('#identificacion', '123');
    await page.click('button[type=submit]');
    await expect(page.locator('#mensaje')).toContainText('al menos 5 caracteres');
    await captura(page, 'e2e-03-validacion-productor');
  });

  test('CP-48 crea una parcela con área y coordenadas para el productor', async ({ page }) => {
    await page.goto('/parcelas.html');
    await page.fill('#nombre_parcela', 'Lote El Roble');
    await page.selectOption('#id_productor', { label: 'María Solano Rojas' });
    await page.fill('#area', '1200');
    await page.fill('#ubicacion', 'Finca Los Solano');
    await page.fill('#coordenadas_gps', '10.1801, -84.3912');
    await page.click('#formParcela button[type=submit]');
    await expect(page.locator('#mensaje')).toContainText('registrada');
    await expect(page.locator('table')).toContainText('Lote El Roble');
    await captura(page, 'e2e-04-parcela-creada');
  });

  test('CP-49 registra dos análisis y el historial muestra tabla y gráficos de evolución', async ({ page }) => {
    await page.goto('/parcelas.html');
    await page.locator('tr', { hasText: 'Lote El Roble' }).getByRole('link', { name: /análisis/i }).click();
    await expect(page.locator('#tituloParcela')).toContainText('Lote El Roble');

    const registrar = async ({ fecha, ph, mo, humedad, fosforo }) => {
      await page.fill('#fecha_analisis', fecha);
      await page.fill('#ph', ph);
      await page.fill('#materia_organica', mo);
      await page.fill('#humedad', humedad);
      await page.fill('#textura', 'Franco arcilloso');
      const fila = page.locator('.fila-nutriente').first();
      await fila.locator('select').selectOption({ label: 'Fósforo (mg/kg)' });
      await fila.locator('input').fill(fosforo);
      await page.click('#formAnalisis button[type=submit]');
      await expect(page.locator('#mensaje')).toContainText('registrado');
    };
    await registrar({ fecha: '2026-05-10', ph: '5.1', mo: '2.4', humedad: '30', fosforo: '8' });
    await registrar({ fecha: '2026-11-15', ph: '5.9', mo: '3.3', humedad: '27', fosforo: '14' });

    await expect(page.locator('#tablaAnalisis tr')).toHaveCount(2);
    await expect(page.locator('.grafico')).toHaveCount(3);
    await expect(page.locator('.grafico-punto.fuera').first()).toBeVisible(); // pH 5.1 fuera del rango 5.5 - 7.0
    await expect(page.locator('.grafico-nota').first()).toContainText('1 de 2 análisis fuera del rango');
    await captura(page, 'e2e-05-historial-y-graficos');
  });

  test('CP-50 genera una recomendación con vista previa del cálculo', async ({ page }) => {
    await page.goto('/parcelas.html');
    await page.locator('tr', { hasText: 'Lote El Roble' }).getByRole('link', { name: /análisis/i }).click();
    await page.locator('#tablaAnalisis tr').first().getByRole('link', { name: 'Ver' }).click();

    await page.fill('#gramos_fertilizante', '50');
    await page.fill('#m2_base', '10');
    await expect(page.locator('#vistaPrevia')).toContainText(/6\s000 g/); // separador de miles según el idioma del navegador
    await captura(page, 'e2e-06-vista-previa-calculo');

    await page.fill('#descripcion', 'Aplicar antes de la siembra');
    await page.click('#formRecomendacion button[type=submit]');
    await expect(page.locator('#mensaje')).toContainText('Recomendación generada');
    await expect(page.locator('#listaRecomendaciones')).toContainText('Aplicar 6000 g (6 kg) de fertilizante');
    await captura(page, 'e2e-07-recomendacion-generada');
  });

  test('CP-51 registra un nutriente eligiendo la unidad del catálogo', async ({ page }) => {
    await page.goto('/catalogos.html');
    await page.fill('#formNutriente #nombre', 'Boro (B)');
    await page.selectOption('#unidad_medida', 'mg/kg');
    await page.click('#formNutriente button[type=submit]');
    await expect(page.locator('#mensaje')).toContainText('Nutriente registrado');
    await expect(page.locator('#tablaNutrientes')).toContainText('Boro (B)');
    await captura(page, 'e2e-08-catalogos-nutriente');
  });

  test('CP-52 la documentación interactiva de la API (Swagger) está disponible', async ({ page }) => {
    await page.goto('/api/docs/');
    await expect(page.locator('.swagger-ui .title')).toContainText('Sistema de gestión de análisis de suelos');
    await captura(page, 'e2e-09-swagger');
  });
});
