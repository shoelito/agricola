# Sistema de gestión de análisis de suelos

API REST hecha con **Node.js + Express + PostgreSQL**, con su frontend en `public/`, para el proyecto
"Diseño e implementación de un sistema de información para la gestión de análisis
de suelos orientado a la agricultura de precisión".

## Requisitos

- Node.js 20 o superior
- La base de datos PostgreSQL del proyecto (`analisis_suelos`, esquema `suelos`)

## Instalación

```powershell
npm install
copy .env.example .env     # luego poner la contraseña de la base de datos
npm run db:check           # verifica la conexión y si faltan migraciones
npm run db:migrar          # aplica las migraciones de este proyecto (solo la primera vez)
npm run dev                # inicia en http://localhost:3000 (se reinicia al guardar)
```

| Script | Qué hace |
|---|---|
| `npm run dev` | Inicia la API y el frontend, y los reinicia al guardar cambios |
| `npm start` | Inicia la API (modo normal) |
| `npm run db:check` | Verifica la conexión, que exista el esquema `suelos` y que no falten migraciones |
| `npm run db:migrar` | Aplica las migraciones de `src/db/migraciones/`. Se puede ejecutar varias veces |
| `npm run debug` | Inicia la API con el depurador de Node.js (conectarse desde VS Code, ver `.vscode/launch.json`) |
| `npm run lint` | Análisis estático con ESLint (reglas recomendadas, seguridad y SonarJS) |
| `npm test` | Pruebas unitarias (cálculos, conversiones y que todas las rutas estén en `openapi.yaml`) |
| `npm run test:integracion` | Pruebas de integración y de contrato contra la base de pruebas |
| `npm run test:cobertura` | Unitarias + integración con reporte de cobertura |
| `npm run test:e2e` | Pruebas E2E del frontend con Playwright (guarda capturas en `entregables/capturas`) |

## Verificación y pruebas

Las pruebas de integración y E2E **no usan la base real** (no admite borrados): usan una copia
en Docker que se recrea desde `test/fixtures/base_suelos.sql` antes de cada archivo de pruebas.

```powershell
docker compose -f docker-compose.pruebas.yml up -d   # base de pruebas (puerto 55433)
npx playwright install chromium                      # solo la primera vez
npm run lint
npm test
npm run test:integracion
npm run test:e2e
node scripts/evidencias.js                           # regenera capturas y reportes de evidencia
docker compose -f docker-compose.pruebas.yml down
```

Registros (depuración en línea): `LOG_LEVEL` = `debug` | `info` | `warn` | `error` y
`LOG_FORMAT` = `texto` | `json`. Cada respuesta trae la cabecera `X-Request-Id`, que aparece en
los registros; los errores 500 la devuelven en el cuerpo (`id_peticion`) para poder rastrearlos.

Los entregables del curso (documento, presentación, capturas y reportes) están en `entregables/`.

> La estructura de la base de datos la mantiene quien la diseñó. Este proyecto **no crea ni
> borra tablas**: solo aplica sus migraciones, que agregan cosas sin tocar los datos.

## Frontend

La interfaz está en la carpeta `public/` (HTML, CSS y JavaScript sin frameworks) y la sirve
la misma API. Con `npm run dev` encendido, abrir **http://localhost:3000**.

| Página | Qué hace |
|---|---|
| `index.html` | Inicio: totales y estado de la conexión |
| `productores.html` | Registrar, editar y dar de baja productores |
| `parcelas.html` | Parcelas con filtro por productor |
| `analisis.html?parcela=1` | Historial de análisis de una parcela y formulario con nutrientes |
| `detalle-analisis.html?id=1` | Resultados del análisis y recomendaciones de fertilización (con vista previa del cálculo) |
| `catalogos.html` | Cultivos (con su dosis) y nutrientes |

`public/js/api.js` tiene las funciones compartidas (`pedir()` para llamar a la API, mensajes y
formatos de fecha y números). Cada página tiene su propio archivo `.js`.

## Documentación de la API (OpenAPI / Swagger)

Con la API encendida:

- **http://localhost:3000/api/docs**: documentación interactiva (Swagger UI). Muestra cada
  endpoint con sus campos, ejemplos y errores, y permite probarlo con **Try it out**.
- **http://localhost:3000/api/openapi.json**: la especificación en JSON, para importarla en
  Postman, Insomnia o Bruno (*Import → Link*), o para generar tipos con `openapi-typescript`.

La especificación está en [`openapi.yaml`](openapi.yaml). **Si se agrega o cambia un endpoint,
hay que actualizar ese archivo.** `npm test` falla si una ruta no está documentada o si el
archivo documenta una ruta que no existe.

## Base de datos

La API trabaja sobre el esquema `suelos`. Cómo se relaciona lo que ve el frontend con las tablas:

| La API expone | Se guarda en |
|---|---|
| Productor (`apellido`) | `productor` (`apellidos`) |
| Parcela (`nombre_parcela`, `ubicacion`, `area` en m², `coordenadas_gps`) | `parcela` (`nombre`, `ubicacion_textual`, `area` + `id_unidad_area`, `latitud` / `longitud`) |
| Análisis | `muestra_suelo` (se crea sola) + `analisis_suelo` |
| `ph`, `materia_organica`, `humedad`, `textura` y `detalles` del análisis | `resultado_analisis`, una fila por parámetro |
| Nutrientes | `parametro_suelo` (sin los 4 parámetros base anteriores) |
| Cultivo (`nombre_cultivo`, `requerimientos_suelo`, `ciclo_produccion`) | `cultivo` (`nombre`, `descripcion`, `ciclo_dias`) |
| Recomendación (`cantidad_fertilizante_g`) | `recomendacion` + `detalle_recomendacion` (dosis en kg/ha) |

### Reglas que impone la base (y cómo responde la API)

- **No se borra nada.** Los `DELETE` hacen baja lógica:
  - productor → `inactivo`, y sus parcelas quedan inactivas;
  - parcela → `inactiva`;
  - cultivo y nutriente → `activo = false`;
  - análisis → `anulado`;
  - recomendación → `anulada`.

  Los listados no muestran lo dado de baja; con `?incluir_inactivos=true` sí. Para reactivar
  un registro se usa `PUT` con su estado.
- **Los resultados de un análisis no se pueden quitar**, solo corregir. Un análisis `validado`
  o `anulado` ya no se puede modificar (409).
- **Valores únicos**, aunque el registro esté dado de baja (409):
  - la identificación y el correo del productor;
  - el nombre + variedad del cultivo;
  - el nombre de la parcela dentro de cada productor;
  - el código de muestra dentro de cada parcela.
- **Fechas:** la del análisis no puede ser futura ni anterior al muestreo (400).
- **Auditoría:** cada cambio queda en `historial_cambios` con el usuario `APP_ID_USUARIO` del `.env`.

### Migraciones de este proyecto

| Migración | Qué hace |
|---|---|
| `001_dosis_cultivo.sql` | Agrega a `cultivo` las columnas opcionales `gramos_fertilizante` y `m2_base` (dosis "X g por cada X m²") |

## Recomendaciones de fertilización

```
cantidad (g) = (área de la parcela en m² / m2_base) × gramos_fertilizante
```

Ejemplo: una parcela de 500 m² con una dosis de 50 g por cada 10 m² da
(500 / 10) × 50 = **2500 g (2.5 kg)**.

La dosis se toma de lo que se envíe en la petición (`gramos_fertilizante` y `m2_base`).
Si no se envía, se usa la dosis configurada en el cultivo (`id_cultivo`). La recomendación
se guarda como `emitida`, con una justificación del cálculo y la dosis en kg/ha
(1 g/m² = 10 kg/ha).

## Estructura

```
├── openapi.yaml                  documentación de la API (OpenAPI 3)
├── public/                       frontend (HTML, CSS y JS)
├── scripts/db.js                 db:check y db:migrar
├── src/
│   ├── server.js                 arranque del servidor
│   ├── app.js                    configuración de Express
│   ├── docs.js                   publica /api/docs y /api/openapi.json
│   ├── db/
│   │   ├── pool.js               conexión, esquema suelos y transacciones con auditoría
│   │   ├── referencias.js        consultas a catálogos (unidades, parámetros base)
│   │   ├── verificacion.js       estado de la BD y migraciones pendientes
│   │   └── migraciones/          cambios de este proyecto sobre la BD
│   ├── routes/                   definición de endpoints
│   ├── controllers/              lógica de cada endpoint
│   ├── services/                 cálculo de recomendaciones
│   ├── middlewares/errores.js    respuestas de error uniformes
│   └── utils/                    validación y conversiones
└── test/                         pruebas (node --test)
```

## Endpoints

Todas las rutas empiezan con `/api`. El detalle de cada campo está en `/api/docs`.

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Estado de la API, la BD y las migraciones |
| GET / POST | `/productores` | Listar / registrar productores |
| GET / PUT / DELETE | `/productores/:id` | Ver / actualizar / dar de baja un productor |
| GET | `/productores/:id/parcelas` | Parcelas de un productor |
| GET / POST | `/parcelas` | Listar (filtro opcional `?id_productor=1`) / crear |
| GET / PUT / DELETE | `/parcelas/:id` | Ver / actualizar / dar de baja una parcela |
| GET | `/parcelas/:id/analisis` | **Historial** de análisis de la parcela (más reciente primero) |
| POST | `/parcelas/:id/analisis` | Registrar un análisis con sus nutrientes |
| GET | `/analisis/:id` | Análisis con resultados y recomendaciones |
| PUT / DELETE | `/analisis/:id` | Actualizar / anular un análisis |
| GET / POST | `/analisis/:id/recomendaciones` | Listar / **generar** recomendaciones |
| GET / DELETE | `/recomendaciones/:id` | Ver / anular una recomendación |
| GET / POST | `/nutrientes` | Catálogo de nutrientes |
| GET / PUT / DELETE | `/nutrientes/:id` | |
| GET | `/unidades` | Unidades de medida válidas (filtro opcional `?magnitud=`) |
| GET / POST | `/cultivos` | Catálogo de cultivos (con su dosis) |
| GET / PUT / DELETE | `/cultivos/:id` | `GET` incluye los requerimientos de suelo del cultivo |

### Ejemplos

Registrar un productor (`POST /api/productores`):

```json
{ "nombre": "Ana", "apellido": "Mora", "identificacion": "205550555",
  "telefono": "8888-1111", "correo": "ana@correo.com", "direccion": "San Carlos" }
```

Crear una parcela (`POST /api/parcelas`):

```json
{ "nombre_parcela": "Lote Sur", "ubicacion": "Finca La Esperanza",
  "area": 500, "coordenadas_gps": "10.3236, -84.4271", "id_productor": 1 }
```

Registrar un análisis (`POST /api/parcelas/1/analisis`). Los `id_nutriente` salen de `GET /api/nutrientes`:

```json
{
  "fecha_analisis": "2026-10-01",
  "ph": 6.1, "materia_organica": 3.2, "textura": "Franco", "humedad": 25,
  "observaciones": "Muestra tomada a 20 cm",
  "detalles": [
    { "id_nutriente": 5, "valor": "0.2" },
    { "id_nutriente": 6, "valor": "10" }
  ]
}
```

Generar una recomendación (`POST /api/analisis/1/recomendaciones`). Hay dos formas:

```json
{ "gramos_fertilizante": 50, "m2_base": 10 }
```

```json
{ "id_cultivo": 1, "insumo_sugerido": "Fórmula 10-30-10", "descripcion": "Aplicar antes de la siembra" }
```

### Errores

Todas las respuestas de error tienen la forma `{ "error": "mensaje", "detalles": [...] }`.

| Código | Cuándo |
|---|---|
| 400 | Datos inválidos o faltantes, fechas inválidas, id mal formado, JSON inválido |
| 404 | El registro no existe |
| 409 | Valor duplicado, análisis validado/anulado, intento de quitar un resultado |
| 500 | Error inesperado (si dice "estructura esperada", ejecutar `npm run db:check`) |
| 503 | La base de datos no responde, o faltan migraciones (`/api/health`) |
