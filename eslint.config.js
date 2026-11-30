/**
 * Análisis estático del código (técnica de evaluación estática del plan de V&V).
 *
 *   npm run lint          -> revisa todo el proyecto
 *   npm run lint:reporte  -> además guarda el resultado en reportes/eslint.html
 *
 * Conjuntos de reglas:
 *   - @eslint/js recommended: errores de programación (variables sin usar, código inalcanzable...)
 *   - eslint-plugin-security: patrones inseguros (rutas dinámicas, regex vulnerables, eval...)
 *   - eslint-plugin-sonarjs: mantenibilidad (complejidad cognitiva, código duplicado, bugs comunes)
 *   - reglas propias del equipo (abajo)
 */
const js = require('@eslint/js');
const globals = require('globals');
const security = require('eslint-plugin-security');
const sonarjs = require('eslint-plugin-sonarjs');

module.exports = [
  { ignores: ['node_modules/**', 'reportes/**', 'entregables/**', 'test-results/**', 'playwright-report/**'] },

  js.configs.recommended,
  security.configs.recommended,
  sonarjs.configs.recommended,

  // Backend, scripts y pruebas (Node.js, CommonJS)
  {
    files: ['**/*.js'],
    languageOptions: {
      ecmaVersion: 2024,
      sourceType: 'commonjs',
      globals: { ...globals.node },
    },
    rules: {
      // Reglas propias del equipo
      eqeqeq: ['error', 'always', { null: 'ignore' }],   // === salvo para comparar con null
      'no-var': 'error',
      'prefer-const': 'error',
      'no-console': 'warn',                               // usar src/utils/logger.js
      complexity: ['warn', 15],                           // complejidad ciclomática por función
      'max-depth': ['warn', 4],                           // anidamiento máximo
      'max-lines-per-function': ['warn', { max: 120, skipComments: true, skipBlankLines: true }],
      'sonarjs/cognitive-complexity': ['warn', 20],

      // Desactivada tras revisión manual (ver informe de análisis estático): sus 19 avisos eran
      // accesos obj[clave] donde la clave sale de constantes del código o de los esquemas de
      // validación, nunca del usuario. Es una regla con muchos falsos positivos conocidos.
      'security/detect-object-injection': 'off',
    },
  },

  // Frontend (navegador, scripts clásicos que comparten funciones globales de api.js)
  {
    files: ['public/**/*.js'],
    languageOptions: {
      sourceType: 'script',
      globals: {
        ...globals.browser,
        pedir: 'readonly', mostrarMensaje: 'readonly', leerFormulario: 'readonly', llenarFormulario: 'readonly',
        escapar: 'readonly', formatoFecha: 'readonly', formatoNumero: 'readonly', formatoGramos: 'readonly',
        parametro: 'readonly', hoy: 'readonly', graficoEvolucion: 'readonly',
      },
    },
    rules: {
      // Las funciones se llaman desde onclick="..." en el HTML
      'no-unused-vars': ['error', { varsIgnorePattern: '^(editar|eliminar|ver|abrir)', vars: 'local' }],
    },
  },

  // api.js y grafico.js definen las funciones compartidas que usan las demás páginas
  {
    files: ['public/js/api.js', 'public/js/grafico.js'],
    rules: {
      'no-redeclare': ['error', { builtinGlobals: false }],
      'no-unused-vars': 'off',
    },
  },

  // Pruebas y scripts de consola
  {
    files: ['test/**/*.js', 'scripts/**/*.js', 'e2e/**/*.js'],
    rules: {
      'no-console': 'off',
      'max-lines-per-function': 'off',
      'sonarjs/no-hardcoded-passwords': 'off',            // credenciales de la BD de pruebas
      'security/detect-non-literal-fs-filename': 'off',
    },
  },
];
