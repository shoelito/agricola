const { Router } = require('express');
const nutrientes = require('../controllers/nutrientes.controller');
const cultivos = require('../controllers/cultivos.controller');

const router = Router();

router.get('/nutrientes', nutrientes.listar);
router.post('/nutrientes', nutrientes.crear);
router.get('/nutrientes/:id', nutrientes.obtener);
router.put('/nutrientes/:id', nutrientes.actualizar);
router.delete('/nutrientes/:id', nutrientes.eliminar);

router.get('/unidades', nutrientes.listarUnidades);

router.get('/cultivos', cultivos.listar);
router.post('/cultivos', cultivos.crear);
router.get('/cultivos/:id', cultivos.obtener);
router.put('/cultivos/:id', cultivos.actualizar);
router.delete('/cultivos/:id', cultivos.eliminar);

module.exports = router;
