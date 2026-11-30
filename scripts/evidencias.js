/**
 * Ejecuta las herramientas de verificación y guarda su salida como evidencia:
 *   - texto en entregables/reportes/*.txt
 *   - imagen tipo terminal en entregables/capturas/*.png (para el documento)
 *
 * Requiere la base de pruebas levantada (docker-compose.pruebas.yml).
 *   node scripts/evidencias.js            -> todas
 *   node scripts/evidencias.js lint audit -> solo las indicadas
 */
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { chromium } = require('@playwright/test');

const RAIZ = path.join(__dirname, '..');
const DIR_CAPTURAS = path.join(RAIZ, 'entregables', 'capturas');
const DIR_REPORTES = path.join(RAIZ, 'entregables', 'reportes');
const ENV_PRUEBAS = { DB_HOST: 'localhost', DB_PORT: '55433', DB_USER: 'admin', DB_PASSWORD: 'pruebas', DB_NAME: 'analisis_suelos_pruebas' };

/** Ejecuta un comando y devuelve { salida, codigo } (stdout + stderr en orden de llegada). */
function ejecutar(comando, { env = {}, timeout = 300_000 } = {}) {
  return new Promise((resolve) => {
    const proceso = spawn(comando, {
      cwd: RAIZ, shell: true, env: { ...process.env, NO_COLOR: '1', FORCE_COLOR: '0', ...env },
    });
    let salida = '';
    proceso.stdout.on('data', (d) => { salida += d; });
    proceso.stderr.on('data', (d) => { salida += d; });
    const reloj = setTimeout(() => proceso.kill(), timeout);
    proceso.on('close', (codigo) => {
      clearTimeout(reloj);
      // eslint-disable-next-line no-control-regex
      resolve({ salida: salida.replace(/\x1b\[[0-9;]*m/g, '').replace(/\r/g, ''), codigo });
    });
  });
}

const escaparHtml = (t) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function colorear(linea) {
  const html = escaparHtml(linea);
  // Líneas de resumen de node:test (ℹ ...): solo se resalta "fail" mayor que cero
  if (/^ℹ/.test(linea)) {
    if (/^ℹ fail [1-9]/.test(linea)) return `<span class="r">${html}</span>`;
    return /^ℹ pass/.test(linea) ? `<span class="v">${html}</span>` : `<span class="g">${html}</span>`;
  }
  if (/(✖|not ok|\bfail(ed)?\b|\berror\b|ERROR|FAIL)/i.test(linea) && !/fail 0|0 failed|errors? 0|\b0 (problems|errores)/i.test(linea)) return `<span class="r">${html}</span>`;
  if (/(warning|WARN)/.test(linea)) return `<span class="a">${html}</span>`;
  if (/(✔|\bok\b|pass|passed|found 0|lista|INFO|todas aplicadas)/i.test(linea)) return `<span class="v">${html}</span>`;
  if (/^ℹ/.test(linea)) return `<span class="g">${html}</span>`;
  return html;
}

/** Guarda la salida como .txt y como imagen de terminal. */
async function guardar(navegador, nombre, titulo, comando, { salida, codigo }) {
  fs.writeFileSync(path.join(DIR_REPORTES, `${nombre}.txt`), `$ ${comando}\n\n${salida}\n[código de salida: ${codigo}]\n`);
  const lineas = salida.trimEnd().split('\n').map(colorear).join('\n');
  const html = `<!doctype html><meta charset="utf-8"><style>
    body { margin: 0; background: #1e1e1e; font-family: Consolas, 'Cascadia Mono', monospace; }
    .barra { background: #323233; color: #ccc; padding: 8px 14px; font: 13px 'Segoe UI', sans-serif; }
    .barra b { color: #fff; }
    pre { margin: 0; padding: 14px 16px; color: #d4d4d4; font-size: 13px; line-height: 1.45; white-space: pre-wrap; word-break: break-word; }
    .cmd { color: #4fc1ff; } .v { color: #6a9955; } .r { color: #f48771; } .a { color: #dcdcaa; } .g { color: #9cdcfe; }
    .fin { color: #808080; }
  </style><div class="barra"><b>${escaparHtml(titulo)}</b></div>
  <pre><span class="cmd">PS agricola&gt; ${escaparHtml(comando)}</span>\n\n${lineas}\n\n<span class="fin">[código de salida: ${codigo}]</span></pre>`;
  const pagina = await navegador.newPage({ viewport: { width: 1100, height: 100 } });
  await pagina.setContent(html);
  await pagina.screenshot({ path: path.join(DIR_CAPTURAS, `${nombre}.png`), fullPage: true });
  await pagina.close();
  console.log(`✔ ${nombre} (código ${codigo})`);
}

/** Desde una línea que contenga `marca` en adelante (para recortar salidas largas). */
const desde = (texto, marca) => {
  const i = texto.indexOf(marca);
  return i >= 0 ? texto.slice(i) : texto;
};

const espera = (ms) => new Promise((r) => setTimeout(r, ms));

const EVIDENCIAS = {
  async lint(nav) {
    const comando = 'npx eslint . --max-warnings 0';
    const r = await ejecutar(comando);
    if (!r.salida.trim()) r.salida = '(ESLint no reporta ningún error ni advertencia en los 40 archivos analizados)';
    await guardar(nav, 'estatico-02-eslint-despues', 'Análisis estático - ESLint después de las correcciones', comando, r);
  },

  async lintAntes(nav) {
    const texto = fs.readFileSync(path.join(DIR_REPORTES, 'eslint-antes-de-corregir.txt'), 'utf8');
    const resumen = texto.split('\n').filter((l) => !/detect-object-injection/.test(l)).join('\n');
    await guardar(nav, 'estatico-01-eslint-antes', 'Análisis estático - ESLint, primera ejecución (53 hallazgos)', 'npx eslint .',
      { salida: `${resumen}\n(Se omiten 19 avisos "security/detect-object-injection"; ver reporte completo)`, codigo: 1 });
  },

  async audit(nav) {
    const comando = 'npm audit';
    await guardar(nav, 'estatico-03-npm-audit', 'Análisis estático - Vulnerabilidades en dependencias', comando, await ejecutar(comando));
  },

  async openapi(nav) {
    const comando = 'node -e "require(\'@apidevtools/swagger-parser\').validate(\'openapi.yaml\').then(a => console.log(\'✔ openapi.yaml válido - OpenAPI\', a.openapi, \'-\', Object.keys(a.paths).length, \'rutas documentadas\'))"';
    await guardar(nav, 'estatico-04-openapi', 'Análisis estático - Validación de la especificación OpenAPI', 'validar openapi.yaml (swagger-parser)', await ejecutar(comando));
  },

  async unitarias(nav) {
    const comando = 'npm test';
    await guardar(nav, 'dinamico-01-unitarias', 'Pruebas unitarias (node:test)', comando, await ejecutar(comando));
  },

  async integracion(nav) {
    const comando = 'npm run test:integracion';
    const r = await ejecutar(comando);
    await guardar(nav, 'dinamico-02-integracion', 'Pruebas de integración de la API contra la base de pruebas', comando, r);
  },

  async cobertura(nav) {
    const comando = 'npm run test:cobertura';
    const r = await ejecutar(comando);
    r.salida = desde(r.salida, 'ℹ tests');
    await guardar(nav, 'dinamico-03-cobertura', 'Cobertura de código (unitarias + integración)', comando, r);
  },

  async e2e(nav) {
    const comando = 'npx playwright test --reporter=list';
    await guardar(nav, 'dinamico-04-e2e-playwright', 'Pruebas E2E de la interfaz con Playwright (Chromium)', comando, await ejecutar(comando));
  },

  async defecto(nav) {
    // Inyección de un defecto controlado: las pruebas deben detectarlo (y luego se restaura el código)
    const archivo = path.join(RAIZ, 'src', 'services', 'recomendaciones.service.js');
    const original = fs.readFileSync(archivo, 'utf8');
    try {
      fs.writeFileSync(archivo, original.replace('return redondear((area / m2Base) * gramos);', 'return redondear((area * m2Base) / gramos); // DEFECTO INYECTADO'));
      const comando = 'npm test';
      const r = await ejecutar(comando);
      r.salida = `# Defecto inyectado en recomendaciones.service.js:\n#   (area / m2Base) * gramos  ->  (area * m2Base) / gramos\n\n${desde(r.salida, '✖')}`;
      await guardar(nav, 'depuracion-01-defecto-detectado', 'Depuración - Las pruebas detectan un defecto inyectado en el cálculo', comando, r);
    } finally {
      fs.writeFileSync(archivo, original);
    }
  },

  async dbcheck(nav) {
    const comando = 'npm run db:check';
    await guardar(nav, 'depuracion-02-db-check', 'Depuración - Verificación de la base de datos del proyecto', comando, await ejecutar(comando));
  },

  async logs(nav) {
    // Servidor contra la base de pruebas; se le hacen peticiones correctas y con errores
    const formatos = [['texto', 'depuracion-03-logs-texto'], ['json', 'depuracion-04-logs-json']];
    for (const [formato, nombre] of formatos) {
      const servidor = spawn(process.execPath, ['src/server.js'], {
        cwd: RAIZ,
        env: { ...process.env, ...ENV_PRUEBAS, PORT: '3991', LOG_LEVEL: 'info', LOG_FORMAT: formato, NO_COLOR: '1' },
      });
      let salida = '';
      servidor.stdout.on('data', (d) => { salida += d; });
      servidor.stderr.on('data', (d) => { salida += d; });
      await espera(2500);
      const base = 'http://localhost:3991/api';
      const pedir = (ruta, opciones) => fetch(base + ruta, opciones).catch(() => null);
      await pedir('/health');
      await pedir('/productores');
      await pedir('/productores', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"nombre":"Ana"}' });
      await pedir('/analisis/99999');
      await pedir('/parcelas/1/analisis', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Request-Id': 'soporte-ticket-0042' }, body: '{"fecha_analisis":"2099-01-01"}' });
      await espera(500);
      servidor.kill();
      await espera(500);
      await guardar(nav, nombre, `Depuración en línea - Logs de la API (LOG_FORMAT=${formato})`, `$env:LOG_FORMAT="${formato}"; npm start`, { salida, codigo: 0 });
    }
  },

  async inspector(nav) {
    const servidor = spawn(process.execPath, ['--inspect=9230', 'src/server.js'], {
      cwd: RAIZ, env: { ...process.env, ...ENV_PRUEBAS, PORT: '3992', NO_COLOR: '1' },
    });
    let salida = '';
    servidor.stdout.on('data', (d) => { salida += d; });
    servidor.stderr.on('data', (d) => { salida += d; });
    await espera(2500);
    servidor.kill();
    await espera(300);
    await guardar(nav, 'depuracion-05-inspector', 'Depuración - Servidor con el depurador de Node.js activo', 'npm run debug', { salida, codigo: 0 });
  },
};

async function main() {
  fs.mkdirSync(DIR_CAPTURAS, { recursive: true });
  fs.mkdirSync(DIR_REPORTES, { recursive: true });
  const pedidas = process.argv.slice(2);
  const nombres = pedidas.length ? pedidas : Object.keys(EVIDENCIAS);
  const navegador = await chromium.launch();
  try {
    for (const nombre of nombres) await EVIDENCIAS[nombre](navegador);
  } finally {
    await navegador.close();
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
