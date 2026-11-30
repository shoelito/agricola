const { Router } = require('express');
const { estadoBaseDeDatos } = require('../db/verificacion');

const router = Router();

/** GET /api/health — verifica que la API y la base de datos respondan. */
router.get('/health', async (req, res) => {
  const estado = await estadoBaseDeDatos();
  res.status(estado.listo ? 200 : 503).json({
    estado: estado.listo ? 'ok' : 'incompleto',
    baseDeDatos: 'conectada',
    esquema: estado.esquema ? 'suelos' : 'no encontrado',
    migracionesPendientes: estado.migracionesPendientes,
  });
});

router.use(require('./productores.routes'));
router.use(require('./parcelas.routes'));
router.use(require('./catalogos.routes'));
router.use(require('./analisis.routes'));
router.use(require('./recomendaciones.routes'));

module.exports = router;
