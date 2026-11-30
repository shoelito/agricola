const { Router } = require('express');
const productores = require('../controllers/productores.controller');
const parcelas = require('../controllers/parcelas.controller');

const router = Router();
router.get('/productores', productores.listar);
router.post('/productores', productores.crear);
router.get('/productores/:id', productores.obtener);
router.put('/productores/:id', productores.actualizar);
router.delete('/productores/:id', productores.eliminar);
router.get('/productores/:id/parcelas', parcelas.listarDeProductor);

module.exports = router;
