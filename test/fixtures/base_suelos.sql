-- Copia de la base del proyecto (esquema suelos) para las pruebas de integración y E2E.
-- Generada con: pg_dump --no-owner --no-privileges --inserts (sin comandos de psql).
-- Contiene solo los datos ficticios de demostración.
--
-- PostgreSQL database dump
--


-- Dumped from database version 17.12 (Debian 17.12-1.pgdg13+1)
-- Dumped by pg_dump version 17.12 (Debian 17.12-1.pgdg13+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: demostracion; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA demostracion;


--
-- Name: suelos; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA suelos;


--
-- Name: esperar_error(text, text, text); Type: FUNCTION; Schema: demostracion; Owner: -
--

CREATE FUNCTION demostracion.esperar_error(p_nombre text, p_sql text, p_sqlstate text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE v_estado text; v_msg text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION 'La operación debía fallar y se permitió' USING ERRCODE = 'P0999';   -- revierte lo ejecutado
  EXCEPTION WHEN OTHERS THEN
    v_estado := SQLSTATE; v_msg := SQLERRM;
  END;
  PERFORM demostracion.registrar(p_nombre, 'rechazo esperado', v_estado = p_sqlstate,
                                 p_sqlstate, v_estado, v_msg, p_sql);
END $$;


--
-- Name: esperar_permitido(text, text, text); Type: FUNCTION; Schema: demostracion; Owner: -
--

CREATE FUNCTION demostracion.esperar_permitido(p_nombre text, p_rol text, p_sql text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE v_estado text; v_msg text;
BEGIN
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', p_rol);
    EXECUTE p_sql;
    RAISE EXCEPTION 'Operación permitida' USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    v_estado := SQLSTATE; v_msg := SQLERRM;
  END;
  PERFORM demostracion.registrar(p_nombre, 'permiso (' || p_rol || ')', v_estado = 'P0999', NULL,
          NULLIF(v_estado, 'P0999'), v_msg, p_sql);
END $$;


--
-- Name: esperar_verdadero(text, text); Type: FUNCTION; Schema: demostracion; Owner: -
--

CREATE FUNCTION demostracion.esperar_verdadero(p_nombre text, p_sql text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE v boolean;
BEGIN
  EXECUTE p_sql INTO v;
  PERFORM demostracion.registrar(p_nombre, 'condición', COALESCE(v, false), NULL, NULL,
          CASE WHEN v THEN 'Condición cumplida' ELSE 'Condición no cumplida' END, p_sql);
END $$;


--
-- Name: registrar(text, text, boolean, text, text, text, text); Type: FUNCTION; Schema: demostracion; Owner: -
--

CREATE FUNCTION demostracion.registrar(p_nombre text, p_tipo text, p_ok boolean, p_esperado text, p_obtenido text, p_detalle text, p_sql text) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
  INSERT INTO demostracion.resultado_pruebas
         (prueba, tipo, resultado, codigo_esperado, codigo_obtenido, detalle, consulta_sql)
  VALUES (p_nombre, p_tipo, CASE WHEN p_ok THEN 'OK' ELSE 'FALLO' END, p_esperado, p_obtenido, p_detalle, p_sql);
  IF p_ok THEN RAISE NOTICE 'OK    | %', p_nombre;
  ELSE RAISE WARNING 'FALLO | % -> %', p_nombre, p_detalle; END IF;
END $$;


--
-- Name: fn_auditar(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_auditar() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'suelos', 'pg_temp'
    AS $$
DECLARE
  v_pk   text := TG_ARGV[0];
  v_old  jsonb;
  v_new  jsonb;
  v_cols text;
  v_id   text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_new := to_jsonb(NEW) - 'hash_contrasena';
    v_id  := v_new ->> v_pk;
    INSERT INTO historial_cambios (id_usuario, entidad, id_registro, accion, resumen, datos_nuevos)
    VALUES (fn_usuario_sesion(), TG_TABLE_NAME, v_id, 'INSERT', 'Registro creado', v_new);
  ELSIF TG_OP = 'UPDATE' THEN
    v_old := to_jsonb(OLD) - 'hash_contrasena';
    v_new := to_jsonb(NEW) - 'hash_contrasena';
    v_id  := v_new ->> v_pk;
    SELECT string_agg(n.key, ', ' ORDER BY n.key) INTO v_cols
      FROM jsonb_each(v_new) n
     WHERE n.key <> 'fecha_actualizacion'
       AND v_old -> n.key IS DISTINCT FROM n.value;
    IF v_cols IS NOT NULL THEN
      INSERT INTO historial_cambios (id_usuario, entidad, id_registro, accion, resumen, datos_anteriores, datos_nuevos)
      VALUES (fn_usuario_sesion(), TG_TABLE_NAME, v_id, 'UPDATE', 'Columnas modificadas: ' || v_cols, v_old, v_new);
    END IF;
  ELSE
    v_old := to_jsonb(OLD) - 'hash_contrasena';
    v_id  := v_old ->> v_pk;
    INSERT INTO historial_cambios (id_usuario, entidad, id_registro, accion, resumen, datos_anteriores)
    VALUES (fn_usuario_sesion(), TG_TABLE_NAME, v_id, 'DELETE', 'Registro eliminado', v_old);
  END IF;
  RETURN NULL;
END $$;


--
-- Name: fn_bloquear_borrado(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_bloquear_borrado() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION 'Borrado físico no permitido en %. Use baja lógica (estado/activo) o anule el registro.', TG_TABLE_NAME
    USING ERRCODE = 'P0001';
END $$;


--
-- Name: fn_historial_inmutable(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_historial_inmutable() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION 'historial_cambios es de solo inserción.' USING ERRCODE = 'P0001';
END $$;


--
-- Name: fn_productor_sesion(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_productor_sesion() RETURNS integer
    LANGUAGE sql STABLE
    AS $$ SELECT NULLIF(current_setting('app.id_productor', true), '')::integer $$;


--
-- Name: fn_tecnico_sesion(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_tecnico_sesion() RETURNS integer
    LANGUAGE sql STABLE
    AS $$ SELECT NULLIF(current_setting('app.id_tecnico', true), '')::integer $$;


--
-- Name: fn_touch(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_touch() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  NEW.fecha_actualizacion := now();
  RETURN NEW;
END $$;


--
-- Name: fn_usuario_sesion(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_usuario_sesion() RETURNS integer
    LANGUAGE sql STABLE
    AS $$ SELECT NULLIF(current_setting('app.id_usuario', true), '')::integer $$;


--
-- Name: fn_validar_analisis(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_validar_analisis() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'suelos', 'pg_temp'
    AS $$
DECLARE v_fecha date;
BEGIN
  -- Un análisis anulado no cambia; uno validado solo puede anularse (opcionalmente con observaciones)
  IF TG_OP = 'UPDATE' THEN
    IF OLD.estado = 'anulado'
       AND (to_jsonb(NEW) - 'fecha_actualizacion') IS DISTINCT FROM (to_jsonb(OLD) - 'fecha_actualizacion') THEN
      RAISE EXCEPTION 'El análisis % está anulado y no puede modificarse.', OLD.id_analisis USING ERRCODE = 'P0003';
    END IF;
    IF OLD.estado = 'validado' AND (
         NEW.estado NOT IN ('validado','anulado')
         OR (NEW.estado = 'validado'
             AND (to_jsonb(NEW) - 'fecha_actualizacion') IS DISTINCT FROM (to_jsonb(OLD) - 'fecha_actualizacion'))
         OR (to_jsonb(NEW) - ARRAY['estado','observaciones','fecha_actualizacion'])
             IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['estado','observaciones','fecha_actualizacion'])
       ) THEN
      RAISE EXCEPTION 'El análisis % está validado: solo puede anularse.', OLD.id_analisis USING ERRCODE = 'P0003';
    END IF;
  END IF;
  SELECT fecha_muestreo INTO v_fecha FROM muestra_suelo WHERE id_muestra = NEW.id_muestra;
  IF NEW.fecha_analisis < v_fecha THEN
    RAISE EXCEPTION 'La fecha de análisis (%) no puede ser anterior al muestreo (%).', NEW.fecha_analisis, v_fecha
      USING ERRCODE = 'P0002';
  END IF;
  IF NEW.fecha_analisis > current_date THEN
    RAISE EXCEPTION 'La fecha de análisis (%) no puede ser futura.', NEW.fecha_analisis USING ERRCODE = 'P0002';
  END IF;
  RETURN NEW;
END $$;


--
-- Name: fn_validar_muestra(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_validar_muestra() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'suelos', 'pg_temp'
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM unidad_medida WHERE id_unidad = NEW.id_unidad_profundidad AND magnitud <> 'longitud') THEN
    RAISE EXCEPTION 'La profundidad de la muestra requiere una unidad de longitud.' USING ERRCODE = 'P0005';
  END IF;
  IF TG_OP = 'UPDATE' AND EXISTS (SELECT 1 FROM analisis_suelo
       WHERE id_muestra = NEW.id_muestra AND fecha_analisis < NEW.fecha_muestreo) THEN
    RAISE EXCEPTION 'La fecha de muestreo (%) no puede ser posterior a sus análisis.', NEW.fecha_muestreo
      USING ERRCODE = 'P0002';
  END IF;
  IF NEW.fecha_muestreo > current_date THEN
    RAISE EXCEPTION 'La fecha de muestreo (%) no puede ser futura.', NEW.fecha_muestreo USING ERRCODE = 'P0002';
  END IF;
  RETURN NEW;
END $$;


--
-- Name: fn_validar_parcela(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_validar_parcela() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'suelos', 'pg_temp'
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM unidad_medida WHERE id_unidad = NEW.id_unidad_area AND magnitud <> 'area') THEN
    RAISE EXCEPTION 'El área de la parcela requiere una unidad de área.' USING ERRCODE = 'P0005';
  END IF;
  RETURN NEW;
END $$;


--
-- Name: fn_validar_requerimiento(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_validar_requerimiento() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'suelos', 'pg_temp'
    AS $$
DECLARE
  v_tipo    varchar;
  v_mag_def varchar;
  v_mag_req varchar;
BEGIN
  SELECT p.tipo_dato, u.magnitud INTO v_tipo, v_mag_def
    FROM parametro_suelo p LEFT JOIN unidad_medida u ON u.id_unidad = p.id_unidad_predeterminada
   WHERE p.id_parametro = NEW.id_parametro;
  IF v_tipo = 'texto' THEN
    RAISE EXCEPTION 'El parámetro % es de texto: no admite rangos numéricos.', NEW.id_parametro USING ERRCODE = 'SU004';
  END IF;
  SELECT magnitud INTO v_mag_req FROM unidad_medida WHERE id_unidad = NEW.id_unidad;
  IF v_mag_def IS DISTINCT FROM v_mag_req AND v_mag_def IS NOT NULL AND v_mag_req IS NOT NULL THEN
    RAISE EXCEPTION 'Unidad incompatible para el parámetro % (esperada magnitud %, recibida %).',
      NEW.id_parametro, v_mag_def, v_mag_req USING ERRCODE = 'P0005';
  END IF;
  RETURN NEW;
END $$;


--
-- Name: fn_validar_resultado(); Type: FUNCTION; Schema: suelos; Owner: -
--

CREATE FUNCTION suelos.fn_validar_resultado() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'suelos', 'pg_temp'
    AS $$
DECLARE
  v_tipo      varchar;
  v_unidad_def smallint;
  v_mag_def   varchar;
  v_mag_res   varchar;
  v_estado    varchar;
BEGIN
  IF TG_OP = 'UPDATE' AND EXISTS (SELECT 1 FROM analisis_suelo
       WHERE id_analisis = OLD.id_analisis AND estado IN ('validado','anulado')) THEN
    RAISE EXCEPTION 'El análisis % está cerrado y sus resultados no pueden modificarse.', OLD.id_analisis
      USING ERRCODE = 'P0003';
  END IF;

  SELECT estado INTO v_estado FROM analisis_suelo WHERE id_analisis = NEW.id_analisis;
  IF v_estado IN ('validado','anulado') THEN
    RAISE EXCEPTION 'El análisis % está % y sus resultados no pueden modificarse. Cree un análisis corregido (id_analisis_reemplazado).',
      NEW.id_analisis, v_estado USING ERRCODE = 'P0003';
  END IF;

  SELECT tipo_dato, id_unidad_predeterminada INTO v_tipo, v_unidad_def
    FROM parametro_suelo WHERE id_parametro = NEW.id_parametro;

  IF v_tipo = 'numerico' AND NEW.valor_numerico IS NULL THEN
    RAISE EXCEPTION 'El parámetro % es numérico: use valor_numerico.', NEW.id_parametro USING ERRCODE = 'SU004';
  END IF;
  IF v_tipo = 'texto' AND NEW.valor_texto IS NULL THEN
    RAISE EXCEPTION 'El parámetro % es de texto: use valor_texto.', NEW.id_parametro USING ERRCODE = 'SU004';
  END IF;

  IF NEW.valor_numerico IS NOT NULL AND NEW.id_unidad IS NOT NULL AND v_unidad_def IS NOT NULL THEN
    SELECT magnitud INTO v_mag_def FROM unidad_medida WHERE id_unidad = v_unidad_def;
    SELECT magnitud INTO v_mag_res FROM unidad_medida WHERE id_unidad = NEW.id_unidad;
    IF v_mag_def IS DISTINCT FROM v_mag_res THEN
      RAISE EXCEPTION 'Unidad incompatible para el parámetro % (esperada magnitud %, recibida %).',
        NEW.id_parametro, v_mag_def, v_mag_res USING ERRCODE = 'P0005';
    END IF;
  END IF;
  RETURN NEW;
END $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: parcela; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.parcela (
    id_parcela integer NOT NULL,
    id_productor integer NOT NULL,
    nombre character varying(100) NOT NULL,
    area numeric(12,4) NOT NULL,
    id_unidad_area smallint NOT NULL,
    ubicacion_textual character varying(250),
    latitud numeric(9,6),
    longitud numeric(9,6),
    srid integer DEFAULT 4326 NOT NULL,
    estado character varying(10) DEFAULT 'activa'::character varying NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_parcela_area CHECK ((area > (0)::numeric)),
    CONSTRAINT ck_parcela_coords CHECK (((latitud IS NULL) = (longitud IS NULL))),
    CONSTRAINT ck_parcela_estado CHECK (((estado)::text = ANY ((ARRAY['activa'::character varying, 'inactiva'::character varying])::text[]))),
    CONSTRAINT ck_parcela_lat CHECK (((latitud IS NULL) OR ((latitud >= ('-90'::integer)::numeric) AND (latitud <= (90)::numeric)))),
    CONSTRAINT ck_parcela_lon CHECK (((longitud IS NULL) OR ((longitud >= ('-180'::integer)::numeric) AND (longitud <= (180)::numeric))))
);


--
-- Name: productor; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.productor (
    id_productor integer NOT NULL,
    id_usuario integer,
    identificacion character varying(30) NOT NULL,
    nombre character varying(80) NOT NULL,
    apellidos character varying(100),
    telefono character varying(25),
    correo character varying(150),
    direccion character varying(250),
    estado character varying(10) DEFAULT 'activo'::character varying NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_productor_correo CHECK (((correo IS NULL) OR ((correo)::text ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text))),
    CONSTRAINT ck_productor_estado CHECK (((estado)::text = ANY ((ARRAY['activo'::character varying, 'inactivo'::character varying])::text[]))),
    CONSTRAINT ck_productor_ident CHECK ((length(btrim((identificacion)::text)) >= 5))
);


--
-- Name: unidad_medida; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.unidad_medida (
    id_unidad smallint NOT NULL,
    simbolo character varying(20) NOT NULL,
    nombre character varying(60) NOT NULL,
    magnitud character varying(30) NOT NULL,
    activo boolean DEFAULT true NOT NULL
);


--
-- Name: consulta_01_parcelas_de_productor; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_01_parcelas_de_productor WITH (security_invoker='true') AS
 SELECT p.id_parcela,
    p.nombre,
    p.area,
    u.simbolo AS unidad,
    p.latitud,
    p.longitud,
    p.estado
   FROM ((suelos.parcela p
     JOIN suelos.productor pr ON ((pr.id_productor = p.id_productor)))
     JOIN suelos.unidad_medida u ON ((u.id_unidad = p.id_unidad_area)))
  WHERE ((pr.identificacion)::text = 'DEMO-0001'::text)
  ORDER BY p.nombre;


--
-- Name: VIEW consulta_01_parcelas_de_productor; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_01_parcelas_de_productor IS 'Parcelas de un productor';


--
-- Name: analisis_suelo; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.analisis_suelo (
    id_analisis integer NOT NULL,
    id_muestra integer NOT NULL,
    fecha_analisis date NOT NULL,
    fecha_recepcion date,
    id_laboratorio integer,
    id_tecnico integer,
    origen_datos character varying(12) DEFAULT 'manual'::character varying NOT NULL,
    estado character varying(10) DEFAULT 'borrador'::character varying NOT NULL,
    observaciones text,
    referencia_informe character varying(300),
    id_analisis_reemplazado integer,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_analisis_estado CHECK (((estado)::text = ANY ((ARRAY['borrador'::character varying, 'registrado'::character varying, 'validado'::character varying, 'anulado'::character varying])::text[]))),
    CONSTRAINT ck_analisis_fechas CHECK (((fecha_recepcion IS NULL) OR (fecha_recepcion <= fecha_analisis))),
    CONSTRAINT ck_analisis_lab CHECK ((((origen_datos)::text <> 'laboratorio'::text) OR (id_laboratorio IS NOT NULL))),
    CONSTRAINT ck_analisis_origen CHECK (((origen_datos)::text = ANY ((ARRAY['laboratorio'::character varying, 'manual'::character varying, 'importado'::character varying])::text[]))),
    CONSTRAINT ck_analisis_reemp CHECK (((id_analisis_reemplazado IS NULL) OR (id_analisis_reemplazado <> id_analisis)))
);


--
-- Name: laboratorio; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.laboratorio (
    id_laboratorio integer NOT NULL,
    nombre character varying(150) NOT NULL,
    contacto character varying(100),
    telefono character varying(25),
    correo character varying(150),
    ubicacion character varying(250),
    acreditacion character varying(150),
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_lab_correo CHECK (((correo IS NULL) OR ((correo)::text ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text)))
);


--
-- Name: muestra_suelo; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.muestra_suelo (
    id_muestra integer NOT NULL,
    id_parcela integer NOT NULL,
    codigo_muestra character varying(40) NOT NULL,
    fecha_muestreo date NOT NULL,
    profundidad_desde numeric(7,2) DEFAULT 0 NOT NULL,
    profundidad_hasta numeric(7,2) NOT NULL,
    id_unidad_profundidad smallint NOT NULL,
    metodo_muestreo character varying(150),
    observaciones text,
    id_usuario_registra integer NOT NULL,
    estado character varying(10) DEFAULT 'activa'::character varying NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_muestra_estado CHECK (((estado)::text = ANY ((ARRAY['activa'::character varying, 'anulada'::character varying])::text[]))),
    CONSTRAINT ck_muestra_prof CHECK (((profundidad_desde >= (0)::numeric) AND (profundidad_hasta > profundidad_desde)))
);


--
-- Name: tecnico; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.tecnico (
    id_tecnico integer NOT NULL,
    id_usuario integer,
    identificacion character varying(30) NOT NULL,
    nombre character varying(80) NOT NULL,
    apellidos character varying(100),
    especialidad character varying(100),
    institucion_licencia character varying(150),
    telefono character varying(25),
    correo character varying(150),
    estado character varying(10) DEFAULT 'activo'::character varying NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_tecnico_correo CHECK (((correo IS NULL) OR ((correo)::text ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text))),
    CONSTRAINT ck_tecnico_estado CHECK (((estado)::text = ANY ((ARRAY['activo'::character varying, 'inactivo'::character varying])::text[])))
);


--
-- Name: v_historial_analisis_parcela; Type: VIEW; Schema: suelos; Owner: -
--

CREATE VIEW suelos.v_historial_analisis_parcela WITH (security_invoker='true') AS
 SELECT p.id_parcela,
    p.nombre AS parcela,
    pr.id_productor,
    ((pr.nombre)::text || COALESCE((' '::text || (pr.apellidos)::text), ''::text)) AS productor,
    m.id_muestra,
    m.codigo_muestra,
    m.fecha_muestreo,
    a.id_analisis,
    a.fecha_analisis,
    a.estado,
    a.origen_datos,
    l.nombre AS laboratorio,
    ((t.nombre)::text || COALESCE((' '::text || (t.apellidos)::text), ''::text)) AS tecnico
   FROM (((((suelos.parcela p
     JOIN suelos.productor pr ON ((pr.id_productor = p.id_productor)))
     JOIN suelos.muestra_suelo m ON ((m.id_parcela = p.id_parcela)))
     JOIN suelos.analisis_suelo a ON ((a.id_muestra = m.id_muestra)))
     LEFT JOIN suelos.laboratorio l ON ((l.id_laboratorio = a.id_laboratorio)))
     LEFT JOIN suelos.tecnico t ON ((t.id_tecnico = a.id_tecnico)));


--
-- Name: consulta_02_historial_parcela; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_02_historial_parcela WITH (security_invoker='true') AS
 SELECT fecha_analisis,
    codigo_muestra,
    id_analisis,
    estado,
    origen_datos,
    laboratorio,
    tecnico
   FROM suelos.v_historial_analisis_parcela
  WHERE ((parcela)::text = 'DEMO Parcela Norte'::text)
  ORDER BY fecha_analisis;


--
-- Name: VIEW consulta_02_historial_parcela; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_02_historial_parcela IS 'Historial cronológico de análisis de una parcela';


--
-- Name: categoria_parametro; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.categoria_parametro (
    id_categoria smallint NOT NULL,
    nombre character varying(30) NOT NULL,
    descripcion character varying(200),
    CONSTRAINT ck_categoria_nombre CHECK (((nombre)::text = ANY ((ARRAY['fisico'::character varying, 'quimico'::character varying, 'biologico'::character varying])::text[])))
);


--
-- Name: parametro_suelo; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.parametro_suelo (
    id_parametro integer NOT NULL,
    id_categoria smallint NOT NULL,
    codigo character varying(30) NOT NULL,
    nombre character varying(100) NOT NULL,
    descripcion character varying(300),
    id_unidad_predeterminada smallint,
    tipo_dato character varying(10) DEFAULT 'numerico'::character varying NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_parametro_tipo CHECK (((tipo_dato)::text = ANY ((ARRAY['numerico'::character varying, 'texto'::character varying])::text[]))),
    CONSTRAINT ck_parametro_unidad CHECK ((((tipo_dato)::text = 'texto'::text) OR (id_unidad_predeterminada IS NOT NULL)))
);


--
-- Name: resultado_analisis; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.resultado_analisis (
    id_resultado bigint NOT NULL,
    id_analisis integer NOT NULL,
    id_parametro integer NOT NULL,
    numero_replica smallint DEFAULT 1 NOT NULL,
    valor_numerico numeric(18,6),
    valor_texto character varying(200),
    id_unidad smallint,
    metodo character varying(150),
    limite_deteccion numeric(18,6),
    indicador_calidad character varying(25) DEFAULT 'valido'::character varying NOT NULL,
    observacion character varying(300),
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_resultado_calidad CHECK (((indicador_calidad)::text = ANY ((ARRAY['valido'::character varying, 'estimado'::character varying, 'bajo_limite_deteccion'::character varying, 'dudoso'::character varying])::text[]))),
    CONSTRAINT ck_resultado_ld CHECK (((limite_deteccion IS NULL) OR (limite_deteccion >= (0)::numeric))),
    CONSTRAINT ck_resultado_replica CHECK ((numero_replica >= 1)),
    CONSTRAINT ck_resultado_unidad CHECK (((valor_numerico IS NOT NULL) = (id_unidad IS NOT NULL))),
    CONSTRAINT ck_resultado_valor CHECK (((((valor_numerico IS NOT NULL))::integer + ((valor_texto IS NOT NULL))::integer) = 1))
);


--
-- Name: v_resultados_analisis; Type: VIEW; Schema: suelos; Owner: -
--

CREATE VIEW suelos.v_resultados_analisis WITH (security_invoker='true') AS
 SELECT a.id_analisis,
    a.fecha_analisis,
    a.estado AS estado_analisis,
    m.id_parcela,
    c.nombre AS categoria,
    ps.id_parametro,
    ps.codigo,
    ps.nombre AS parametro,
    r.numero_replica,
    r.valor_numerico,
    r.valor_texto,
    u.simbolo AS unidad,
    r.metodo,
    r.limite_deteccion,
    r.indicador_calidad,
    r.observacion
   FROM (((((suelos.resultado_analisis r
     JOIN suelos.analisis_suelo a ON ((a.id_analisis = r.id_analisis)))
     JOIN suelos.muestra_suelo m ON ((m.id_muestra = a.id_muestra)))
     JOIN suelos.parametro_suelo ps ON ((ps.id_parametro = r.id_parametro)))
     JOIN suelos.categoria_parametro c ON ((c.id_categoria = ps.id_categoria)))
     LEFT JOIN suelos.unidad_medida u ON ((u.id_unidad = r.id_unidad)));


--
-- Name: consulta_03_resultados_de_analisis; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_03_resultados_de_analisis WITH (security_invoker='true') AS
 SELECT categoria,
    parametro,
    COALESCE((valor_numerico)::text, (valor_texto)::text) AS valor,
    unidad,
    indicador_calidad
   FROM suelos.v_resultados_analisis
  WHERE (id_analisis = ( SELECT a.id_analisis
           FROM (suelos.analisis_suelo a
             JOIN suelos.muestra_suelo m ON ((m.id_muestra = a.id_muestra)))
          WHERE ((m.codigo_muestra)::text = 'DEMO-M-001'::text)))
  ORDER BY categoria, parametro;


--
-- Name: VIEW consulta_03_resultados_de_analisis; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_03_resultados_de_analisis IS 'Todos los resultados de un análisis (con parámetro, categoría y unidad)';


--
-- Name: consulta_04_evolucion_ph; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_04_evolucion_ph WITH (security_invoker='true') AS
 SELECT fecha_analisis,
    valor_numerico AS ph,
    unidad,
    (valor_numerico - lag(valor_numerico) OVER (ORDER BY fecha_analisis)) AS variacion
   FROM suelos.v_resultados_analisis
  WHERE (((codigo)::text = 'PH'::text) AND (id_parcela = ( SELECT parcela.id_parcela
           FROM suelos.parcela
          WHERE ((parcela.nombre)::text = 'DEMO Parcela Norte'::text))))
  ORDER BY fecha_analisis;


--
-- Name: VIEW consulta_04_evolucion_ph; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_04_evolucion_ph IS 'Comparación histórica de un parámetro (pH) en una parcela, con variación respecto al análisis anterior';


--
-- Name: cultivo; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.cultivo (
    id_cultivo integer NOT NULL,
    nombre character varying(100) NOT NULL,
    variedad character varying(100),
    descripcion character varying(500),
    ciclo_dias smallint,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    gramos_fertilizante numeric(10,2),
    m2_base numeric(10,2),
    CONSTRAINT ck_cultivo_ciclo CHECK (((ciclo_dias IS NULL) OR (ciclo_dias > 0))),
    CONSTRAINT ck_cultivo_dosis CHECK ((((gramos_fertilizante IS NULL) OR (gramos_fertilizante > (0)::numeric)) AND ((m2_base IS NULL) OR (m2_base > (0)::numeric)) AND ((gramos_fertilizante IS NULL) = (m2_base IS NULL))))
);


--
-- Name: COLUMN cultivo.gramos_fertilizante; Type: COMMENT; Schema: suelos; Owner: -
--

COMMENT ON COLUMN suelos.cultivo.gramos_fertilizante IS 'Gramos de fertilizante que se aplican por cada m2_base m² (dosis de referencia del cultivo)';


--
-- Name: COLUMN cultivo.m2_base; Type: COMMENT; Schema: suelos; Owner: -
--

COMMENT ON COLUMN suelos.cultivo.m2_base IS 'Metros cuadrados a los que corresponde gramos_fertilizante';


--
-- Name: requerimiento_cultivo; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.requerimiento_cultivo (
    id_requerimiento integer NOT NULL,
    id_cultivo integer NOT NULL,
    id_parametro integer NOT NULL,
    valor_min numeric(18,6),
    valor_max numeric(18,6),
    id_unidad smallint NOT NULL,
    condicion_etapa character varying(100) DEFAULT 'general'::character varying NOT NULL,
    fuente_referencia character varying(300) NOT NULL,
    vigencia_desde date DEFAULT CURRENT_DATE NOT NULL,
    vigencia_hasta date,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_req_fuente CHECK ((length(btrim((fuente_referencia)::text)) > 0)),
    CONSTRAINT ck_req_orden CHECK (((valor_min IS NULL) OR (valor_max IS NULL) OR (valor_min <= valor_max))),
    CONSTRAINT ck_req_rango CHECK (((valor_min IS NOT NULL) OR (valor_max IS NOT NULL))),
    CONSTRAINT ck_req_vigencia CHECK (((vigencia_hasta IS NULL) OR (vigencia_hasta >= vigencia_desde)))
);


--
-- Name: consulta_05_requerimientos_cultivo; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_05_requerimientos_cultivo WITH (security_invoker='true') AS
 SELECT cu.nombre AS cultivo,
    ps.nombre AS parametro,
    q.valor_min,
    q.valor_max,
    u.simbolo AS unidad,
    q.condicion_etapa,
    q.fuente_referencia,
    q.vigencia_desde,
    q.vigencia_hasta
   FROM (((suelos.requerimiento_cultivo q
     JOIN suelos.cultivo cu ON ((cu.id_cultivo = q.id_cultivo)))
     JOIN suelos.parametro_suelo ps ON ((ps.id_parametro = q.id_parametro)))
     JOIN suelos.unidad_medida u ON ((u.id_unidad = q.id_unidad)))
  WHERE ((cu.nombre)::text = 'DEMO Cultivo A'::text)
  ORDER BY ps.nombre;


--
-- Name: VIEW consulta_05_requerimientos_cultivo; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_05_requerimientos_cultivo IS 'Requerimientos de suelo de un cultivo';


--
-- Name: v_parametros_vs_cultivo; Type: VIEW; Schema: suelos; Owner: -
--

CREATE VIEW suelos.v_parametros_vs_cultivo WITH (security_invoker='true') AS
 SELECT a.id_analisis,
    m.id_parcela,
    cu.id_cultivo,
    cu.nombre AS cultivo,
    ps.codigo,
    ps.nombre AS parametro,
    q.condicion_etapa,
    r.valor_numerico AS valor_medido,
    ur.simbolo AS unidad_medida,
    q.valor_min,
    q.valor_max,
    uq.simbolo AS unidad_requerimiento,
    q.fuente_referencia,
        CASE
            WHEN (r.valor_numerico IS NULL) THEN 'no_numerico'::text
            WHEN (r.id_unidad <> q.id_unidad) THEN 'unidad_distinta'::text
            WHEN ((q.valor_min IS NOT NULL) AND (r.valor_numerico < q.valor_min)) THEN 'bajo'::text
            WHEN ((q.valor_max IS NOT NULL) AND (r.valor_numerico > q.valor_max)) THEN 'alto'::text
            ELSE 'dentro'::text
        END AS estado_comparacion
   FROM (((((((suelos.resultado_analisis r
     JOIN suelos.analisis_suelo a ON ((a.id_analisis = r.id_analisis)))
     JOIN suelos.muestra_suelo m ON ((m.id_muestra = a.id_muestra)))
     JOIN suelos.parametro_suelo ps ON ((ps.id_parametro = r.id_parametro)))
     JOIN suelos.requerimiento_cultivo q ON (((q.id_parametro = r.id_parametro) AND (a.fecha_analisis >= q.vigencia_desde) AND ((q.vigencia_hasta IS NULL) OR (a.fecha_analisis <= q.vigencia_hasta)))))
     JOIN suelos.cultivo cu ON ((cu.id_cultivo = q.id_cultivo)))
     LEFT JOIN suelos.unidad_medida ur ON ((ur.id_unidad = r.id_unidad)))
     JOIN suelos.unidad_medida uq ON ((uq.id_unidad = q.id_unidad)))
  WHERE ((a.estado)::text <> 'anulado'::text);


--
-- Name: consulta_06_parametros_fuera_de_rango; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_06_parametros_fuera_de_rango WITH (security_invoker='true') AS
 SELECT parametro,
    valor_medido,
    unidad_medida,
    valor_min,
    valor_max,
    estado_comparacion
   FROM suelos.v_parametros_vs_cultivo
  WHERE (((cultivo)::text = 'DEMO Cultivo A'::text) AND (estado_comparacion = ANY (ARRAY['bajo'::text, 'alto'::text, 'unidad_distinta'::text])))
  ORDER BY id_analisis, parametro;


--
-- Name: VIEW consulta_06_parametros_fuera_de_rango; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_06_parametros_fuera_de_rango IS 'Parámetros de un análisis fuera del rango definido para un cultivo';


--
-- Name: detalle_recomendacion; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.detalle_recomendacion (
    id_detalle_recomendacion integer NOT NULL,
    id_recomendacion integer NOT NULL,
    accion character varying(300) NOT NULL,
    insumo_sugerido character varying(150),
    dosis numeric(14,4),
    id_unidad_dosis smallint,
    frecuencia character varying(100),
    observaciones text,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_detalle_dosis CHECK (((dosis IS NULL) OR (dosis >= (0)::numeric))),
    CONSTRAINT ck_detalle_unidad CHECK (((dosis IS NULL) = (id_unidad_dosis IS NULL)))
);


--
-- Name: recomendacion; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.recomendacion (
    id_recomendacion integer NOT NULL,
    id_analisis integer NOT NULL,
    id_cultivo integer,
    id_regla integer,
    id_usuario_autor integer,
    fecha date DEFAULT CURRENT_DATE NOT NULL,
    tipo character varying(20) NOT NULL,
    descripcion text NOT NULL,
    justificacion text NOT NULL,
    version_referencia character varying(100),
    estado character varying(10) DEFAULT 'borrador'::character varying NOT NULL,
    vigencia_hasta date,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_reco_autoria CHECK (((id_usuario_autor IS NOT NULL) OR (id_regla IS NOT NULL))),
    CONSTRAINT ck_reco_estado CHECK (((estado)::text = ANY ((ARRAY['borrador'::character varying, 'emitida'::character varying, 'anulada'::character varying])::text[]))),
    CONSTRAINT ck_reco_just CHECK ((length(btrim(justificacion)) > 0)),
    CONSTRAINT ck_reco_tipo CHECK (((tipo)::text = ANY ((ARRAY['manejo'::character varying, 'fertilizacion'::character varying, 'cultivo'::character varying, 'enmienda'::character varying, 'otra'::character varying])::text[]))),
    CONSTRAINT ck_reco_vig CHECK (((vigencia_hasta IS NULL) OR (vigencia_hasta >= fecha)))
);


--
-- Name: regla_recomendacion; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.regla_recomendacion (
    id_regla integer NOT NULL,
    nombre character varying(120) NOT NULL,
    version character varying(20) NOT NULL,
    condicion_documentada text NOT NULL,
    prioridad smallint DEFAULT 100 NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    fuente_tecnica character varying(300) NOT NULL,
    vigencia_desde date DEFAULT CURRENT_DATE NOT NULL,
    vigencia_hasta date,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_regla_vigencia CHECK (((vigencia_hasta IS NULL) OR (vigencia_hasta >= vigencia_desde)))
);


--
-- Name: v_recomendaciones_analisis; Type: VIEW; Schema: suelos; Owner: -
--

CREATE VIEW suelos.v_recomendaciones_analisis WITH (security_invoker='true') AS
 SELECT rc.id_analisis,
    rc.id_recomendacion,
    rc.fecha,
    rc.tipo,
    rc.estado,
    cu.nombre AS cultivo,
    rc.descripcion,
    rc.justificacion,
    (((rg.nombre)::text || ' v'::text) || (rg.version)::text) AS regla,
    d.id_detalle_recomendacion,
    d.accion,
    d.insumo_sugerido,
    d.dosis,
    ud.simbolo AS unidad_dosis,
    d.frecuencia
   FROM ((((suelos.recomendacion rc
     LEFT JOIN suelos.cultivo cu ON ((cu.id_cultivo = rc.id_cultivo)))
     LEFT JOIN suelos.regla_recomendacion rg ON ((rg.id_regla = rc.id_regla)))
     LEFT JOIN suelos.detalle_recomendacion d ON ((d.id_recomendacion = rc.id_recomendacion)))
     LEFT JOIN suelos.unidad_medida ud ON ((ud.id_unidad = d.id_unidad_dosis)));


--
-- Name: consulta_07_recomendaciones_de_analisis; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_07_recomendaciones_de_analisis WITH (security_invoker='true') AS
 SELECT fecha,
    tipo,
    estado,
    cultivo,
    descripcion,
    justificacion,
    accion,
    insumo_sugerido,
    dosis,
    unidad_dosis
   FROM suelos.v_recomendaciones_analisis
  WHERE (id_analisis = ( SELECT a.id_analisis
           FROM (suelos.analisis_suelo a
             JOIN suelos.muestra_suelo m ON ((m.id_muestra = a.id_muestra)))
          WHERE ((m.codigo_muestra)::text = 'DEMO-M-001'::text)));


--
-- Name: VIEW consulta_07_recomendaciones_de_analisis; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_07_recomendaciones_de_analisis IS 'Recomendaciones, justificaciones y acciones de un análisis';


--
-- Name: consulta_08_filtro_de_analisis; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_08_filtro_de_analisis WITH (security_invoker='true') AS
 SELECT id_parcela,
    parcela,
    id_productor,
    productor,
    id_muestra,
    codigo_muestra,
    fecha_muestreo,
    id_analisis,
    fecha_analisis,
    estado,
    origen_datos,
    laboratorio,
    tecnico
   FROM suelos.v_historial_analisis_parcela
  WHERE (((laboratorio)::text = 'DEMO Laboratorio de Suelos'::text) AND ((fecha_analisis >= '2026-01-01'::date) AND (fecha_analisis <= '2026-12-31'::date)) AND ((estado)::text = 'registrado'::text));


--
-- Name: VIEW consulta_08_filtro_de_analisis; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_08_filtro_de_analisis IS 'Filtro de análisis por laboratorio, técnico, fecha o estado';


--
-- Name: historial_cambios; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.historial_cambios (
    id_evento bigint NOT NULL,
    id_usuario integer,
    entidad character varying(60) NOT NULL,
    id_registro character varying(40) NOT NULL,
    accion character varying(10) NOT NULL,
    fecha_hora timestamp with time zone DEFAULT now() NOT NULL,
    resumen text,
    datos_anteriores jsonb,
    datos_nuevos jsonb,
    CONSTRAINT ck_hist_accion CHECK (((accion)::text = ANY ((ARRAY['INSERT'::character varying, 'UPDATE'::character varying, 'DELETE'::character varying])::text[])))
);


--
-- Name: consulta_09_auditoria_reciente; Type: VIEW; Schema: demostracion; Owner: -
--

CREATE VIEW demostracion.consulta_09_auditoria_reciente WITH (security_invoker='true') AS
 SELECT fecha_hora,
    entidad,
    id_registro,
    accion,
    resumen
   FROM suelos.historial_cambios
  ORDER BY id_evento DESC
 LIMIT 10;


--
-- Name: VIEW consulta_09_auditoria_reciente; Type: COMMENT; Schema: demostracion; Owner: -
--

COMMENT ON VIEW demostracion.consulta_09_auditoria_reciente IS 'Auditoría: últimos eventos';


--
-- Name: resultado_pruebas; Type: TABLE; Schema: demostracion; Owner: -
--

CREATE TABLE demostracion.resultado_pruebas (
    numero integer NOT NULL,
    prueba text NOT NULL,
    tipo text NOT NULL,
    resultado text NOT NULL,
    codigo_esperado text,
    codigo_obtenido text,
    detalle text,
    consulta_sql text NOT NULL,
    fecha_ejecucion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT resultado_pruebas_resultado_check CHECK ((resultado = ANY (ARRAY['OK'::text, 'FALLO'::text])))
);


--
-- Name: resultado_pruebas_numero_seq; Type: SEQUENCE; Schema: demostracion; Owner: -
--

ALTER TABLE demostracion.resultado_pruebas ALTER COLUMN numero ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME demostracion.resultado_pruebas_numero_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: analisis_suelo_id_analisis_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.analisis_suelo ALTER COLUMN id_analisis ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.analisis_suelo_id_analisis_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: categoria_parametro_id_categoria_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.categoria_parametro ALTER COLUMN id_categoria ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.categoria_parametro_id_categoria_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: cultivo_id_cultivo_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.cultivo ALTER COLUMN id_cultivo ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.cultivo_id_cultivo_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: detalle_recomendacion_id_detalle_recomendacion_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.detalle_recomendacion ALTER COLUMN id_detalle_recomendacion ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.detalle_recomendacion_id_detalle_recomendacion_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: historial_cambios_id_evento_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.historial_cambios ALTER COLUMN id_evento ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.historial_cambios_id_evento_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: laboratorio_id_laboratorio_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.laboratorio ALTER COLUMN id_laboratorio ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.laboratorio_id_laboratorio_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: muestra_suelo_id_muestra_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.muestra_suelo ALTER COLUMN id_muestra ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.muestra_suelo_id_muestra_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: parametro_suelo_id_parametro_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.parametro_suelo ALTER COLUMN id_parametro ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.parametro_suelo_id_parametro_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: parcela_id_parcela_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.parcela ALTER COLUMN id_parcela ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.parcela_id_parcela_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: productor_id_productor_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.productor ALTER COLUMN id_productor ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.productor_id_productor_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: recomendacion_id_recomendacion_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.recomendacion ALTER COLUMN id_recomendacion ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.recomendacion_id_recomendacion_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: regla_recomendacion_id_regla_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.regla_recomendacion ALTER COLUMN id_regla ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.regla_recomendacion_id_regla_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: requerimiento_cultivo_id_requerimiento_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.requerimiento_cultivo ALTER COLUMN id_requerimiento ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.requerimiento_cultivo_id_requerimiento_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: resultado_analisis_id_resultado_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.resultado_analisis ALTER COLUMN id_resultado ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.resultado_analisis_id_resultado_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: rol; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.rol (
    id_rol smallint NOT NULL,
    nombre_rol character varying(30) NOT NULL,
    descripcion character varying(200)
);


--
-- Name: rol_id_rol_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.rol ALTER COLUMN id_rol ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.rol_id_rol_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: tecnico_id_tecnico_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.tecnico ALTER COLUMN id_tecnico ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.tecnico_id_tecnico_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: tecnico_parcela; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.tecnico_parcela (
    id_tecnico integer NOT NULL,
    id_parcela integer NOT NULL,
    fecha_asignacion date DEFAULT CURRENT_DATE NOT NULL,
    activo boolean DEFAULT true NOT NULL
);


--
-- Name: unidad_medida_id_unidad_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.unidad_medida ALTER COLUMN id_unidad ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.unidad_medida_id_unidad_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: usuario; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.usuario (
    id_usuario integer NOT NULL,
    nombre_usuario character varying(50) NOT NULL,
    correo_login character varying(150),
    hash_contrasena text,
    estado character varying(10) DEFAULT 'activo'::character varying NOT NULL,
    ultimo_acceso timestamp with time zone,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_usuario_correo CHECK (((correo_login IS NULL) OR ((correo_login)::text ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text))),
    CONSTRAINT ck_usuario_estado CHECK (((estado)::text = ANY ((ARRAY['activo'::character varying, 'inactivo'::character varying, 'bloqueado'::character varying])::text[]))),
    CONSTRAINT ck_usuario_nombre CHECK ((length(btrim((nombre_usuario)::text)) >= 3))
);


--
-- Name: usuario_id_usuario_seq; Type: SEQUENCE; Schema: suelos; Owner: -
--

ALTER TABLE suelos.usuario ALTER COLUMN id_usuario ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME suelos.usuario_id_usuario_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: usuario_rol; Type: TABLE; Schema: suelos; Owner: -
--

CREATE TABLE suelos.usuario_rol (
    id_usuario integer NOT NULL,
    id_rol smallint NOT NULL,
    fecha_asignacion timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Data for Name: resultado_pruebas; Type: TABLE DATA; Schema: demostracion; Owner: -
--

INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (1, 'Un productor tiene varias parcelas', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) >= 2 FROM parcela p JOIN productor pr USING (id_productor) WHERE pr.identificacion=''DEMO-0001''', '2026-11-30 16:57:15.516294+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (2, 'Una muestra puede asociarse a uno o más análisis (modelo 1:N)', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) >= 1 FROM analisis_suelo', '2026-11-30 16:57:15.519482+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (3, 'Un análisis admite parámetros físicos, químicos y biológicos', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(DISTINCT categoria) >= 2 FROM v_resultados_analisis', '2026-11-30 16:57:15.521595+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (4, 'Historial de una parcela con varios análisis en orden', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) >= 2 FROM v_historial_analisis_parcela WHERE parcela=''DEMO Parcela Norte''', '2026-11-30 16:57:15.524149+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (5, 'Cada resultado numérico tiene unidad', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT NOT EXISTS (SELECT 1 FROM v_resultados_analisis WHERE valor_numerico IS NOT NULL AND unidad IS NULL)', '2026-11-30 16:57:15.526397+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (6, 'Requerimientos de cultivo consultables con fuente', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) >= 1 FROM requerimiento_cultivo WHERE length(fuente_referencia) > 0', '2026-11-30 16:57:15.530399+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (7, 'Recomendación vinculada a análisis y cultivo con justificación', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) >= 1 FROM recomendacion WHERE id_cultivo IS NOT NULL AND justificacion <> ''''', '2026-11-30 16:57:15.53213+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (8, 'La vista de comparación detecta parámetros fuera de rango', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) >= 1 FROM v_parametros_vs_cultivo WHERE estado_comparacion IN (''bajo'',''alto'')', '2026-11-30 16:57:15.533808+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (9, 'La auditoría registró eventos', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) > 0 FROM historial_cambios', '2026-11-30 16:57:15.539711+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (10, 'La auditoría nunca guarda hash_contrasena', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT NOT EXISTS (SELECT 1 FROM historial_cambios WHERE datos_nuevos ? ''hash_contrasena'' OR datos_anteriores ? ''hash_contrasena'')', '2026-11-30 16:57:15.541418+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (11, 'Productor con identificación duplicada', 'rechazo esperado', 'OK', '23505', '23505', 'duplicate key value violates unique constraint "ux_productor_identificacion"', 'INSERT INTO productor (identificacion, nombre) VALUES (''demo-0001'',''Duplicado'')', '2026-11-30 16:57:15.543039+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (12, 'Usuario con correo duplicado (sin distinguir mayúsculas)', 'rechazo esperado', 'OK', '23505', '23505', 'duplicate key value violates unique constraint "ux_usuario_correo"', 'INSERT INTO usuario (nombre_usuario, correo_login) VALUES (''otro_usuario'',''DEMO.ADMIN@EXAMPLE.TEST'')', '2026-11-30 16:57:15.546024+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (13, 'Parcela con área negativa', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "parcela" violates check constraint "ck_parcela_area"', 'INSERT INTO parcela (id_productor,nombre,area,id_unidad_area)
     SELECT id_productor,''DEMO Mala'',-1,(SELECT id_unidad FROM unidad_medida WHERE simbolo=''ha'') FROM productor LIMIT 1', '2026-11-30 16:57:15.548168+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (14, 'Parcela con latitud fuera de rango', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "parcela" violates check constraint "ck_parcela_lat"', 'INSERT INTO parcela (id_productor,nombre,area,id_unidad_area,latitud,longitud)
     SELECT id_productor,''DEMO Mala'',1,(SELECT id_unidad FROM unidad_medida WHERE simbolo=''ha''),95,-84 FROM productor LIMIT 1', '2026-11-30 16:57:15.550546+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (15, 'Parcela con latitud sin longitud', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "parcela" violates check constraint "ck_parcela_coords"', 'INSERT INTO parcela (id_productor,nombre,area,id_unidad_area,latitud)
     SELECT id_productor,''DEMO Mala'',1,(SELECT id_unidad FROM unidad_medida WHERE simbolo=''ha''),10 FROM productor LIMIT 1', '2026-11-30 16:57:15.553385+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (16, 'Parcela huérfana (productor inexistente)', 'rechazo esperado', 'OK', '23503', '23503', 'insert or update on table "parcela" violates foreign key constraint "parcela_id_productor_fkey"', 'INSERT INTO parcela (id_productor,nombre,area,id_unidad_area)
     VALUES (999999,''DEMO Huérfana'',1,(SELECT id_unidad FROM unidad_medida WHERE simbolo=''ha''))', '2026-11-30 16:57:15.556154+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (17, 'Muestra con código duplicado en la misma parcela', 'rechazo esperado', 'OK', '23505', '23505', 'duplicate key value violates unique constraint "ux_muestra_parcela_codigo"', 'INSERT INTO muestra_suelo (id_parcela,codigo_muestra,fecha_muestreo,profundidad_hasta,id_unidad_profundidad,id_usuario_registra)
     SELECT m.id_parcela,m.codigo_muestra,current_date,20,m.id_unidad_profundidad,m.id_usuario_registra
       FROM muestra_suelo m WHERE m.codigo_muestra=''DEMO-M-001''', '2026-11-30 16:57:15.559733+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (18, 'Muestra con fecha futura', 'rechazo esperado', 'OK', 'P0002', 'P0002', 'La fecha de muestreo (2026-12-10) no puede ser futura.', 'INSERT INTO muestra_suelo (id_parcela,codigo_muestra,fecha_muestreo,profundidad_hasta,id_unidad_profundidad,id_usuario_registra)
     SELECT m.id_parcela,''DEMO-FUT'',current_date + 10,20,m.id_unidad_profundidad,m.id_usuario_registra
       FROM muestra_suelo m LIMIT 1', '2026-11-30 16:57:15.562217+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (19, 'Muestra con profundidad inválida (hasta <= desde)', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "muestra_suelo" violates check constraint "ck_muestra_prof"', 'INSERT INTO muestra_suelo (id_parcela,codigo_muestra,fecha_muestreo,profundidad_desde,profundidad_hasta,id_unidad_profundidad,id_usuario_registra)
     SELECT m.id_parcela,''DEMO-PROF'',current_date,30,10,m.id_unidad_profundidad,m.id_usuario_registra
       FROM muestra_suelo m LIMIT 1', '2026-11-30 16:57:15.564542+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (20, 'Análisis de origen laboratorio sin laboratorio', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "analisis_suelo" violates check constraint "ck_analisis_lab"', 'INSERT INTO analisis_suelo (id_muestra,fecha_analisis,origen_datos)
     SELECT id_muestra,current_date,''laboratorio'' FROM muestra_suelo LIMIT 1', '2026-11-30 16:57:15.566328+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (21, 'Análisis anterior a la fecha de muestreo', 'rechazo esperado', 'OK', 'P0002', 'P0002', 'La fecha de análisis (2026-06-09) no puede ser anterior al muestreo (2026-06-10).', 'INSERT INTO analisis_suelo (id_muestra,fecha_analisis,origen_datos)
     SELECT id_muestra,fecha_muestreo - 1,''manual'' FROM muestra_suelo LIMIT 1', '2026-11-30 16:57:15.568107+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (22, 'Análisis huérfano (muestra inexistente)', 'rechazo esperado', 'OK', '23503', '23503', 'insert or update on table "analisis_suelo" violates foreign key constraint "analisis_suelo_id_muestra_fkey"', 'INSERT INTO analisis_suelo (id_muestra,fecha_analisis,origen_datos) VALUES (999999,current_date,''manual'')', '2026-11-30 16:57:15.571143+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (23, 'Resultado duplicado del mismo parámetro en un análisis', 'rechazo esperado', 'OK', '23505', '23505', 'duplicate key value violates unique constraint "ux_resultado_analisis_param"', 'INSERT INTO resultado_analisis (id_analisis,id_parametro,valor_numerico,id_unidad)
     SELECT r.id_analisis,r.id_parametro,7,r.id_unidad FROM resultado_analisis r
      WHERE r.valor_numerico IS NOT NULL LIMIT 1', '2026-11-30 16:57:15.573878+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (24, 'Resultado con valor numérico Y texto a la vez', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "resultado_analisis" violates check constraint "ck_resultado_valor"', 'INSERT INTO resultado_analisis (id_analisis,id_parametro,valor_numerico,valor_texto,id_unidad)
     SELECT a.id_analisis,(SELECT id_parametro FROM parametro_suelo WHERE codigo=''CE''),1,''x'',
            (SELECT id_unidad FROM unidad_medida WHERE simbolo=''dS/m'') FROM analisis_suelo a LIMIT 1', '2026-11-30 16:57:15.576007+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (25, 'Resultado numérico sin unidad', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "resultado_analisis" violates check constraint "ck_resultado_unidad"', 'INSERT INTO resultado_analisis (id_analisis,id_parametro,valor_numerico)
     SELECT a.id_analisis,(SELECT id_parametro FROM parametro_suelo WHERE codigo=''CE''),1 FROM analisis_suelo a LIMIT 1', '2026-11-30 16:57:15.578235+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (26, 'Resultado con unidad de magnitud incompatible (pH en kg/ha)', 'rechazo esperado', 'OK', 'P0005', 'P0005', 'Unidad incompatible para el parámetro 8 (esperada magnitud intercambio_cationico, recibida dosis_por_area).', 'INSERT INTO resultado_analisis (id_analisis,id_parametro,valor_numerico,id_unidad)
     SELECT a.id_analisis,(SELECT id_parametro FROM parametro_suelo WHERE codigo=''CIC''),5,
            (SELECT id_unidad FROM unidad_medida WHERE simbolo=''kg/ha'') FROM analisis_suelo a LIMIT 1', '2026-11-30 16:57:15.580902+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (27, 'Resultado de texto en un parámetro numérico', 'rechazo esperado', 'OK', 'SU004', 'SU004', 'El parámetro 9 es numérico: use valor_numerico.', 'INSERT INTO resultado_analisis (id_analisis,id_parametro,valor_texto)
     SELECT a.id_analisis,(SELECT id_parametro FROM parametro_suelo WHERE codigo=''CE''),''abc'' FROM analisis_suelo a LIMIT 1', '2026-11-30 16:57:15.583998+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (28, 'Modificar resultados de un análisis validado', 'rechazo esperado', 'OK', 'P0003', 'P0003', 'El análisis 1 está cerrado y sus resultados no pueden modificarse.', 'WITH v AS (UPDATE analisis_suelo SET estado=''validado''
                 WHERE id_analisis = (SELECT min(id_analisis) FROM analisis_suelo) RETURNING id_analisis)
     UPDATE resultado_analisis SET valor_numerico = valor_numerico + 1
      WHERE id_analisis = (SELECT id_analisis FROM v) AND valor_numerico IS NOT NULL', '2026-11-30 16:57:15.586368+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (29, 'Requerimiento con mínimo mayor que máximo', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "requerimiento_cultivo" violates check constraint "ck_req_orden"', 'INSERT INTO requerimiento_cultivo (id_cultivo,id_parametro,valor_min,valor_max,id_unidad,fuente_referencia,vigencia_desde)
     SELECT c.id_cultivo,p.id_parametro,10,5,p.id_unidad_predeterminada,''fuente'',date ''2030-01-01''
       FROM cultivo c, parametro_suelo p WHERE p.codigo=''PH'' LIMIT 1', '2026-11-30 16:57:15.590876+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (30, 'Requerimiento sin fuente de referencia', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "requerimiento_cultivo" violates check constraint "ck_req_fuente"', 'INSERT INTO requerimiento_cultivo (id_cultivo,id_parametro,valor_min,id_unidad,fuente_referencia,vigencia_desde)
     SELECT c.id_cultivo,p.id_parametro,1,p.id_unidad_predeterminada,''   '',date ''2031-01-01''
       FROM cultivo c, parametro_suelo p WHERE p.codigo=''PH'' LIMIT 1', '2026-11-30 16:57:15.593386+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (31, 'Recomendación sin justificación', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "recomendacion" violates check constraint "ck_reco_just"', 'INSERT INTO recomendacion (id_analisis,id_usuario_autor,tipo,descripcion,justificacion)
     SELECT a.id_analisis,(SELECT min(id_usuario) FROM usuario),''manejo'',''desc'',''   '' FROM analisis_suelo a LIMIT 1', '2026-11-30 16:57:15.595852+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (32, 'Recomendación sin autor ni regla', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "recomendacion" violates check constraint "ck_reco_autoria"', 'INSERT INTO recomendacion (id_analisis,tipo,descripcion,justificacion)
     SELECT a.id_analisis,''manejo'',''desc'',''justificación'' FROM analisis_suelo a LIMIT 1', '2026-11-30 16:57:15.597927+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (33, 'Detalle con dosis sin unidad', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "detalle_recomendacion" violates check constraint "ck_detalle_unidad"', 'INSERT INTO detalle_recomendacion (id_recomendacion,accion,dosis)
     SELECT id_recomendacion,''accion'',5 FROM recomendacion LIMIT 1', '2026-11-30 16:57:15.599797+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (34, 'Borrado físico de parcela (debe usarse baja lógica)', 'rechazo esperado', 'OK', 'P0001', 'P0001', 'Borrado físico no permitido en parcela. Use baja lógica (estado/activo) o anule el registro.', 'DELETE FROM parcela', '2026-11-30 16:57:15.602797+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (35, 'Borrado físico de análisis', 'rechazo esperado', 'OK', 'P0001', 'P0001', 'Borrado físico no permitido en analisis_suelo. Use baja lógica (estado/activo) o anule el registro.', 'DELETE FROM analisis_suelo', '2026-11-30 16:57:15.605211+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (36, 'Borrado físico de resultados', 'rechazo esperado', 'OK', 'P0001', 'P0001', 'Borrado físico no permitido en resultado_analisis. Use baja lógica (estado/activo) o anule el registro.', 'DELETE FROM resultado_analisis', '2026-11-30 16:57:15.60853+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (37, 'El historial de cambios no puede modificarse', 'rechazo esperado', 'OK', 'P0001', 'P0001', 'historial_cambios es de solo inserción.', 'UPDATE historial_cambios SET resumen = ''alterado''', '2026-11-30 16:57:15.611079+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (38, 'Estado de usuario inválido', 'rechazo esperado', 'OK', '23514', '23514', 'new row for relation "usuario" violates check constraint "ck_usuario_estado"', 'UPDATE usuario SET estado = ''eliminado''', '2026-11-30 16:57:15.613595+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (39, 'Productor consulta las 4 vistas', 'permiso (rol_productor_suelos)', 'OK', NULL, NULL, 'Operación permitida', 'SELECT set_config(''app.id_productor'', (SELECT ''1''), true);
     SELECT count(*) FROM suelos.v_historial_analisis_parcela;
     SELECT count(*) FROM suelos.v_resultados_analisis;
     SELECT count(*) FROM suelos.v_parametros_vs_cultivo;
     SELECT count(*) FROM suelos.v_recomendaciones_analisis', '2026-11-30 16:57:15.616271+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (40, 'Productor no puede leer datos privados del técnico', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT NOT has_column_privilege(''rol_productor_suelos'',''suelos.tecnico'',''identificacion'',''SELECT'')
        AND NOT has_column_privilege(''rol_productor_suelos'',''suelos.tecnico'',''telefono'',''SELECT'')
        AND NOT has_column_privilege(''rol_productor_suelos'',''suelos.tecnico'',''correo'',''SELECT'')', '2026-11-30 16:57:15.633739+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (41, 'Técnico registra muestra, análisis y resultado', 'permiso (rol_tecnico_suelos)', 'OK', NULL, NULL, 'Operación permitida', 'SELECT set_config(''app.id_tecnico'', (SELECT id_tecnico::text FROM suelos.tecnico WHERE identificacion=''DEMO-T-0001''), true);
     INSERT INTO suelos.muestra_suelo (id_parcela,codigo_muestra,fecha_muestreo,profundidad_hasta,id_unidad_profundidad,id_usuario_registra)
       SELECT id_parcela,''DEMO-TMP'',current_date,20,id_unidad_profundidad,id_usuario_registra FROM suelos.muestra_suelo LIMIT 1;
     INSERT INTO suelos.analisis_suelo (id_muestra,fecha_analisis,origen_datos)
       SELECT id_muestra,current_date,''manual'' FROM suelos.muestra_suelo WHERE codigo_muestra=''DEMO-TMP'';
     INSERT INTO suelos.resultado_analisis (id_analisis,id_parametro,valor_numerico,id_unidad)
       SELECT a.id_analisis,p.id_parametro,6,p.id_unidad_predeterminada
         FROM suelos.analisis_suelo a JOIN suelos.muestra_suelo m USING (id_muestra), suelos.parametro_suelo p
        WHERE m.codigo_muestra=''DEMO-TMP'' AND p.codigo=''PH''', '2026-11-30 16:57:15.636092+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (42, 'Un productor no ve parcelas ni análisis de otro productor', 'rechazo esperado', 'OK', 'P0998', 'P0998', 'P0998', 'SELECT set_config(''app.id_productor'', (SELECT id_productor::text FROM suelos.productor WHERE identificacion=''DEMO-0002''), true);
     SET LOCAL ROLE rol_productor_suelos;
     DO $d$ BEGIN
       IF (SELECT count(*) FROM suelos.parcela) = 1 AND NOT EXISTS (SELECT 1 FROM suelos.analisis_suelo)
       THEN RAISE EXCEPTION USING ERRCODE=''P0998''; END IF;
     END $d$', '2026-11-30 16:57:15.642467+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (43, 'Administrador no puede vaciar el historial', 'rechazo esperado', 'OK', '42501', '42501', 'permission denied for table historial_cambios', 'SET LOCAL ROLE rol_admin_suelos; TRUNCATE suelos.historial_cambios', '2026-11-30 16:57:15.644959+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (44, 'Administrador no puede insertar eventos falsos en el historial', 'rechazo esperado', 'OK', '42501', '42501', 'permission denied for table historial_cambios', 'SET LOCAL ROLE rol_admin_suelos;
     INSERT INTO suelos.historial_cambios (entidad,id_registro,accion) VALUES (''x'',''1'',''INSERT'')', '2026-11-30 16:57:15.647041+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (45, 'Administrador no puede vaciar resultados (evita el bloqueo de borrado)', 'rechazo esperado', 'OK', '42501', '42501', 'permission denied for table resultado_analisis', 'SET LOCAL ROLE rol_admin_suelos; TRUNCATE suelos.resultado_analisis', '2026-11-30 16:57:15.648582+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (46, 'Devolver a borrador un análisis validado', 'rechazo esperado', 'OK', 'P0003', 'P0003', 'El análisis 1 está validado: solo puede anularse.', 'UPDATE analisis_suelo SET estado=''validado'' WHERE id_analisis=(SELECT min(id_analisis) FROM analisis_suelo);
     UPDATE analisis_suelo SET estado=''borrador'' WHERE id_analisis=(SELECT min(id_analisis) FROM analisis_suelo)', '2026-11-30 16:57:15.65017+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (47, 'Reactivar un análisis anulado', 'rechazo esperado', 'OK', 'P0003', 'P0003', 'El análisis 1 está anulado y no puede modificarse.', 'UPDATE analisis_suelo SET estado=''anulado'' WHERE id_analisis=(SELECT min(id_analisis) FROM analisis_suelo);
     UPDATE analisis_suelo SET estado=''registrado'' WHERE id_analisis=(SELECT min(id_analisis) FROM analisis_suelo)', '2026-11-30 16:57:15.653534+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (48, 'Sacar un resultado de un análisis validado moviéndolo a otro', 'rechazo esperado', 'OK', 'P0003', 'P0003', 'El análisis 1 está cerrado y sus resultados no pueden modificarse.', 'UPDATE analisis_suelo SET estado=''validado'' WHERE id_analisis=(SELECT min(id_analisis) FROM analisis_suelo);
     UPDATE resultado_analisis SET id_analisis=(SELECT max(id_analisis) FROM analisis_suelo), numero_replica=99
      WHERE id_analisis=(SELECT min(id_analisis) FROM analisis_suelo)', '2026-11-30 16:57:15.655883+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (49, 'Un análisis validado sí se puede anular', 'permiso (rol_admin_suelos)', 'OK', NULL, NULL, 'Operación permitida', 'UPDATE suelos.analisis_suelo SET estado=''validado'' WHERE id_analisis=(SELECT min(id_analisis) FROM suelos.analisis_suelo);
     UPDATE suelos.analisis_suelo SET estado=''anulado'' WHERE id_analisis=(SELECT min(id_analisis) FROM suelos.analisis_suelo)', '2026-11-30 16:57:15.658402+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (50, 'La comparación con cultivos excluye análisis anulados', 'rechazo esperado', 'OK', 'P0998', 'P0998', 'P0998', 'UPDATE analisis_suelo SET estado=''anulado'';
     DO $d$ BEGIN
       IF NOT EXISTS (SELECT 1 FROM suelos.v_parametros_vs_cultivo) THEN RAISE EXCEPTION USING ERRCODE=''P0998''; END IF;
     END $d$', '2026-11-30 16:57:15.661537+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (51, 'Mover la fecha de muestreo después de la fecha del análisis', 'rechazo esperado', 'OK', 'P0002', 'P0002', 'La fecha de muestreo (2026-11-30) no puede ser posterior a sus análisis.', 'UPDATE muestra_suelo SET fecha_muestreo=current_date WHERE codigo_muestra=''DEMO-M-001''', '2026-11-30 16:57:15.67886+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (52, 'Área de parcela con una unidad que no es de área', 'rechazo esperado', 'OK', 'P0005', 'P0005', 'El área de la parcela requiere una unidad de área.', 'UPDATE parcela SET id_unidad_area=(SELECT id_unidad FROM unidad_medida WHERE simbolo=''pH'')', '2026-11-30 16:57:15.680997+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (53, 'Profundidad de muestra con una unidad que no es de longitud', 'rechazo esperado', 'OK', 'P0005', 'P0005', 'La profundidad de la muestra requiere una unidad de longitud.', 'UPDATE muestra_suelo SET id_unidad_profundidad=(SELECT id_unidad FROM unidad_medida WHERE simbolo=''ha'')', '2026-11-30 16:57:15.683222+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (54, 'Requerimiento de cultivo con unidad incompatible', 'rechazo esperado', 'OK', 'P0005', 'P0005', 'Unidad incompatible para el parámetro 1 (esperada magnitud adimensional, recibida dosis_por_area).', 'UPDATE requerimiento_cultivo SET id_unidad=(SELECT id_unidad FROM unidad_medida WHERE simbolo=''kg/ha'')', '2026-11-30 16:57:15.685231+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (55, 'Requerimiento numérico sobre un parámetro de texto', 'rechazo esperado', 'OK', 'SU004', 'SU004', 'El parámetro 12 es de texto: no admite rangos numéricos.', 'UPDATE requerimiento_cultivo SET id_parametro=(SELECT id_parametro FROM parametro_suelo WHERE codigo=''TEXTURA'')
      WHERE id_requerimiento=(SELECT min(id_requerimiento) FROM requerimiento_cultivo)', '2026-11-30 16:57:15.687443+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (56, 'Existen las 20 tablas del esquema', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) = 20 FROM information_schema.tables WHERE table_schema=''suelos'' AND table_type=''BASE TABLE''', '2026-11-30 16:57:15.689387+00');
INSERT INTO demostracion.resultado_pruebas OVERRIDING SYSTEM VALUE VALUES (57, 'RLS habilitado en tablas de datos operativos', 'condición', 'OK', NULL, NULL, 'Condición cumplida', 'SELECT count(*) = 7 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname=''suelos'' AND c.relrowsecurity', '2026-11-30 16:57:15.6943+00');


--
-- Data for Name: analisis_suelo; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.analisis_suelo OVERRIDING SYSTEM VALUE VALUES (1, 1, '2026-06-20', NULL, NULL, 1, 'manual', 'registrado', NULL, NULL, NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.analisis_suelo OVERRIDING SYSTEM VALUE VALUES (2, 2, '2026-01-25', '2026-01-20', 1, 1, 'laboratorio', 'registrado', NULL, 'INFORME-DEMO-001', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.analisis_suelo OVERRIDING SYSTEM VALUE VALUES (3, 3, '2026-03-15', '2026-03-10', 1, 1, 'laboratorio', 'registrado', NULL, 'INFORME-DEMO-003', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: categoria_parametro; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.categoria_parametro OVERRIDING SYSTEM VALUE VALUES (1, 'fisico', 'Propiedades físicas del suelo');
INSERT INTO suelos.categoria_parametro OVERRIDING SYSTEM VALUE VALUES (2, 'quimico', 'Propiedades químicas y nutrientes');
INSERT INTO suelos.categoria_parametro OVERRIDING SYSTEM VALUE VALUES (3, 'biologico', 'Indicadores biológicos');


--
-- Data for Name: cultivo; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.cultivo OVERRIDING SYSTEM VALUE VALUES (1, 'DEMO Cultivo A', 'Variedad ficticia', 'Cultivo ficticio para pruebas', 120, true, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00', NULL, NULL);


--
-- Data for Name: detalle_recomendacion; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.detalle_recomendacion OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Acción ficticia de prueba', 'Insumo ficticio', 1.0000, 12, 'Frecuencia ficticia', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: historial_cambios; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (1, NULL, 'parametro_suelo', '1', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "PH", "nombre": "pH", "tipo_dato": "numerico", "descripcion": "Acidez/alcalinidad", "id_categoria": 2, "id_parametro": 1, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 1}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (2, NULL, 'parametro_suelo', '2', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "MO", "nombre": "Materia orgánica", "tipo_dato": "numerico", "descripcion": "Contenido de materia orgánica", "id_categoria": 2, "id_parametro": 2, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 2}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (3, NULL, 'parametro_suelo', '3', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "HUMEDAD", "nombre": "Humedad", "tipo_dato": "numerico", "descripcion": "Contenido de humedad", "id_categoria": 1, "id_parametro": 3, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 2}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (4, NULL, 'parametro_suelo', '4', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "C_MICROBIANO", "nombre": "Carbono de biomasa microbiana", "tipo_dato": "numerico", "descripcion": "Indicador biológico", "id_categoria": 3, "id_parametro": 4, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 3}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (5, NULL, 'parametro_suelo', '5', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "N_TOTAL", "nombre": "Nitrógeno", "tipo_dato": "numerico", "descripcion": "Nitrógeno", "id_categoria": 2, "id_parametro": 5, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 3}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (6, NULL, 'parametro_suelo', '6', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "P_DISP", "nombre": "Fósforo", "tipo_dato": "numerico", "descripcion": "Fósforo", "id_categoria": 2, "id_parametro": 6, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 3}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (7, NULL, 'parametro_suelo', '7', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "K_INTERC", "nombre": "Potasio", "tipo_dato": "numerico", "descripcion": "Potasio", "id_categoria": 2, "id_parametro": 7, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 5}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (8, NULL, 'parametro_suelo', '8', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "CIC", "nombre": "Capacidad de intercambio catiónico", "tipo_dato": "numerico", "descripcion": "CIC", "id_categoria": 2, "id_parametro": 8, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 5}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (9, NULL, 'parametro_suelo', '9', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "CE", "nombre": "Conductividad eléctrica", "tipo_dato": "numerico", "descripcion": "Conductividad eléctrica del extracto", "id_categoria": 2, "id_parametro": 9, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 6}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (10, NULL, 'parametro_suelo', '10', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "DENS_APARENTE", "nombre": "Densidad aparente", "tipo_dato": "numerico", "descripcion": "Densidad aparente del suelo", "id_categoria": 1, "id_parametro": 10, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 7}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (11, NULL, 'parametro_suelo', '11', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "UFC_BACTERIAS", "nombre": "Conteo de bacterias", "tipo_dato": "numerico", "descripcion": "Bacterias cultivables", "id_categoria": 3, "id_parametro": 11, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": 8}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (12, NULL, 'parametro_suelo', '12', 'INSERT', '2026-11-30 16:57:15.076857+00', 'Registro creado', NULL, '{"activo": true, "codigo": "TEXTURA", "nombre": "Textura", "tipo_dato": "texto", "descripcion": "Clase textural del suelo", "id_categoria": 1, "id_parametro": 12, "fecha_creacion": "2026-11-30T16:57:15.076857+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.076857+00:00", "id_unidad_predeterminada": null}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (13, NULL, 'usuario', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "activo", "id_usuario": 1, "correo_login": "demo.admin@example.test", "ultimo_acceso": null, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "nombre_usuario": "demo_admin", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (14, NULL, 'usuario', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "activo", "id_usuario": 2, "correo_login": "demo.tecnico@example.test", "ultimo_acceso": null, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "nombre_usuario": "demo_tecnico", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (15, NULL, 'usuario', '3', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "activo", "id_usuario": 3, "correo_login": "demo.productor@example.test", "ultimo_acceso": null, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "nombre_usuario": "demo_productor", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (16, 2, 'productor', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"correo": "demo.productor@example.test", "estado": "activo", "nombre": "DEMO Productor", "telefono": "0000-0001", "apellidos": "Ficticio Uno", "direccion": "Dirección ficticia", "id_usuario": 3, "id_productor": 1, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "identificacion": "DEMO-0001", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (17, 2, 'productor', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"correo": null, "estado": "activo", "nombre": "DEMO Productora", "telefono": null, "apellidos": "Ficticia Dos", "direccion": null, "id_usuario": null, "id_productor": 2, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "identificacion": "DEMO-0002", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (18, 2, 'tecnico', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"correo": null, "estado": "activo", "nombre": "DEMO Técnico", "telefono": null, "apellidos": "Ficticio", "id_tecnico": 1, "id_usuario": 2, "especialidad": "Edafología (ficticio)", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "identificacion": "DEMO-T-0001", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "institucion_licencia": null}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (19, 2, 'laboratorio', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"activo": true, "correo": "lab@example.test", "nombre": "DEMO Laboratorio de Suelos", "contacto": "Contacto ficticio", "telefono": null, "ubicacion": null, "acreditacion": "Acreditación ficticia", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_laboratorio": 1, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (20, 2, 'parcela', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"area": 2.5000, "srid": 4326, "estado": "activa", "nombre": "DEMO Parcela Norte", "latitud": 10.000000, "longitud": -84.000000, "id_parcela": 1, "id_productor": 1, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_unidad_area": 9, "ubicacion_textual": "Ubicación ficticia norte", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (21, 2, 'parcela', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"area": 1.2000, "srid": 4326, "estado": "activa", "nombre": "DEMO Parcela Sur", "latitud": 9.990000, "longitud": -84.010000, "id_parcela": 2, "id_productor": 1, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_unidad_area": 9, "ubicacion_textual": "Ubicación ficticia sur", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (22, 2, 'parcela', '3', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"area": 8000.0000, "srid": 4326, "estado": "activa", "nombre": "DEMO Parcela Este", "latitud": null, "longitud": null, "id_parcela": 3, "id_productor": 2, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_unidad_area": 10, "ubicacion_textual": "Ubicación ficticia este", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (23, 2, 'muestra_suelo', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "activa", "id_muestra": 1, "id_parcela": 1, "observaciones": null, "codigo_muestra": "DEMO-M-002", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "fecha_muestreo": "2026-06-10", "metodo_muestreo": "Método ficticio", "profundidad_desde": 0.00, "profundidad_hasta": 20.00, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_usuario_registra": 2, "id_unidad_profundidad": 11}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (24, 2, 'muestra_suelo', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "activa", "id_muestra": 2, "id_parcela": 1, "observaciones": null, "codigo_muestra": "DEMO-M-001", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "fecha_muestreo": "2026-01-15", "metodo_muestreo": "Método ficticio", "profundidad_desde": 0.00, "profundidad_hasta": 20.00, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_usuario_registra": 2, "id_unidad_profundidad": 11}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (25, 2, 'muestra_suelo', '3', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "activa", "id_muestra": 3, "id_parcela": 2, "observaciones": null, "codigo_muestra": "DEMO-M-003", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "fecha_muestreo": "2026-03-05", "metodo_muestreo": "Método ficticio", "profundidad_desde": 0.00, "profundidad_hasta": 20.00, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_usuario_registra": 2, "id_unidad_profundidad": 11}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (26, 2, 'analisis_suelo', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "registrado", "id_muestra": 1, "id_tecnico": 1, "id_analisis": 1, "origen_datos": "manual", "observaciones": null, "fecha_analisis": "2026-06-20", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_laboratorio": null, "fecha_recepcion": null, "referencia_informe": null, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_analisis_reemplazado": null}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (27, 2, 'analisis_suelo', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "registrado", "id_muestra": 2, "id_tecnico": 1, "id_analisis": 2, "origen_datos": "laboratorio", "observaciones": null, "fecha_analisis": "2026-01-25", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_laboratorio": 1, "fecha_recepcion": "2026-01-20", "referencia_informe": "INFORME-DEMO-001", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_analisis_reemplazado": null}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (28, 2, 'analisis_suelo', '3', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"estado": "registrado", "id_muestra": 3, "id_tecnico": 1, "id_analisis": 3, "origen_datos": "laboratorio", "observaciones": null, "fecha_analisis": "2026-03-15", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_laboratorio": 1, "fecha_recepcion": "2026-03-10", "referencia_informe": "INFORME-DEMO-003", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_analisis_reemplazado": null}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (29, 2, 'resultado_analisis', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 2, "id_analisis": 1, "observacion": null, "valor_texto": null, "id_parametro": 3, "id_resultado": 1, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 22.000000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (30, 2, 'resultado_analisis', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 2, "id_analisis": 1, "observacion": null, "valor_texto": null, "id_parametro": 2, "id_resultado": 2, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 3.500000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (31, 2, 'resultado_analisis', '3', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 1, "id_analisis": 1, "observacion": null, "valor_texto": null, "id_parametro": 1, "id_resultado": 3, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 6.100000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (32, 2, 'resultado_analisis', '4', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": null, "id_analisis": 2, "observacion": null, "valor_texto": "Textura ficticia", "id_parametro": 12, "id_resultado": 4, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": null, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (33, 2, 'resultado_analisis', '5', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 3, "id_analisis": 2, "observacion": null, "valor_texto": null, "id_parametro": 6, "id_resultado": 5, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 12.000000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (34, 2, 'resultado_analisis', '6', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 2, "id_analisis": 2, "observacion": null, "valor_texto": null, "id_parametro": 2, "id_resultado": 6, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 3.200000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (35, 2, 'resultado_analisis', '7', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 1, "id_analisis": 2, "observacion": null, "valor_texto": null, "id_parametro": 1, "id_resultado": 7, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 5.500000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (36, 2, 'resultado_analisis', '8', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 3, "id_analisis": 3, "observacion": null, "valor_texto": null, "id_parametro": 4, "id_resultado": 8, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 150.000000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (37, 2, 'resultado_analisis', '9', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"metodo": "Método ficticio", "id_unidad": 1, "id_analisis": 3, "observacion": null, "valor_texto": null, "id_parametro": 1, "id_resultado": 9, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "numero_replica": 1, "valor_numerico": 4.900000, "limite_deteccion": null, "indicador_calidad": "valido", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (38, 2, 'cultivo', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"activo": true, "nombre": "DEMO Cultivo A", "variedad": "Variedad ficticia", "ciclo_dias": 120, "id_cultivo": 1, "descripcion": "Cultivo ficticio para pruebas", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (39, 2, 'requerimiento_cultivo', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"id_unidad": 1, "valor_max": 6.000000, "valor_min": 5.000000, "id_cultivo": 1, "id_parametro": 1, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "vigencia_desde": "2026-01-01", "vigencia_hasta": null, "condicion_etapa": "general", "id_requerimiento": 1, "fuente_referencia": "DATO FICTICIO DE PRUEBA - NO USAR AGRONOMICAMENTE", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (40, 2, 'requerimiento_cultivo', '2', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"id_unidad": 2, "valor_max": null, "valor_min": 3.000000, "id_cultivo": 1, "id_parametro": 2, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "vigencia_desde": "2026-01-01", "vigencia_hasta": null, "condicion_etapa": "general", "id_requerimiento": 2, "fuente_referencia": "DATO FICTICIO DE PRUEBA - NO USAR AGRONOMICAMENTE", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (41, 2, 'requerimiento_cultivo', '3', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"id_unidad": 3, "valor_max": 40.000000, "valor_min": 15.000000, "id_cultivo": 1, "id_parametro": 6, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "vigencia_desde": "2026-01-01", "vigencia_hasta": null, "condicion_etapa": "general", "id_requerimiento": 3, "fuente_referencia": "DATO FICTICIO DE PRUEBA - NO USAR AGRONOMICAMENTE", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (42, 2, 'regla_recomendacion', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"activo": true, "nombre": "DEMO Regla manual", "version": "1.0", "id_regla": 1, "prioridad": 100, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "fuente_tecnica": "DATO FICTICIO DE PRUEBA", "vigencia_desde": "2026-11-30", "vigencia_hasta": null, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "condicion_documentada": "Regla ficticia de prueba"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (43, 2, 'recomendacion', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"tipo": "manejo", "fecha": "2026-11-30", "estado": "emitida", "id_regla": null, "id_cultivo": 1, "descripcion": "RECOMENDACIÓN DE PRUEBA (ficticia)", "id_analisis": 2, "justificacion": "Justificación ficticia para pruebas de integridad", "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "vigencia_hasta": null, "id_recomendacion": 1, "id_usuario_autor": 2, "version_referencia": "DEMO-1.0", "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00"}');
INSERT INTO suelos.historial_cambios OVERRIDING SYSTEM VALUE VALUES (44, 2, 'detalle_recomendacion', '1', 'INSERT', '2026-11-30 16:57:15.361909+00', 'Registro creado', NULL, '{"dosis": 1.0000, "accion": "Acción ficticia de prueba", "frecuencia": "Frecuencia ficticia", "observaciones": null, "fecha_creacion": "2026-11-30T16:57:15.361909+00:00", "id_unidad_dosis": 12, "insumo_sugerido": "Insumo ficticio", "id_recomendacion": 1, "fecha_actualizacion": "2026-11-30T16:57:15.361909+00:00", "id_detalle_recomendacion": 1}');


--
-- Data for Name: laboratorio; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.laboratorio OVERRIDING SYSTEM VALUE VALUES (1, 'DEMO Laboratorio de Suelos', 'Contacto ficticio', NULL, 'lab@example.test', NULL, 'Acreditación ficticia', true, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: muestra_suelo; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.muestra_suelo OVERRIDING SYSTEM VALUE VALUES (1, 1, 'DEMO-M-002', '2026-06-10', 0.00, 20.00, 11, 'Método ficticio', NULL, 2, 'activa', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.muestra_suelo OVERRIDING SYSTEM VALUE VALUES (2, 1, 'DEMO-M-001', '2026-01-15', 0.00, 20.00, 11, 'Método ficticio', NULL, 2, 'activa', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.muestra_suelo OVERRIDING SYSTEM VALUE VALUES (3, 2, 'DEMO-M-003', '2026-03-05', 0.00, 20.00, 11, 'Método ficticio', NULL, 2, 'activa', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: parametro_suelo; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (1, 2, 'PH', 'pH', 'Acidez/alcalinidad', 1, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (2, 2, 'MO', 'Materia orgánica', 'Contenido de materia orgánica', 2, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (3, 1, 'HUMEDAD', 'Humedad', 'Contenido de humedad', 2, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (4, 3, 'C_MICROBIANO', 'Carbono de biomasa microbiana', 'Indicador biológico', 3, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (5, 2, 'N_TOTAL', 'Nitrógeno', 'Nitrógeno', 3, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (6, 2, 'P_DISP', 'Fósforo', 'Fósforo', 3, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (7, 2, 'K_INTERC', 'Potasio', 'Potasio', 5, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (8, 2, 'CIC', 'Capacidad de intercambio catiónico', 'CIC', 5, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (9, 2, 'CE', 'Conductividad eléctrica', 'Conductividad eléctrica del extracto', 6, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (10, 1, 'DENS_APARENTE', 'Densidad aparente', 'Densidad aparente del suelo', 7, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (11, 3, 'UFC_BACTERIAS', 'Conteo de bacterias', 'Bacterias cultivables', 8, 'numerico', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');
INSERT INTO suelos.parametro_suelo OVERRIDING SYSTEM VALUE VALUES (12, 1, 'TEXTURA', 'Textura', 'Clase textural del suelo', NULL, 'texto', true, '2026-11-30 16:57:15.076857+00', '2026-11-30 16:57:15.076857+00');


--
-- Data for Name: parcela; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.parcela OVERRIDING SYSTEM VALUE VALUES (1, 1, 'DEMO Parcela Norte', 2.5000, 9, 'Ubicación ficticia norte', 10.000000, -84.000000, 4326, 'activa', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.parcela OVERRIDING SYSTEM VALUE VALUES (2, 1, 'DEMO Parcela Sur', 1.2000, 9, 'Ubicación ficticia sur', 9.990000, -84.010000, 4326, 'activa', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.parcela OVERRIDING SYSTEM VALUE VALUES (3, 2, 'DEMO Parcela Este', 8000.0000, 10, 'Ubicación ficticia este', NULL, NULL, 4326, 'activa', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: productor; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.productor OVERRIDING SYSTEM VALUE VALUES (1, 3, 'DEMO-0001', 'DEMO Productor', 'Ficticio Uno', '0000-0001', 'demo.productor@example.test', 'Dirección ficticia', 'activo', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.productor OVERRIDING SYSTEM VALUE VALUES (2, NULL, 'DEMO-0002', 'DEMO Productora', 'Ficticia Dos', NULL, NULL, NULL, 'activo', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: recomendacion; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.recomendacion OVERRIDING SYSTEM VALUE VALUES (1, 2, 1, NULL, 2, '2026-11-30', 'manejo', 'RECOMENDACIÓN DE PRUEBA (ficticia)', 'Justificación ficticia para pruebas de integridad', 'DEMO-1.0', 'emitida', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: regla_recomendacion; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.regla_recomendacion OVERRIDING SYSTEM VALUE VALUES (1, 'DEMO Regla manual', '1.0', 'Regla ficticia de prueba', 100, true, 'DATO FICTICIO DE PRUEBA', '2026-11-30', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: requerimiento_cultivo; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.requerimiento_cultivo OVERRIDING SYSTEM VALUE VALUES (1, 1, 1, 5.000000, 6.000000, 1, 'general', 'DATO FICTICIO DE PRUEBA - NO USAR AGRONOMICAMENTE', '2026-01-01', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.requerimiento_cultivo OVERRIDING SYSTEM VALUE VALUES (2, 1, 2, 3.000000, NULL, 2, 'general', 'DATO FICTICIO DE PRUEBA - NO USAR AGRONOMICAMENTE', '2026-01-01', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.requerimiento_cultivo OVERRIDING SYSTEM VALUE VALUES (3, 1, 6, 15.000000, 40.000000, 3, 'general', 'DATO FICTICIO DE PRUEBA - NO USAR AGRONOMICAMENTE', '2026-01-01', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: resultado_analisis; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (1, 1, 3, 1, 22.000000, NULL, 2, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (2, 1, 2, 1, 3.500000, NULL, 2, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (3, 1, 1, 1, 6.100000, NULL, 1, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (4, 2, 12, 1, NULL, 'Textura ficticia', NULL, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (5, 2, 6, 1, 12.000000, NULL, 3, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (6, 2, 2, 1, 3.200000, NULL, 2, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (7, 2, 1, 1, 5.500000, NULL, 1, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (8, 3, 4, 1, 150.000000, NULL, 3, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.resultado_analisis OVERRIDING SYSTEM VALUE VALUES (9, 3, 1, 1, 4.900000, NULL, 1, 'Método ficticio', NULL, 'valido', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: rol; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.rol OVERRIDING SYSTEM VALUE VALUES (1, 'administrador', 'Mantiene catálogos, usuarios y roles');
INSERT INTO suelos.rol OVERRIDING SYSTEM VALUE VALUES (2, 'tecnico', 'Registra muestras, análisis y recomendaciones en parcelas asignadas');
INSERT INTO suelos.rol OVERRIDING SYSTEM VALUE VALUES (3, 'productor', 'Consulta y gestiona sus propias parcelas y resultados');


--
-- Data for Name: tecnico; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.tecnico OVERRIDING SYSTEM VALUE VALUES (1, 2, 'DEMO-T-0001', 'DEMO Técnico', 'Ficticio', 'Edafología (ficticio)', NULL, NULL, NULL, 'activo', '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: tecnico_parcela; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.tecnico_parcela VALUES (1, 1, '2026-11-30', true);
INSERT INTO suelos.tecnico_parcela VALUES (1, 2, '2026-11-30', true);


--
-- Data for Name: unidad_medida; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (1, 'pH', 'Unidades de pH', 'adimensional', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (2, '%', 'Porcentaje', 'porcentaje', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (3, 'mg/kg', 'Miligramos por kilogramo', 'concentracion', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (4, 'ppm', 'Partes por millón', 'concentracion', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (5, 'cmol/kg', 'Centimol de carga por kilogramo', 'intercambio_cationico', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (6, 'dS/m', 'Decisiemens por metro', 'conductividad', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (7, 'g/cm3', 'Gramos por centímetro cúbico', 'densidad', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (8, 'UFC/g', 'Unidades formadoras de colonias por gramo', 'conteo_microbiano', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (9, 'ha', 'Hectárea', 'area', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (10, 'm2', 'Metro cuadrado', 'area', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (11, 'cm', 'Centímetro', 'longitud', true);
INSERT INTO suelos.unidad_medida OVERRIDING SYSTEM VALUE VALUES (12, 'kg/ha', 'Kilogramos por hectárea', 'dosis_por_area', true);


--
-- Data for Name: usuario; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.usuario OVERRIDING SYSTEM VALUE VALUES (1, 'demo_admin', 'demo.admin@example.test', '$DEMO$hash-ficticio-admin', 'activo', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.usuario OVERRIDING SYSTEM VALUE VALUES (2, 'demo_tecnico', 'demo.tecnico@example.test', '$DEMO$hash-ficticio-tecnico', 'activo', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.usuario OVERRIDING SYSTEM VALUE VALUES (3, 'demo_productor', 'demo.productor@example.test', '$DEMO$hash-ficticio-productor', 'activo', NULL, '2026-11-30 16:57:15.361909+00', '2026-11-30 16:57:15.361909+00');


--
-- Data for Name: usuario_rol; Type: TABLE DATA; Schema: suelos; Owner: -
--

INSERT INTO suelos.usuario_rol VALUES (1, 1, '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.usuario_rol VALUES (2, 2, '2026-11-30 16:57:15.361909+00');
INSERT INTO suelos.usuario_rol VALUES (3, 3, '2026-11-30 16:57:15.361909+00');


--
-- Name: resultado_pruebas_numero_seq; Type: SEQUENCE SET; Schema: demostracion; Owner: -
--

SELECT pg_catalog.setval('demostracion.resultado_pruebas_numero_seq', 57, true);


--
-- Name: analisis_suelo_id_analisis_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.analisis_suelo_id_analisis_seq', 7, true);


--
-- Name: categoria_parametro_id_categoria_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.categoria_parametro_id_categoria_seq', 3, true);


--
-- Name: cultivo_id_cultivo_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.cultivo_id_cultivo_seq', 1, true);


--
-- Name: detalle_recomendacion_id_detalle_recomendacion_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.detalle_recomendacion_id_detalle_recomendacion_seq', 2, true);


--
-- Name: historial_cambios_id_evento_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.historial_cambios_id_evento_seq', 55, true);


--
-- Name: laboratorio_id_laboratorio_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.laboratorio_id_laboratorio_seq', 1, true);


--
-- Name: muestra_suelo_id_muestra_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.muestra_suelo_id_muestra_seq', 7, true);


--
-- Name: parametro_suelo_id_parametro_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.parametro_suelo_id_parametro_seq', 12, true);


--
-- Name: parcela_id_parcela_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.parcela_id_parcela_seq', 7, true);


--
-- Name: productor_id_productor_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.productor_id_productor_seq', 3, true);


--
-- Name: recomendacion_id_recomendacion_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.recomendacion_id_recomendacion_seq', 3, true);


--
-- Name: regla_recomendacion_id_regla_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.regla_recomendacion_id_regla_seq', 1, true);


--
-- Name: requerimiento_cultivo_id_requerimiento_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.requerimiento_cultivo_id_requerimiento_seq', 5, true);


--
-- Name: resultado_analisis_id_resultado_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.resultado_analisis_id_resultado_seq', 15, true);


--
-- Name: rol_id_rol_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.rol_id_rol_seq', 3, true);


--
-- Name: tecnico_id_tecnico_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.tecnico_id_tecnico_seq', 1, true);


--
-- Name: unidad_medida_id_unidad_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.unidad_medida_id_unidad_seq', 12, true);


--
-- Name: usuario_id_usuario_seq; Type: SEQUENCE SET; Schema: suelos; Owner: -
--

SELECT pg_catalog.setval('suelos.usuario_id_usuario_seq', 4, true);


--
-- Name: resultado_pruebas resultado_pruebas_pkey; Type: CONSTRAINT; Schema: demostracion; Owner: -
--

ALTER TABLE ONLY demostracion.resultado_pruebas
    ADD CONSTRAINT resultado_pruebas_pkey PRIMARY KEY (numero);


--
-- Name: analisis_suelo analisis_suelo_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.analisis_suelo
    ADD CONSTRAINT analisis_suelo_pkey PRIMARY KEY (id_analisis);


--
-- Name: categoria_parametro categoria_parametro_nombre_key; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.categoria_parametro
    ADD CONSTRAINT categoria_parametro_nombre_key UNIQUE (nombre);


--
-- Name: categoria_parametro categoria_parametro_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.categoria_parametro
    ADD CONSTRAINT categoria_parametro_pkey PRIMARY KEY (id_categoria);


--
-- Name: cultivo cultivo_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.cultivo
    ADD CONSTRAINT cultivo_pkey PRIMARY KEY (id_cultivo);


--
-- Name: detalle_recomendacion detalle_recomendacion_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.detalle_recomendacion
    ADD CONSTRAINT detalle_recomendacion_pkey PRIMARY KEY (id_detalle_recomendacion);


--
-- Name: historial_cambios historial_cambios_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.historial_cambios
    ADD CONSTRAINT historial_cambios_pkey PRIMARY KEY (id_evento);


--
-- Name: laboratorio laboratorio_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.laboratorio
    ADD CONSTRAINT laboratorio_pkey PRIMARY KEY (id_laboratorio);


--
-- Name: muestra_suelo muestra_suelo_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.muestra_suelo
    ADD CONSTRAINT muestra_suelo_pkey PRIMARY KEY (id_muestra);


--
-- Name: parametro_suelo parametro_suelo_codigo_key; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parametro_suelo
    ADD CONSTRAINT parametro_suelo_codigo_key UNIQUE (codigo);


--
-- Name: parametro_suelo parametro_suelo_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parametro_suelo
    ADD CONSTRAINT parametro_suelo_pkey PRIMARY KEY (id_parametro);


--
-- Name: parcela parcela_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parcela
    ADD CONSTRAINT parcela_pkey PRIMARY KEY (id_parcela);


--
-- Name: productor productor_id_usuario_key; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.productor
    ADD CONSTRAINT productor_id_usuario_key UNIQUE (id_usuario);


--
-- Name: productor productor_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.productor
    ADD CONSTRAINT productor_pkey PRIMARY KEY (id_productor);


--
-- Name: recomendacion recomendacion_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.recomendacion
    ADD CONSTRAINT recomendacion_pkey PRIMARY KEY (id_recomendacion);


--
-- Name: regla_recomendacion regla_recomendacion_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.regla_recomendacion
    ADD CONSTRAINT regla_recomendacion_pkey PRIMARY KEY (id_regla);


--
-- Name: requerimiento_cultivo requerimiento_cultivo_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.requerimiento_cultivo
    ADD CONSTRAINT requerimiento_cultivo_pkey PRIMARY KEY (id_requerimiento);


--
-- Name: resultado_analisis resultado_analisis_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.resultado_analisis
    ADD CONSTRAINT resultado_analisis_pkey PRIMARY KEY (id_resultado);


--
-- Name: rol rol_nombre_rol_key; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.rol
    ADD CONSTRAINT rol_nombre_rol_key UNIQUE (nombre_rol);


--
-- Name: rol rol_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.rol
    ADD CONSTRAINT rol_pkey PRIMARY KEY (id_rol);


--
-- Name: tecnico tecnico_id_usuario_key; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.tecnico
    ADD CONSTRAINT tecnico_id_usuario_key UNIQUE (id_usuario);


--
-- Name: tecnico_parcela tecnico_parcela_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.tecnico_parcela
    ADD CONSTRAINT tecnico_parcela_pkey PRIMARY KEY (id_tecnico, id_parcela);


--
-- Name: tecnico tecnico_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.tecnico
    ADD CONSTRAINT tecnico_pkey PRIMARY KEY (id_tecnico);


--
-- Name: unidad_medida unidad_medida_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.unidad_medida
    ADD CONSTRAINT unidad_medida_pkey PRIMARY KEY (id_unidad);


--
-- Name: unidad_medida unidad_medida_simbolo_key; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.unidad_medida
    ADD CONSTRAINT unidad_medida_simbolo_key UNIQUE (simbolo);


--
-- Name: usuario usuario_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.usuario
    ADD CONSTRAINT usuario_pkey PRIMARY KEY (id_usuario);


--
-- Name: usuario_rol usuario_rol_pkey; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.usuario_rol
    ADD CONSTRAINT usuario_rol_pkey PRIMARY KEY (id_usuario, id_rol);


--
-- Name: muestra_suelo ux_muestra_parcela_codigo; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.muestra_suelo
    ADD CONSTRAINT ux_muestra_parcela_codigo UNIQUE (id_parcela, codigo_muestra);


--
-- Name: parcela ux_parcela_prod_nombre; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parcela
    ADD CONSTRAINT ux_parcela_prod_nombre UNIQUE (id_productor, nombre);


--
-- Name: regla_recomendacion ux_regla_nombre_version; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.regla_recomendacion
    ADD CONSTRAINT ux_regla_nombre_version UNIQUE (nombre, version);


--
-- Name: requerimiento_cultivo ux_req_cultivo_param; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.requerimiento_cultivo
    ADD CONSTRAINT ux_req_cultivo_param UNIQUE (id_cultivo, id_parametro, condicion_etapa, vigencia_desde);


--
-- Name: resultado_analisis ux_resultado_analisis_param; Type: CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.resultado_analisis
    ADD CONSTRAINT ux_resultado_analisis_param UNIQUE (id_analisis, id_parametro, numero_replica);


--
-- Name: ix_analisis_estado; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_analisis_estado ON suelos.analisis_suelo USING btree (estado);


--
-- Name: ix_analisis_lab; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_analisis_lab ON suelos.analisis_suelo USING btree (id_laboratorio, fecha_analisis);


--
-- Name: ix_analisis_muestra_fecha; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_analisis_muestra_fecha ON suelos.analisis_suelo USING btree (id_muestra, fecha_analisis);


--
-- Name: ix_analisis_reemplazado; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_analisis_reemplazado ON suelos.analisis_suelo USING btree (id_analisis_reemplazado);


--
-- Name: ix_analisis_tecnico; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_analisis_tecnico ON suelos.analisis_suelo USING btree (id_tecnico);


--
-- Name: ix_detalle_reco; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_detalle_reco ON suelos.detalle_recomendacion USING btree (id_recomendacion);


--
-- Name: ix_detalle_unidad; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_detalle_unidad ON suelos.detalle_recomendacion USING btree (id_unidad_dosis);


--
-- Name: ix_hist_entidad_registro; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_hist_entidad_registro ON suelos.historial_cambios USING btree (entidad, id_registro, fecha_hora);


--
-- Name: ix_hist_usuario; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_hist_usuario ON suelos.historial_cambios USING btree (id_usuario, fecha_hora);


--
-- Name: ix_muestra_parcela_fecha; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_muestra_parcela_fecha ON suelos.muestra_suelo USING btree (id_parcela, fecha_muestreo);


--
-- Name: ix_muestra_unidad_prof; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_muestra_unidad_prof ON suelos.muestra_suelo USING btree (id_unidad_profundidad);


--
-- Name: ix_muestra_usuario; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_muestra_usuario ON suelos.muestra_suelo USING btree (id_usuario_registra);


--
-- Name: ix_parametro_categoria; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_parametro_categoria ON suelos.parametro_suelo USING btree (id_categoria);


--
-- Name: ix_parcela_productor_estado; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_parcela_productor_estado ON suelos.parcela USING btree (id_productor, estado);


--
-- Name: ix_reco_analisis_fecha; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_reco_analisis_fecha ON suelos.recomendacion USING btree (id_analisis, fecha);


--
-- Name: ix_reco_autor; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_reco_autor ON suelos.recomendacion USING btree (id_usuario_autor);


--
-- Name: ix_reco_cultivo; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_reco_cultivo ON suelos.recomendacion USING btree (id_cultivo);


--
-- Name: ix_reco_regla; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_reco_regla ON suelos.recomendacion USING btree (id_regla);


--
-- Name: ix_req_parametro; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_req_parametro ON suelos.requerimiento_cultivo USING btree (id_parametro);


--
-- Name: ix_req_unidad; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_req_unidad ON suelos.requerimiento_cultivo USING btree (id_unidad);


--
-- Name: ix_resultado_parametro; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_resultado_parametro ON suelos.resultado_analisis USING btree (id_parametro);


--
-- Name: ix_resultado_unidad; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_resultado_unidad ON suelos.resultado_analisis USING btree (id_unidad);


--
-- Name: ix_tecnico_parcela_parcela; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_tecnico_parcela_parcela ON suelos.tecnico_parcela USING btree (id_parcela);


--
-- Name: ix_usuario_rol_rol; Type: INDEX; Schema: suelos; Owner: -
--

CREATE INDEX ix_usuario_rol_rol ON suelos.usuario_rol USING btree (id_rol);


--
-- Name: ux_cultivo_nombre_variedad; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_cultivo_nombre_variedad ON suelos.cultivo USING btree (lower((nombre)::text), lower((COALESCE(variedad, ''::character varying))::text));


--
-- Name: ux_laboratorio_nombre; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_laboratorio_nombre ON suelos.laboratorio USING btree (lower((nombre)::text));


--
-- Name: ux_productor_correo; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_productor_correo ON suelos.productor USING btree (lower((correo)::text)) WHERE (correo IS NOT NULL);


--
-- Name: ux_productor_identificacion; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_productor_identificacion ON suelos.productor USING btree (upper((identificacion)::text));


--
-- Name: ux_tecnico_identificacion; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_tecnico_identificacion ON suelos.tecnico USING btree (upper((identificacion)::text));


--
-- Name: ux_usuario_correo; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_usuario_correo ON suelos.usuario USING btree (lower((correo_login)::text)) WHERE (correo_login IS NOT NULL);


--
-- Name: ux_usuario_nombre; Type: INDEX; Schema: suelos; Owner: -
--

CREATE UNIQUE INDEX ux_usuario_nombre ON suelos.usuario USING btree (lower((nombre_usuario)::text));


--
-- Name: analisis_suelo trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.analisis_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_analisis');


--
-- Name: cultivo trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_cultivo');


--
-- Name: detalle_recomendacion trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.detalle_recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_detalle_recomendacion');


--
-- Name: laboratorio trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.laboratorio FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_laboratorio');


--
-- Name: muestra_suelo trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.muestra_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_muestra');


--
-- Name: parametro_suelo trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.parametro_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_parametro');


--
-- Name: parcela trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.parcela FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_parcela');


--
-- Name: productor trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.productor FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_productor');


--
-- Name: recomendacion trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_recomendacion');


--
-- Name: regla_recomendacion trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.regla_recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_regla');


--
-- Name: requerimiento_cultivo trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.requerimiento_cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_requerimiento');


--
-- Name: resultado_analisis trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.resultado_analisis FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_resultado');


--
-- Name: tecnico trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.tecnico FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_tecnico');


--
-- Name: usuario trg_auditar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_auditar AFTER INSERT OR DELETE OR UPDATE ON suelos.usuario FOR EACH ROW EXECUTE FUNCTION suelos.fn_auditar('id_usuario');


--
-- Name: historial_cambios trg_hist_inmutable; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_hist_inmutable BEFORE UPDATE ON suelos.historial_cambios FOR EACH ROW EXECUTE FUNCTION suelos.fn_historial_inmutable();


--
-- Name: analisis_suelo trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.analisis_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: cultivo trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: detalle_recomendacion trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.detalle_recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: historial_cambios trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.historial_cambios FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: laboratorio trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.laboratorio FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: muestra_suelo trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.muestra_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: parametro_suelo trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.parametro_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: parcela trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.parcela FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: productor trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.productor FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: recomendacion trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: regla_recomendacion trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.regla_recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: requerimiento_cultivo trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.requerimiento_cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: resultado_analisis trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.resultado_analisis FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: tecnico trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.tecnico FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: usuario trg_no_borrar; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_no_borrar BEFORE DELETE ON suelos.usuario FOR EACH ROW EXECUTE FUNCTION suelos.fn_bloquear_borrado();


--
-- Name: analisis_suelo trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.analisis_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: cultivo trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: detalle_recomendacion trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.detalle_recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: laboratorio trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.laboratorio FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: muestra_suelo trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.muestra_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: parametro_suelo trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.parametro_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: parcela trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.parcela FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: productor trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.productor FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: recomendacion trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: regla_recomendacion trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.regla_recomendacion FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: requerimiento_cultivo trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.requerimiento_cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: resultado_analisis trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.resultado_analisis FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: tecnico trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.tecnico FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: usuario trg_touch; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_touch BEFORE UPDATE ON suelos.usuario FOR EACH ROW EXECUTE FUNCTION suelos.fn_touch();


--
-- Name: analisis_suelo trg_validar_analisis; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_validar_analisis BEFORE INSERT OR UPDATE ON suelos.analisis_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_validar_analisis();


--
-- Name: muestra_suelo trg_validar_muestra; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_validar_muestra BEFORE INSERT OR UPDATE ON suelos.muestra_suelo FOR EACH ROW EXECUTE FUNCTION suelos.fn_validar_muestra();


--
-- Name: parcela trg_validar_parcela; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_validar_parcela BEFORE INSERT OR UPDATE ON suelos.parcela FOR EACH ROW EXECUTE FUNCTION suelos.fn_validar_parcela();


--
-- Name: requerimiento_cultivo trg_validar_requerimiento; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_validar_requerimiento BEFORE INSERT OR UPDATE ON suelos.requerimiento_cultivo FOR EACH ROW EXECUTE FUNCTION suelos.fn_validar_requerimiento();


--
-- Name: resultado_analisis trg_validar_resultado; Type: TRIGGER; Schema: suelos; Owner: -
--

CREATE TRIGGER trg_validar_resultado BEFORE INSERT OR UPDATE ON suelos.resultado_analisis FOR EACH ROW EXECUTE FUNCTION suelos.fn_validar_resultado();


--
-- Name: analisis_suelo analisis_suelo_id_analisis_reemplazado_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.analisis_suelo
    ADD CONSTRAINT analisis_suelo_id_analisis_reemplazado_fkey FOREIGN KEY (id_analisis_reemplazado) REFERENCES suelos.analisis_suelo(id_analisis) ON DELETE RESTRICT;


--
-- Name: analisis_suelo analisis_suelo_id_laboratorio_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.analisis_suelo
    ADD CONSTRAINT analisis_suelo_id_laboratorio_fkey FOREIGN KEY (id_laboratorio) REFERENCES suelos.laboratorio(id_laboratorio) ON DELETE RESTRICT;


--
-- Name: analisis_suelo analisis_suelo_id_muestra_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.analisis_suelo
    ADD CONSTRAINT analisis_suelo_id_muestra_fkey FOREIGN KEY (id_muestra) REFERENCES suelos.muestra_suelo(id_muestra) ON DELETE RESTRICT;


--
-- Name: analisis_suelo analisis_suelo_id_tecnico_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.analisis_suelo
    ADD CONSTRAINT analisis_suelo_id_tecnico_fkey FOREIGN KEY (id_tecnico) REFERENCES suelos.tecnico(id_tecnico) ON DELETE RESTRICT;


--
-- Name: detalle_recomendacion detalle_recomendacion_id_recomendacion_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.detalle_recomendacion
    ADD CONSTRAINT detalle_recomendacion_id_recomendacion_fkey FOREIGN KEY (id_recomendacion) REFERENCES suelos.recomendacion(id_recomendacion) ON DELETE RESTRICT;


--
-- Name: detalle_recomendacion detalle_recomendacion_id_unidad_dosis_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.detalle_recomendacion
    ADD CONSTRAINT detalle_recomendacion_id_unidad_dosis_fkey FOREIGN KEY (id_unidad_dosis) REFERENCES suelos.unidad_medida(id_unidad) ON DELETE RESTRICT;


--
-- Name: historial_cambios historial_cambios_id_usuario_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.historial_cambios
    ADD CONSTRAINT historial_cambios_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES suelos.usuario(id_usuario) ON DELETE RESTRICT;


--
-- Name: muestra_suelo muestra_suelo_id_parcela_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.muestra_suelo
    ADD CONSTRAINT muestra_suelo_id_parcela_fkey FOREIGN KEY (id_parcela) REFERENCES suelos.parcela(id_parcela) ON DELETE RESTRICT;


--
-- Name: muestra_suelo muestra_suelo_id_unidad_profundidad_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.muestra_suelo
    ADD CONSTRAINT muestra_suelo_id_unidad_profundidad_fkey FOREIGN KEY (id_unidad_profundidad) REFERENCES suelos.unidad_medida(id_unidad) ON DELETE RESTRICT;


--
-- Name: muestra_suelo muestra_suelo_id_usuario_registra_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.muestra_suelo
    ADD CONSTRAINT muestra_suelo_id_usuario_registra_fkey FOREIGN KEY (id_usuario_registra) REFERENCES suelos.usuario(id_usuario) ON DELETE RESTRICT;


--
-- Name: parametro_suelo parametro_suelo_id_categoria_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parametro_suelo
    ADD CONSTRAINT parametro_suelo_id_categoria_fkey FOREIGN KEY (id_categoria) REFERENCES suelos.categoria_parametro(id_categoria) ON DELETE RESTRICT;


--
-- Name: parametro_suelo parametro_suelo_id_unidad_predeterminada_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parametro_suelo
    ADD CONSTRAINT parametro_suelo_id_unidad_predeterminada_fkey FOREIGN KEY (id_unidad_predeterminada) REFERENCES suelos.unidad_medida(id_unidad) ON DELETE RESTRICT;


--
-- Name: parcela parcela_id_productor_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parcela
    ADD CONSTRAINT parcela_id_productor_fkey FOREIGN KEY (id_productor) REFERENCES suelos.productor(id_productor) ON DELETE RESTRICT;


--
-- Name: parcela parcela_id_unidad_area_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.parcela
    ADD CONSTRAINT parcela_id_unidad_area_fkey FOREIGN KEY (id_unidad_area) REFERENCES suelos.unidad_medida(id_unidad) ON DELETE RESTRICT;


--
-- Name: productor productor_id_usuario_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.productor
    ADD CONSTRAINT productor_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES suelos.usuario(id_usuario) ON DELETE RESTRICT;


--
-- Name: recomendacion recomendacion_id_analisis_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.recomendacion
    ADD CONSTRAINT recomendacion_id_analisis_fkey FOREIGN KEY (id_analisis) REFERENCES suelos.analisis_suelo(id_analisis) ON DELETE RESTRICT;


--
-- Name: recomendacion recomendacion_id_cultivo_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.recomendacion
    ADD CONSTRAINT recomendacion_id_cultivo_fkey FOREIGN KEY (id_cultivo) REFERENCES suelos.cultivo(id_cultivo) ON DELETE RESTRICT;


--
-- Name: recomendacion recomendacion_id_regla_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.recomendacion
    ADD CONSTRAINT recomendacion_id_regla_fkey FOREIGN KEY (id_regla) REFERENCES suelos.regla_recomendacion(id_regla) ON DELETE RESTRICT;


--
-- Name: recomendacion recomendacion_id_usuario_autor_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.recomendacion
    ADD CONSTRAINT recomendacion_id_usuario_autor_fkey FOREIGN KEY (id_usuario_autor) REFERENCES suelos.usuario(id_usuario) ON DELETE RESTRICT;


--
-- Name: requerimiento_cultivo requerimiento_cultivo_id_cultivo_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.requerimiento_cultivo
    ADD CONSTRAINT requerimiento_cultivo_id_cultivo_fkey FOREIGN KEY (id_cultivo) REFERENCES suelos.cultivo(id_cultivo) ON DELETE RESTRICT;


--
-- Name: requerimiento_cultivo requerimiento_cultivo_id_parametro_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.requerimiento_cultivo
    ADD CONSTRAINT requerimiento_cultivo_id_parametro_fkey FOREIGN KEY (id_parametro) REFERENCES suelos.parametro_suelo(id_parametro) ON DELETE RESTRICT;


--
-- Name: requerimiento_cultivo requerimiento_cultivo_id_unidad_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.requerimiento_cultivo
    ADD CONSTRAINT requerimiento_cultivo_id_unidad_fkey FOREIGN KEY (id_unidad) REFERENCES suelos.unidad_medida(id_unidad) ON DELETE RESTRICT;


--
-- Name: resultado_analisis resultado_analisis_id_analisis_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.resultado_analisis
    ADD CONSTRAINT resultado_analisis_id_analisis_fkey FOREIGN KEY (id_analisis) REFERENCES suelos.analisis_suelo(id_analisis) ON DELETE RESTRICT;


--
-- Name: resultado_analisis resultado_analisis_id_parametro_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.resultado_analisis
    ADD CONSTRAINT resultado_analisis_id_parametro_fkey FOREIGN KEY (id_parametro) REFERENCES suelos.parametro_suelo(id_parametro) ON DELETE RESTRICT;


--
-- Name: resultado_analisis resultado_analisis_id_unidad_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.resultado_analisis
    ADD CONSTRAINT resultado_analisis_id_unidad_fkey FOREIGN KEY (id_unidad) REFERENCES suelos.unidad_medida(id_unidad) ON DELETE RESTRICT;


--
-- Name: tecnico tecnico_id_usuario_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.tecnico
    ADD CONSTRAINT tecnico_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES suelos.usuario(id_usuario) ON DELETE RESTRICT;


--
-- Name: tecnico_parcela tecnico_parcela_id_parcela_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.tecnico_parcela
    ADD CONSTRAINT tecnico_parcela_id_parcela_fkey FOREIGN KEY (id_parcela) REFERENCES suelos.parcela(id_parcela) ON DELETE RESTRICT;


--
-- Name: tecnico_parcela tecnico_parcela_id_tecnico_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.tecnico_parcela
    ADD CONSTRAINT tecnico_parcela_id_tecnico_fkey FOREIGN KEY (id_tecnico) REFERENCES suelos.tecnico(id_tecnico) ON DELETE RESTRICT;


--
-- Name: usuario_rol usuario_rol_id_rol_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.usuario_rol
    ADD CONSTRAINT usuario_rol_id_rol_fkey FOREIGN KEY (id_rol) REFERENCES suelos.rol(id_rol) ON DELETE RESTRICT;


--
-- Name: usuario_rol usuario_rol_id_usuario_fkey; Type: FK CONSTRAINT; Schema: suelos; Owner: -
--

ALTER TABLE ONLY suelos.usuario_rol
    ADD CONSTRAINT usuario_rol_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES suelos.usuario(id_usuario) ON DELETE RESTRICT;


--
-- Name: analisis_suelo; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.analisis_suelo ENABLE ROW LEVEL SECURITY;

--
-- Name: detalle_recomendacion; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.detalle_recomendacion ENABLE ROW LEVEL SECURITY;

--
-- Name: muestra_suelo; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.muestra_suelo ENABLE ROW LEVEL SECURITY;

--
-- Name: analisis_suelo p_admin_analisis; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_analisis ON suelos.analisis_suelo TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: detalle_recomendacion p_admin_detalle; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_detalle ON suelos.detalle_recomendacion TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: muestra_suelo p_admin_muestra; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_muestra ON suelos.muestra_suelo TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: parcela p_admin_parcela; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_parcela ON suelos.parcela TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: productor p_admin_prod; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_prod ON suelos.productor TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: recomendacion p_admin_reco; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_reco ON suelos.recomendacion TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: resultado_analisis p_admin_result; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_admin_result ON suelos.resultado_analisis TO rol_admin_suelos USING (true) WITH CHECK (true);


--
-- Name: analisis_suelo p_cadena_analisis; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_cadena_analisis ON suelos.analisis_suelo TO rol_tecnico_suelos, rol_productor_suelos USING ((id_muestra IN ( SELECT muestra_suelo.id_muestra
   FROM suelos.muestra_suelo))) WITH CHECK ((id_muestra IN ( SELECT muestra_suelo.id_muestra
   FROM suelos.muestra_suelo)));


--
-- Name: detalle_recomendacion p_cadena_detalle; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_cadena_detalle ON suelos.detalle_recomendacion TO rol_tecnico_suelos, rol_productor_suelos USING ((id_recomendacion IN ( SELECT recomendacion.id_recomendacion
   FROM suelos.recomendacion))) WITH CHECK ((id_recomendacion IN ( SELECT recomendacion.id_recomendacion
   FROM suelos.recomendacion)));


--
-- Name: muestra_suelo p_cadena_muestra; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_cadena_muestra ON suelos.muestra_suelo TO rol_tecnico_suelos, rol_productor_suelos USING ((id_parcela IN ( SELECT parcela.id_parcela
   FROM suelos.parcela))) WITH CHECK ((id_parcela IN ( SELECT parcela.id_parcela
   FROM suelos.parcela)));


--
-- Name: recomendacion p_cadena_reco; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_cadena_reco ON suelos.recomendacion TO rol_tecnico_suelos, rol_productor_suelos USING ((id_analisis IN ( SELECT analisis_suelo.id_analisis
   FROM suelos.analisis_suelo))) WITH CHECK ((id_analisis IN ( SELECT analisis_suelo.id_analisis
   FROM suelos.analisis_suelo)));


--
-- Name: resultado_analisis p_cadena_resultado; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_cadena_resultado ON suelos.resultado_analisis TO rol_tecnico_suelos, rol_productor_suelos USING ((id_analisis IN ( SELECT analisis_suelo.id_analisis
   FROM suelos.analisis_suelo))) WITH CHECK ((id_analisis IN ( SELECT analisis_suelo.id_analisis
   FROM suelos.analisis_suelo)));


--
-- Name: parcela p_productor_parcela; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_productor_parcela ON suelos.parcela FOR SELECT TO rol_productor_suelos USING ((id_productor = suelos.fn_productor_sesion()));


--
-- Name: productor p_productor_self; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_productor_self ON suelos.productor FOR SELECT TO rol_productor_suelos USING ((id_productor = suelos.fn_productor_sesion()));


--
-- Name: parcela p_tecnico_parcela; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_tecnico_parcela ON suelos.parcela FOR SELECT TO rol_tecnico_suelos USING ((id_parcela IN ( SELECT tecnico_parcela.id_parcela
   FROM suelos.tecnico_parcela
  WHERE ((tecnico_parcela.id_tecnico = suelos.fn_tecnico_sesion()) AND tecnico_parcela.activo))));


--
-- Name: productor p_tecnico_prod; Type: POLICY; Schema: suelos; Owner: -
--

CREATE POLICY p_tecnico_prod ON suelos.productor FOR SELECT TO rol_tecnico_suelos USING ((id_productor IN ( SELECT parcela.id_productor
   FROM suelos.parcela)));


--
-- Name: parcela; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.parcela ENABLE ROW LEVEL SECURITY;

--
-- Name: productor; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.productor ENABLE ROW LEVEL SECURITY;

--
-- Name: recomendacion; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.recomendacion ENABLE ROW LEVEL SECURITY;

--
-- Name: resultado_analisis; Type: ROW SECURITY; Schema: suelos; Owner: -
--

ALTER TABLE suelos.resultado_analisis ENABLE ROW LEVEL SECURITY;

--
-- PostgreSQL database dump complete
--


