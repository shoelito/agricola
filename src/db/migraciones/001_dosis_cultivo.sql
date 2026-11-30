-- =============================================================
-- 001 - Dosis de fertilizante por cultivo
--
-- Agrega a suelos.cultivo la dosis que usa el cálculo de recomendaciones:
--   "gramos_fertilizante g por cada m2_base m²"
-- Ambas columnas son opcionales y van juntas (las dos con valor o las dos vacías).
-- No modifica datos existentes. Se puede ejecutar varias veces.
-- =============================================================

ALTER TABLE suelos.cultivo
    ADD COLUMN IF NOT EXISTS gramos_fertilizante NUMERIC(10,2),
    ADD COLUMN IF NOT EXISTS m2_base             NUMERIC(10,2);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'ck_cultivo_dosis' AND conrelid = 'suelos.cultivo'::regclass
    ) THEN
        ALTER TABLE suelos.cultivo ADD CONSTRAINT ck_cultivo_dosis CHECK (
            (gramos_fertilizante IS NULL OR gramos_fertilizante > 0)
            AND (m2_base IS NULL OR m2_base > 0)
            AND ((gramos_fertilizante IS NULL) = (m2_base IS NULL))
        );
    END IF;
END $$;

COMMENT ON COLUMN suelos.cultivo.gramos_fertilizante IS 'Gramos de fertilizante que se aplican por cada m2_base m² (dosis de referencia del cultivo)';
COMMENT ON COLUMN suelos.cultivo.m2_base IS 'Metros cuadrados a los que corresponde gramos_fertilizante';
