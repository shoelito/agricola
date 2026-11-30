const { Router } = require('express');
const parcelas = require('../controllers/parcelas.controller');

const router = Router();
router.get('/parcelas', parcelas.listar); // filtro opcional: ?id_productor=1
router.post('/parcelas', parcelas.crear);
router.get('/parcelas/:id', parcelas.obtener);
router.put('/parcelas/:id', parcelas.actualizar);
router.delete('/parcelas/:id', parcelas.eliminar);

module.exports = router;
