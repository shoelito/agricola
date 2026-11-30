const path = require('node:path');
const express = require('express');
const cors = require('cors');
const rutas = require('./routes');
const { docs } = require('./docs');
const { rutaNoEncontrada, manejadorErrores } = require('./middlewares/errores');
const { registroPeticiones } = require('./middlewares/registro');

const app = express();

// No revelar que el servidor usa Express ni su versión (hallazgo del análisis estático, sonarjs/x-powered-by)
app.disable('x-powered-by');

// Primero: id de petición (X-Request-Id) y log de cada petición, para la depuración en línea
app.use(registroPeticiones);
app.use(cors({ origin: process.env.CORS_ORIGIN || '*' }));
app.use(express.json());

// Frontend: páginas HTML de la carpeta public/ (http://localhost:3000)
app.use(express.static(path.join(__dirname, '..', 'public')));

// Información de la API en JSON
app.get('/api', (req, res) => {
  res.json({ nombre: 'API - Sistema de gestión de análisis de suelos', version: '2.0.0', base: '/api', documentacion: '/api/docs' });
});

// Documentación OpenAPI: /api/docs (interactiva) y /api/openapi.json
app.use('/api', docs);

// Express 5 envía automáticamente los errores de funciones async al manejador de errores.
app.use('/api', rutas);

app.use(rutaNoEncontrada);
app.use(manejadorErrores);

module.exports = app;
