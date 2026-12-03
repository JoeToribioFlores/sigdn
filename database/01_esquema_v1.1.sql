-- =============================================================================
--  SIGDN – Sistema Inteligente para Gestión de Desastres Naturales
--  Script completo para Supabase (PostgreSQL 15+)            Versión I-1.1
--  Módulos: RR.HH. (Grupo H) + Logística y Abastecimiento (Grupo D)
--  Fecha: noviembre de 2026
--
--  Contenido
--    0. Esquemas y funciones de apoyo (claims del JWT)
--    1. Entidades compartidas (2)
--    2. Módulo de RR.HH. (17)
--    3. Módulo de Logística y Abastecimiento (8)
--    4. Índices sobre llaves foráneas
--    5. Reglas de negocio (triggers)
--    6. Bitácora de auditoría (esquema auditoria, solo INSERT vía trigger)
--    7. Vistas (contrato de integración, privacidad y paneles)
--    8. Roles (12) y privilegios (GRANT)
--    9. Seguridad a nivel de fila (RLS)
--   10. Datos semilla de catálogos
--   11. Consultas de verificación
--
--  Cambios respecto a I-1.0 (corrección del Paso 02 del MER):
--    * Nueva tabla asociativa recurso_proveedor (M:N proveedor – recurso).
--    * Se elimina recurso_suministro.id_proveedor.
--    * Se elimina distribucion.id_brigada (dependencia transitiva, 3FN);
--      la brigada se obtiene con distribucion → asignacion → brigada.
--    * UNIQUE (id_brigada, id_personal) y UNIQUE (id_asignacion, id_personal).
--    * RN-17: CHECK + trigger de consistencia distribución / asignación.
--    * Vistas de privacidad (ISO/IEC 27701): DNI enmascarado y
--      personal_disponible con columnas mínimas.
--
--  Resultado esperado: 27 tablas de negocio en public, 30 llaves foráneas.
--
--  Convenciones (ISO/IEC 9075, sección 7.7.4): snake_case; restricciones con
--  nombre explícito pk_, fk_, uq_, ck_; PK INTEGER GENERATED ALWAYS AS
--  IDENTITY; TIMESTAMPTZ para fecha/hora; NUMERIC(p,s) para decimales.
--
--  NOTA sobre los dominios: el diccionario de datos indica algunos estados con
--  "…" (p. ej. ACTIVA/…). Los CHECK de este script completan esos dominios con
--  valores razonables; ajústelos si el equipo definió otros.
--
--  Ejecución: Supabase → SQL Editor → pegar y ejecutar (proyecto nuevo).
--  Para reejecutar sobre un proyecto existente, use primero la sección
--  "LIMPIEZA" (comentada al final del archivo).
-- =============================================================================

BEGIN;

-- =============================================================================
-- 0. ESQUEMAS Y FUNCIONES DE APOYO
-- =============================================================================
CREATE SCHEMA IF NOT EXISTS seguridad;
CREATE SCHEMA IF NOT EXISTS auditoria;

-- Lee un claim del JWT de Supabase (primero en app_metadata, luego en la raíz).
-- Los claims esperados son: rol, id_zona (operador de zona) e id_brigada
-- (brigadista). Se cargan en app_metadata del usuario desde el panel de
-- Supabase o mediante un "Custom Access Token Hook".
CREATE OR REPLACE FUNCTION seguridad.claim(p_clave TEXT)
RETURNS TEXT
LANGUAGE sql STABLE
AS $$
  SELECT COALESCE(
           NULLIF(current_setting('request.jwt.claims', true), '')::jsonb -> 'app_metadata' ->> p_clave,
           NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> p_clave
         );
$$;

CREATE OR REPLACE FUNCTION seguridad.claim_int(p_clave TEXT)
RETURNS INTEGER
LANGUAGE sql STABLE
AS $$
  SELECT CASE WHEN seguridad.claim(p_clave) ~ '^[0-9]+$'
              THEN seguridad.claim(p_clave)::INTEGER END;
$$;

-- =============================================================================
-- 1. ENTIDADES COMPARTIDAS
-- =============================================================================
CREATE TABLE emergencia (
  id_emergencia     INTEGER GENERATED ALWAYS AS IDENTITY,
  tipo              VARCHAR(100) NOT NULL,
  nivel_severidad   VARCHAR(30)  NOT NULL,
  estado            VARCHAR(30)  NOT NULL DEFAULT 'ACTIVA',
  fecha_registro    TIMESTAMPTZ  NOT NULL DEFAULT now(),
  CONSTRAINT pk_emergencia PRIMARY KEY (id_emergencia),
  CONSTRAINT ck_emergencia_severidad CHECK (nivel_severidad IN ('BAJO','MEDIO','ALTO','MUY ALTO','CRITICO')),
  CONSTRAINT ck_emergencia_estado CHECK (estado IN ('ACTIVA','EN ATENCION','CONTROLADA','CERRADA'))
);
COMMENT ON TABLE emergencia IS 'Evento o desastre natural declarado (compartida RR.HH. – Logística).';

CREATE TABLE zona (
  id_zona             INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre              VARCHAR(120) NOT NULL,
  coordenadas         VARCHAR(100),
  nivel_riesgo        VARCHAR(30)  NOT NULL,
  poblacion_afectada  INTEGER,
  CONSTRAINT pk_zona PRIMARY KEY (id_zona),
  CONSTRAINT ck_zona_nivel_riesgo CHECK (nivel_riesgo IN ('BAJO','MEDIO','ALTO','CRITICO')),
  CONSTRAINT ck_zona_poblacion CHECK (poblacion_afectada IS NULL OR poblacion_afectada >= 0)
);
COMMENT ON TABLE zona IS 'Zona afectada e intervenida (compartida RR.HH. – Logística).';

-- =============================================================================
-- 2. MÓDULO DE RR.HH. (Grupo H)
-- =============================================================================
CREATE TABLE tipo_personal (
  id_tipo_personal  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre            VARCHAR(100) NOT NULL,
  descripcion       VARCHAR(255),
  estado            BOOLEAN      NOT NULL DEFAULT TRUE,
  CONSTRAINT pk_tipo_personal PRIMARY KEY (id_tipo_personal),
  CONSTRAINT uq_tipo_personal_nombre UNIQUE (nombre)
);

CREATE TABLE personal (
  id_personal       INTEGER GENERATED ALWAYS AS IDENTITY,
  id_tipo_personal  INTEGER      NOT NULL,
  dni               VARCHAR(20)  NOT NULL,
  nombres           VARCHAR(100) NOT NULL,
  apellidos         VARCHAR(120) NOT NULL,
  fecha_nacimiento  DATE,
  telefono          VARCHAR(30),
  email             VARCHAR(120),
  estado            BOOLEAN      NOT NULL DEFAULT TRUE,
  CONSTRAINT pk_personal PRIMARY KEY (id_personal),
  CONSTRAINT fk_personal_tipo FOREIGN KEY (id_tipo_personal) REFERENCES tipo_personal (id_tipo_personal),
  CONSTRAINT uq_personal_dni UNIQUE (dni),
  CONSTRAINT ck_personal_dni CHECK (dni ~ '^[0-9A-Za-z]{8,20}$'),
  CONSTRAINT ck_personal_telefono CHECK (telefono IS NULL OR telefono ~ '^[0-9+ ()-]{6,30}$'),
  CONSTRAINT ck_personal_email CHECK (email IS NULL OR email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);
COMMENT ON TABLE personal IS 'Personal de emergencia. Contiene datos personales (ISO/IEC 27701, Ley 29733): consumir mediante v_personal_listado o personal_disponible.';

CREATE TABLE competencia (
  id_competencia  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre          VARCHAR(100) NOT NULL,
  descripcion     VARCHAR(255),
  CONSTRAINT pk_competencia PRIMARY KEY (id_competencia),
  CONSTRAINT uq_competencia_nombre UNIQUE (nombre)
);

CREATE TABLE personal_competencia (
  id_personal_competencia  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_personal              INTEGER     NOT NULL,
  id_competencia           INTEGER     NOT NULL,
  nivel                    VARCHAR(30) NOT NULL,
  CONSTRAINT pk_personal_competencia PRIMARY KEY (id_personal_competencia),
  CONSTRAINT fk_perscomp_personal FOREIGN KEY (id_personal) REFERENCES personal (id_personal),
  CONSTRAINT fk_perscomp_competencia FOREIGN KEY (id_competencia) REFERENCES competencia (id_competencia),
  CONSTRAINT uq_personal_competencia UNIQUE (id_personal, id_competencia),
  CONSTRAINT ck_perscomp_nivel CHECK (nivel IN ('BASICO','INTERMEDIO','AVANZADO','EXPERTO'))
);

CREATE TABLE especialidad (
  id_especialidad  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre           VARCHAR(100) NOT NULL,
  descripcion      VARCHAR(255),
  CONSTRAINT pk_especialidad PRIMARY KEY (id_especialidad),
  CONSTRAINT uq_especialidad_nombre UNIQUE (nombre)
);

CREATE TABLE personal_especialidad (
  id_personal_especialidad  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_personal               INTEGER     NOT NULL,
  id_especialidad           INTEGER     NOT NULL,
  nivel                     VARCHAR(30) NOT NULL,
  vigencia                  DATE,
  CONSTRAINT pk_personal_especialidad PRIMARY KEY (id_personal_especialidad),
  CONSTRAINT fk_persesp_personal FOREIGN KEY (id_personal) REFERENCES personal (id_personal),
  CONSTRAINT fk_persesp_especialidad FOREIGN KEY (id_especialidad) REFERENCES especialidad (id_especialidad),
  CONSTRAINT uq_personal_especialidad UNIQUE (id_personal, id_especialidad),
  CONSTRAINT ck_persesp_nivel CHECK (nivel IN ('BASICO','INTERMEDIO','AVANZADO','EXPERTO'))
);

CREATE TABLE capacitacion (
  id_capacitacion  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre           VARCHAR(100) NOT NULL,
  tipo             VARCHAR(50),
  organizador      VARCHAR(120),
  CONSTRAINT pk_capacitacion PRIMARY KEY (id_capacitacion)
);

-- Sin UNIQUE (id_personal, id_capacitacion): una persona puede repetir una
-- capacitación en otra fecha (Paso 02, relación H4).
CREATE TABLE personal_capacitacion (
  id_personal_capacitacion  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_personal               INTEGER NOT NULL,
  id_capacitacion           INTEGER NOT NULL,
  fecha_obtencion           DATE    NOT NULL,
  vencimiento               DATE,
  CONSTRAINT pk_personal_capacitacion PRIMARY KEY (id_personal_capacitacion),
  CONSTRAINT fk_perscap_personal FOREIGN KEY (id_personal) REFERENCES personal (id_personal),
  CONSTRAINT fk_perscap_capacitacion FOREIGN KEY (id_capacitacion) REFERENCES capacitacion (id_capacitacion),
  CONSTRAINT ck_perscap_vencimiento CHECK (vencimiento IS NULL OR vencimiento >= fecha_obtencion)
);

CREATE TABLE brigada (
  id_brigada      INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre          VARCHAR(100) NOT NULL,
  fecha_creacion  DATE         NOT NULL DEFAULT CURRENT_DATE,
  estado          VARCHAR(30)  NOT NULL DEFAULT 'ACTIVA',
  CONSTRAINT pk_brigada PRIMARY KEY (id_brigada),
  CONSTRAINT uq_brigada_nombre UNIQUE (nombre),
  CONSTRAINT ck_brigada_estado CHECK (estado IN ('ACTIVA','DESPLEGADA','INACTIVA'))
);

CREATE TABLE brigada_miembro (
  id_brigada_miembro  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_brigada          INTEGER     NOT NULL,
  id_personal         INTEGER     NOT NULL,
  rol_brigada         VARCHAR(50) NOT NULL,
  CONSTRAINT pk_brigada_miembro PRIMARY KEY (id_brigada_miembro),
  CONSTRAINT fk_brigmiem_brigada FOREIGN KEY (id_brigada) REFERENCES brigada (id_brigada),
  CONSTRAINT fk_brigmiem_personal FOREIGN KEY (id_personal) REFERENCES personal (id_personal),
  CONSTRAINT uq_brigada_miembro UNIQUE (id_brigada, id_personal)          -- I-1.1
);

CREATE TABLE estado_personal (
  id_estado_personal  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre              VARCHAR(50) NOT NULL,
  descripcion         VARCHAR(255),
  CONSTRAINT pk_estado_personal PRIMARY KEY (id_estado_personal),
  CONSTRAINT uq_estado_personal_nombre UNIQUE (nombre)
);

CREATE TABLE turno (
  id_turno     INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre       VARCHAR(50) NOT NULL,
  hora_inicio  TIME        NOT NULL,
  hora_fin     TIME        NOT NULL,   -- puede ser menor que hora_inicio (turno nocturno)
  CONSTRAINT pk_turno PRIMARY KEY (id_turno),
  CONSTRAINT uq_turno_nombre UNIQUE (nombre),
  CONSTRAINT ck_turno_horas CHECK (hora_inicio <> hora_fin)
);

CREATE TABLE disponibilidad_personal (
  id_disponibilidad   INTEGER GENERATED ALWAYS AS IDENTITY,
  id_personal         INTEGER     NOT NULL,
  id_turno            INTEGER     NOT NULL,
  id_estado_personal  INTEGER     NOT NULL,
  fecha_inicio        TIMESTAMPTZ NOT NULL,
  fecha_fin           TIMESTAMPTZ,
  CONSTRAINT pk_disponibilidad_personal PRIMARY KEY (id_disponibilidad),
  CONSTRAINT fk_disp_personal FOREIGN KEY (id_personal) REFERENCES personal (id_personal),
  CONSTRAINT fk_disp_turno FOREIGN KEY (id_turno) REFERENCES turno (id_turno),
  CONSTRAINT fk_disp_estado FOREIGN KEY (id_estado_personal) REFERENCES estado_personal (id_estado_personal),
  CONSTRAINT ck_disp_fechas CHECK (fecha_fin IS NULL OR fecha_fin > fecha_inicio)
);

CREATE TABLE estado_asignacion (
  id_estado_asignacion  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre                VARCHAR(50) NOT NULL,
  CONSTRAINT pk_estado_asignacion PRIMARY KEY (id_estado_asignacion),
  CONSTRAINT uq_estado_asignacion_nombre UNIQUE (nombre)
);

CREATE TABLE asignacion (
  id_asignacion         INTEGER GENERATED ALWAYS AS IDENTITY,
  id_emergencia         INTEGER     NOT NULL,
  id_zona               INTEGER     NOT NULL,
  id_brigada            INTEGER     NOT NULL,
  id_estado_asignacion  INTEGER     NOT NULL,
  fecha_asignacion      TIMESTAMPTZ NOT NULL DEFAULT now(),
  prioridad             VARCHAR(30) NOT NULL,
  CONSTRAINT pk_asignacion PRIMARY KEY (id_asignacion),
  CONSTRAINT fk_asig_emergencia FOREIGN KEY (id_emergencia) REFERENCES emergencia (id_emergencia),
  CONSTRAINT fk_asig_zona FOREIGN KEY (id_zona) REFERENCES zona (id_zona),
  CONSTRAINT fk_asig_brigada FOREIGN KEY (id_brigada) REFERENCES brigada (id_brigada),
  CONSTRAINT fk_asig_estado FOREIGN KEY (id_estado_asignacion) REFERENCES estado_asignacion (id_estado_asignacion),
  CONSTRAINT ck_asig_prioridad CHECK (prioridad IN ('BAJA','MEDIA','ALTA','CRITICA'))
);

CREATE TABLE asignacion_personal (
  id_asignacion_personal  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_asignacion           INTEGER     NOT NULL,
  id_personal             INTEGER     NOT NULL,
  rol_intervencion        VARCHAR(50) NOT NULL,
  CONSTRAINT pk_asignacion_personal PRIMARY KEY (id_asignacion_personal),
  CONSTRAINT fk_asigpers_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignacion (id_asignacion),
  CONSTRAINT fk_asigpers_personal FOREIGN KEY (id_personal) REFERENCES personal (id_personal),
  CONSTRAINT uq_asignacion_personal UNIQUE (id_asignacion, id_personal)    -- I-1.1
);

CREATE TABLE seguimiento_asignacion (
  id_seguimiento  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_asignacion   INTEGER     NOT NULL,
  fecha_registro  TIMESTAMPTZ NOT NULL DEFAULT now(),
  estado_actual   VARCHAR(50) NOT NULL,
  CONSTRAINT pk_seguimiento_asignacion PRIMARY KEY (id_seguimiento),
  CONSTRAINT fk_seg_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignacion (id_asignacion)
);

-- =============================================================================
-- 3. MÓDULO DE LOGÍSTICA Y ABASTECIMIENTO (Grupo D)
-- =============================================================================
CREATE TABLE categoria_recurso (
  id_categoria  INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre        VARCHAR(80) NOT NULL,
  descripcion   VARCHAR(255),
  CONSTRAINT pk_categoria_recurso PRIMARY KEY (id_categoria),
  CONSTRAINT uq_categoria_recurso_nombre UNIQUE (nombre)
);

CREATE TABLE proveedor (
  id_proveedor             INTEGER GENERATED ALWAYS AS IDENTITY,
  razon_social             VARCHAR(150) NOT NULL,
  ruc                      CHAR(11)     NOT NULL,
  tipo_proveedor           VARCHAR(50)  NOT NULL,
  tiempo_entrega_promedio  INTEGER      NOT NULL,          -- horas
  calificacion             NUMERIC(3,2) NOT NULL DEFAULT 0,
  estado                   VARCHAR(20)  NOT NULL DEFAULT 'ACTIVO',
  fecha_registro           TIMESTAMPTZ  NOT NULL DEFAULT now(),
  CONSTRAINT pk_proveedor PRIMARY KEY (id_proveedor),
  CONSTRAINT uq_proveedor_ruc UNIQUE (ruc),
  CONSTRAINT ck_proveedor_ruc CHECK (ruc ~ '^(10|15|17|20)[0-9]{9}$'),
  CONSTRAINT ck_proveedor_tiempo CHECK (tiempo_entrega_promedio >= 0),
  CONSTRAINT ck_proveedor_calificacion CHECK (calificacion BETWEEN 0 AND 5),
  CONSTRAINT ck_proveedor_estado CHECK (estado IN ('ACTIVO','INACTIVO'))
);

-- I-1.1: se elimina id_proveedor (relación M:N resuelta con recurso_proveedor).
CREATE TABLE recurso_suministro (
  id_recurso         INTEGER GENERATED ALWAYS AS IDENTITY,
  id_categoria       INTEGER       NOT NULL,
  nombre             VARCHAR(120)  NOT NULL,
  unidad_medida      VARCHAR(20)   NOT NULL,
  stock_actual       NUMERIC(10,2) NOT NULL DEFAULT 0,
  stock_minimo       NUMERIC(10,2) NOT NULL DEFAULT 0,
  fecha_vencimiento  DATE,
  almacen_ubicacion  VARCHAR(120)  NOT NULL,
  estado             VARCHAR(20)   NOT NULL DEFAULT 'DISPONIBLE',
  audit_timestamp    TIMESTAMPTZ   NOT NULL DEFAULT now(),
  CONSTRAINT pk_recurso_suministro PRIMARY KEY (id_recurso),
  CONSTRAINT fk_recurso_categoria FOREIGN KEY (id_categoria) REFERENCES categoria_recurso (id_categoria),
  CONSTRAINT ck_recurso_stock CHECK (stock_actual >= 0 AND stock_minimo >= 0),
  CONSTRAINT ck_recurso_estado CHECK (estado IN ('DISPONIBLE','BAJO STOCK','AGOTADO','VENCIDO','INACTIVO'))
);

-- I-1.1: nueva entidad asociativa (Paso 02, relación L2).
CREATE TABLE recurso_proveedor (
  id_recurso_proveedor     INTEGER GENERATED ALWAYS AS IDENTITY,
  id_recurso               INTEGER       NOT NULL,
  id_proveedor             INTEGER       NOT NULL,
  precio_referencial       NUMERIC(10,2),
  tiempo_entrega_pactado   INTEGER,                         -- horas
  fecha_ultimo_suministro  DATE,
  estado                   VARCHAR(20)   NOT NULL DEFAULT 'ACTIVO',
  CONSTRAINT pk_recurso_proveedor PRIMARY KEY (id_recurso_proveedor),
  CONSTRAINT fk_recprov_recurso FOREIGN KEY (id_recurso) REFERENCES recurso_suministro (id_recurso),
  CONSTRAINT fk_recprov_proveedor FOREIGN KEY (id_proveedor) REFERENCES proveedor (id_proveedor),
  CONSTRAINT uq_recurso_proveedor UNIQUE (id_recurso, id_proveedor),
  CONSTRAINT ck_recprov_precio CHECK (precio_referencial IS NULL OR precio_referencial >= 0),
  CONSTRAINT ck_recprov_tiempo CHECK (tiempo_entrega_pactado IS NULL OR tiempo_entrega_pactado > 0),
  CONSTRAINT ck_recprov_estado CHECK (estado IN ('ACTIVO','INACTIVO'))
);

CREATE TABLE solicitud (
  id_solicitud     INTEGER GENERATED ALWAYS AS IDENTITY,
  id_zona          INTEGER      NOT NULL,
  id_emergencia    INTEGER      NOT NULL,
  fecha_solicitud  TIMESTAMPTZ  NOT NULL DEFAULT now(),
  nivel_prioridad  VARCHAR(20)  NOT NULL DEFAULT 'MEDIA',   -- la IA lo recalcula
  estado           VARCHAR(20)  NOT NULL DEFAULT 'PENDIENTE',
  observaciones    VARCHAR(255),
  sync_id          UUID         DEFAULT gen_random_uuid(),  -- registro offline
  CONSTRAINT pk_solicitud PRIMARY KEY (id_solicitud),
  CONSTRAINT fk_solicitud_zona FOREIGN KEY (id_zona) REFERENCES zona (id_zona),
  CONSTRAINT fk_solicitud_emergencia FOREIGN KEY (id_emergencia) REFERENCES emergencia (id_emergencia),
  CONSTRAINT uq_solicitud_sync_id UNIQUE (sync_id),
  CONSTRAINT ck_solicitud_prioridad CHECK (nivel_prioridad IN ('BAJA','MEDIA','ALTA','CRITICA')),
  CONSTRAINT ck_solicitud_estado CHECK (estado IN ('PENDIENTE','PRIORIZADA','APROBADA','ATENDIDA PARCIAL','ATENDIDA','RECHAZADA'))
);

CREATE TABLE detalle_solicitud (
  id_detalle_solicitud  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_solicitud          INTEGER       NOT NULL,
  id_recurso            INTEGER       NOT NULL,
  cantidad_solicitada   NUMERIC(10,2) NOT NULL,
  cantidad_asignada     NUMERIC(10,2),
  CONSTRAINT pk_detalle_solicitud PRIMARY KEY (id_detalle_solicitud),
  CONSTRAINT fk_detsol_solicitud FOREIGN KEY (id_solicitud) REFERENCES solicitud (id_solicitud),
  CONSTRAINT fk_detsol_recurso FOREIGN KEY (id_recurso) REFERENCES recurso_suministro (id_recurso),
  CONSTRAINT ck_detsol_cantidades CHECK (cantidad_solicitada > 0
        AND (cantidad_asignada IS NULL OR cantidad_asignada BETWEEN 0 AND cantidad_solicitada))
);

-- I-1.1: se elimina id_brigada; la brigada se obtiene vía asignacion (RN-16).
CREATE TABLE distribucion (
  id_distribucion     INTEGER GENERATED ALWAYS AS IDENTITY,
  id_solicitud        INTEGER      NOT NULL,
  id_asignacion       INTEGER,                              -- FK lógica externa (RR.HH.)
  fecha_programada    TIMESTAMPTZ  NOT NULL,
  fecha_entrega_real  TIMESTAMPTZ,
  ruta_asignada       VARCHAR(255),
  aprobacion_riesgo   BOOLEAN      NOT NULL DEFAULT FALSE,
  estado              VARCHAR(20)  NOT NULL DEFAULT 'PROGRAMADA',
  CONSTRAINT pk_distribucion PRIMARY KEY (id_distribucion),
  CONSTRAINT fk_dist_solicitud FOREIGN KEY (id_solicitud) REFERENCES solicitud (id_solicitud),
  CONSTRAINT fk_dist_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignacion (id_asignacion),
  CONSTRAINT ck_dist_estado CHECK (estado IN ('PROGRAMADA','EN TRANSITO','ENTREGADA','INCIDENCIA','ANULADA')),
  -- RN-17: solo puede salir de PROGRAMADA/ANULADA con una asignación de RR.HH.
  CONSTRAINT ck_distribucion_asignacion CHECK (estado IN ('PROGRAMADA','ANULADA') OR id_asignacion IS NOT NULL),
  CONSTRAINT ck_dist_entrega CHECK (estado <> 'ENTREGADA' OR fecha_entrega_real IS NOT NULL)
);

CREATE TABLE detalle_distribucion (
  id_detalle_distribucion  INTEGER GENERATED ALWAYS AS IDENTITY,
  id_distribucion          INTEGER       NOT NULL,
  id_recurso               INTEGER       NOT NULL,
  cantidad_entregada       NUMERIC(10,2) NOT NULL,
  CONSTRAINT pk_detalle_distribucion PRIMARY KEY (id_detalle_distribucion),
  CONSTRAINT fk_detdist_distribucion FOREIGN KEY (id_distribucion) REFERENCES distribucion (id_distribucion),
  CONSTRAINT fk_detdist_recurso FOREIGN KEY (id_recurso) REFERENCES recurso_suministro (id_recurso),
  CONSTRAINT ck_detdist_cantidad CHECK (cantidad_entregada >= 0)
);

-- =============================================================================
-- 4. ÍNDICES SOBRE LLAVES FORÁNEAS
--    (las FK que inician una UNIQUE compuesta ya tienen índice)
-- =============================================================================
CREATE INDEX idx_personal_tipo_personal ON personal (id_tipo_personal);
CREATE INDEX idx_personal_competencia_competencia ON personal_competencia (id_competencia);
CREATE INDEX idx_personal_especialidad_especialidad ON personal_especialidad (id_especialidad);
CREATE INDEX idx_personal_capacitacion_personal ON personal_capacitacion (id_personal);
CREATE INDEX idx_personal_capacitacion_capacitacion ON personal_capacitacion (id_capacitacion);
CREATE INDEX idx_brigada_miembro_personal ON brigada_miembro (id_personal);
CREATE INDEX idx_disponibilidad_personal_personal ON disponibilidad_personal (id_personal);
CREATE INDEX idx_disponibilidad_personal_turno ON disponibilidad_personal (id_turno);
CREATE INDEX idx_disponibilidad_personal_estado_personal ON disponibilidad_personal (id_estado_personal);
CREATE INDEX idx_asignacion_emergencia ON asignacion (id_emergencia);
CREATE INDEX idx_asignacion_zona ON asignacion (id_zona);
CREATE INDEX idx_asignacion_brigada ON asignacion (id_brigada);
CREATE INDEX idx_asignacion_estado_asignacion ON asignacion (id_estado_asignacion);
CREATE INDEX idx_asignacion_personal_personal ON asignacion_personal (id_personal);
CREATE INDEX idx_seguimiento_asignacion_asignacion ON seguimiento_asignacion (id_asignacion);
CREATE INDEX idx_recurso_suministro_categoria ON recurso_suministro (id_categoria);
CREATE INDEX idx_recurso_proveedor_proveedor ON recurso_proveedor (id_proveedor);
CREATE INDEX idx_solicitud_zona ON solicitud (id_zona);
CREATE INDEX idx_solicitud_emergencia ON solicitud (id_emergencia);
CREATE INDEX idx_detalle_solicitud_solicitud ON detalle_solicitud (id_solicitud);
CREATE INDEX idx_detalle_solicitud_recurso ON detalle_solicitud (id_recurso);
CREATE INDEX idx_distribucion_solicitud ON distribucion (id_solicitud);
CREATE INDEX idx_distribucion_asignacion ON distribucion (id_asignacion);
CREATE INDEX idx_detalle_distribucion_distribucion ON detalle_distribucion (id_distribucion);
CREATE INDEX idx_detalle_distribucion_recurso ON detalle_distribucion (id_recurso);
CREATE INDEX idx_solicitud_estado_prioridad ON solicitud (estado, nivel_prioridad);
CREATE INDEX idx_recurso_vencimiento ON recurso_suministro (fecha_vencimiento) WHERE fecha_vencimiento IS NOT NULL;

-- =============================================================================
-- 5. REGLAS DE NEGOCIO (TRIGGERS)
-- =============================================================================

-- recurso_suministro.audit_timestamp se actualiza en cada cambio.
CREATE OR REPLACE FUNCTION fn_recurso_audit_timestamp()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.audit_timestamp := now();
  RETURN NEW;
END $$;

CREATE TRIGGER trg_recurso_audit_timestamp
  BEFORE UPDATE ON recurso_suministro
  FOR EACH ROW EXECUTE FUNCTION fn_recurso_audit_timestamp();

-- RN-17: la asignación vinculada a una distribución debe pertenecer a la
-- misma emergencia y zona que la solicitud atendida. SECURITY DEFINER porque
-- los roles de Logística no leen la tabla asignacion (RNF-19).
CREATE OR REPLACE FUNCTION fn_distribucion_rn17()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_sol  solicitud%ROWTYPE;
  v_asig asignacion%ROWTYPE;
BEGIN
  IF NEW.id_asignacion IS NULL THEN
    RETURN NEW;
  END IF;
  SELECT * INTO v_sol  FROM solicitud  WHERE id_solicitud  = NEW.id_solicitud;
  SELECT * INTO v_asig FROM asignacion WHERE id_asignacion = NEW.id_asignacion;
  IF v_asig.id_zona <> v_sol.id_zona OR v_asig.id_emergencia <> v_sol.id_emergencia THEN
    RAISE EXCEPTION 'RN-17: la asignación % no corresponde a la zona/emergencia de la solicitud %',
      NEW.id_asignacion, NEW.id_solicitud
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_distribucion_rn17
  BEFORE INSERT OR UPDATE OF id_asignacion, id_solicitud ON distribucion
  FOR EACH ROW EXECUTE FUNCTION fn_distribucion_rn17();

-- ValidarSolapamiento (IFML, UC-RH-04): una persona no puede tener dos
-- registros de disponibilidad que se superpongan en el tiempo.
CREATE OR REPLACE FUNCTION fn_disponibilidad_solapamiento()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM disponibilidad_personal d
     WHERE d.id_personal = NEW.id_personal
       AND d.id_disponibilidad <> COALESCE(NEW.id_disponibilidad, -1)
       AND tstzrange(d.fecha_inicio, COALESCE(d.fecha_fin, 'infinity'))
        && tstzrange(NEW.fecha_inicio, COALESCE(NEW.fecha_fin, 'infinity'))
  ) THEN
    RAISE EXCEPTION 'El personal % ya tiene disponibilidad registrada en ese intervalo', NEW.id_personal
      USING ERRCODE = 'exclusion_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_disponibilidad_solapamiento
  BEFORE INSERT OR UPDATE OF id_personal, fecha_inicio, fecha_fin ON disponibilidad_personal
  FOR EACH ROW EXECUTE FUNCTION fn_disponibilidad_solapamiento();

-- Estado del recurso según stock (alerta de stock mínimo, UC-LG-04).
CREATE OR REPLACE FUNCTION fn_recurso_estado_stock()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.estado IN ('VENCIDO','INACTIVO') THEN
    RETURN NEW;
  END IF;
  NEW.estado := CASE
                  WHEN NEW.stock_actual = 0 THEN 'AGOTADO'
                  WHEN NEW.stock_actual <= NEW.stock_minimo THEN 'BAJO STOCK'
                  ELSE 'DISPONIBLE'
                END;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_recurso_estado_stock
  BEFORE INSERT OR UPDATE OF stock_actual, stock_minimo ON recurso_suministro
  FOR EACH ROW EXECUTE FUNCTION fn_recurso_estado_stock();

-- =============================================================================
-- 6. BITÁCORA DE AUDITORÍA (RNF-16, RNF-38; ISO/IEC 27001 e ISO/IEC 27701)
--    Esquema separado: no forma parte de las 27 tablas del modelo de negocio.
--    Solo recibe INSERT desde triggers; nadie puede modificarla ni borrarla.
--    Por minimización (RNF-34) guarda la llave del registro y los NOMBRES de
--    las columnas modificadas, no sus valores.
-- =============================================================================
CREATE TABLE auditoria.bitacora (
  id_bitacora   BIGINT GENERATED ALWAYS AS IDENTITY,
  fecha         TIMESTAMPTZ NOT NULL DEFAULT now(),
  usuario       TEXT,                    -- sub (uuid) del JWT de Supabase
  rol_bd        TEXT        NOT NULL,    -- rol activo (SET ROLE de PostgREST) que ejecutó la operación
  tabla         TEXT        NOT NULL,
  operacion     TEXT        NOT NULL,
  id_registro   TEXT        NOT NULL,
  columnas      TEXT[],
  CONSTRAINT pk_bitacora PRIMARY KEY (id_bitacora),
  CONSTRAINT ck_bitacora_operacion CHECK (operacion IN ('INSERT','UPDATE','DELETE'))
);
CREATE INDEX idx_bitacora_tabla_fecha ON auditoria.bitacora (tabla, fecha DESC);

CREATE OR REPLACE FUNCTION auditoria.fn_registrar()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auditoria AS $$
DECLARE
  v_pk   TEXT := TG_ARGV[0];
  v_new  JSONB := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END;
  v_old  JSONB := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END;
  v_cols TEXT[];
BEGIN
  IF TG_OP = 'UPDATE' THEN
    SELECT array_agg(n.key ORDER BY n.key) INTO v_cols
      FROM jsonb_each(v_new) n
     WHERE n.value IS DISTINCT FROM v_old -> n.key;
    IF v_cols IS NULL THEN
      RETURN NEW;                       -- UPDATE sin cambios reales
    END IF;
  ELSIF TG_OP = 'INSERT' THEN
    SELECT array_agg(k ORDER BY k) INTO v_cols FROM jsonb_object_keys(v_new) k;
  END IF;
  INSERT INTO auditoria.bitacora (usuario, rol_bd, tabla, operacion, id_registro, columnas)
  VALUES (seguridad.claim('sub'),
          COALESCE(NULLIF(current_setting('role', true), 'none'), session_user),
          TG_TABLE_NAME, TG_OP,
          COALESCE(v_new, v_old) ->> v_pk, v_cols);
  RETURN COALESCE(NEW, OLD);
END $$;

CREATE OR REPLACE FUNCTION auditoria.fn_inmutable()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'La bitácora de auditoría es inmutable (solo INSERT)';
END $$;

CREATE TRIGGER trg_bitacora_inmutable
  BEFORE UPDATE OR DELETE ON auditoria.bitacora
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_inmutable();

CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON emergencia
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_emergencia');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON zona
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_zona');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON tipo_personal
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_tipo_personal');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON personal
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_personal');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON competencia
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_competencia');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON personal_competencia
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_personal_competencia');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON especialidad
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_especialidad');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON personal_especialidad
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_personal_especialidad');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON capacitacion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_capacitacion');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON personal_capacitacion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_personal_capacitacion');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON brigada
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_brigada');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON brigada_miembro
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_brigada_miembro');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON estado_personal
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_estado_personal');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON turno
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_turno');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON disponibilidad_personal
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_disponibilidad');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON estado_asignacion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_estado_asignacion');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON asignacion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_asignacion');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON asignacion_personal
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_asignacion_personal');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON seguimiento_asignacion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_seguimiento');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON categoria_recurso
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_categoria');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON proveedor
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_proveedor');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON recurso_suministro
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_recurso');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON recurso_proveedor
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_recurso_proveedor');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON solicitud
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_solicitud');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON detalle_solicitud
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_detalle_solicitud');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON distribucion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_distribucion');
CREATE TRIGGER trg_auditoria AFTER INSERT OR UPDATE OR DELETE ON detalle_distribucion
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_registrar('id_detalle_distribucion');

-- =============================================================================
-- 7. VISTAS
-- =============================================================================

-- 7.1 Contrato de integración (7.6): el Grupo H expone a Logística solo las
-- columnas mínimas del personal disponible (RNF-18, RNF-19, RNF-34).
-- Vista con privilegios del propietario: Logística no lee la tabla personal.
CREATE VIEW personal_disponible AS
SELECT p.id_personal,
       p.nombres,
       tp.nombre                                   AS tipo_personal,
       ep.nombre                                   AS estado,
       d.fecha_inicio,
       d.fecha_fin,
       ARRAY(SELECT e.nombre
               FROM personal_especialidad pe
               JOIN especialidad e ON e.id_especialidad = pe.id_especialidad
              WHERE pe.id_personal = p.id_personal
                AND (pe.vigencia IS NULL OR pe.vigencia >= CURRENT_DATE)
              ORDER BY e.nombre)                   AS especialidades,
       ARRAY(SELECT c.nombre
               FROM personal_competencia pc
               JOIN competencia c ON c.id_competencia = pc.id_competencia
              WHERE pc.id_personal = p.id_personal
              ORDER BY c.nombre)                   AS competencias,
       ARRAY(SELECT bm.id_brigada
               FROM brigada_miembro bm
               JOIN brigada b ON b.id_brigada = bm.id_brigada
              WHERE bm.id_personal = p.id_personal
                AND b.estado <> 'INACTIVA')        AS brigadas
  FROM personal p
  JOIN tipo_personal tp           ON tp.id_tipo_personal = p.id_tipo_personal
  JOIN disponibilidad_personal d  ON d.id_personal = p.id_personal
  JOIN estado_personal ep         ON ep.id_estado_personal = d.id_estado_personal
 WHERE p.estado
   AND now() >= d.fecha_inicio
   AND (d.fecha_fin IS NULL OR now() < d.fecha_fin);
COMMENT ON VIEW personal_disponible IS 'Contrato RR.HH. → Logística: columnas mínimas (sin DNI, apellidos ni contacto).';

-- 7.2 Brigada de cada distribución sin redundancia (RN-16, Paso 02 – L6).
CREATE VIEW v_distribucion_brigada AS
SELECT d.id_distribucion, d.id_solicitud, d.estado, d.fecha_programada,
       a.id_asignacion, a.id_brigada, b.nombre AS brigada
  FROM distribucion d
  LEFT JOIN asignacion a ON a.id_asignacion = d.id_asignacion
  LEFT JOIN brigada b    ON b.id_brigada = a.id_brigada;

-- 7.3 Listado de personal con DNI enmascarado (RNF-34, ISO/IEC 27701).
--     security_invoker: respeta los permisos y la RLS de quien consulta.
CREATE VIEW v_personal_listado WITH (security_invoker = true) AS
SELECT p.id_personal,
       '****' || right(p.dni, 4) AS dni_enmascarado,
       p.nombres, p.apellidos,
       tp.nombre AS tipo_personal,
       p.estado
  FROM personal p
  JOIN tipo_personal tp ON tp.id_tipo_personal = p.id_tipo_personal;

-- 7.4 Paneles COER (IFML: AlertasStockMinimo, AlertasCaducidad, SolicitudesCriticas).
CREATE VIEW v_alertas_stock WITH (security_invoker = true) AS
SELECT r.id_recurso, r.nombre, c.nombre AS categoria, r.stock_actual, r.stock_minimo,
       r.unidad_medida, r.almacen_ubicacion
  FROM recurso_suministro r
  JOIN categoria_recurso c ON c.id_categoria = r.id_categoria
 WHERE r.stock_actual <= r.stock_minimo AND r.estado <> 'INACTIVO';

CREATE VIEW v_alertas_caducidad WITH (security_invoker = true) AS
SELECT r.id_recurso, r.nombre, r.fecha_vencimiento, r.estado,
       (r.fecha_vencimiento - CURRENT_DATE) AS dias_para_vencer
  FROM recurso_suministro r
 WHERE r.fecha_vencimiento IS NOT NULL
   AND r.fecha_vencimiento <= CURRENT_DATE + 30
   AND r.estado <> 'INACTIVO';

CREATE VIEW v_solicitudes_criticas WITH (security_invoker = true) AS
SELECT s.id_solicitud, z.nombre AS zona, s.fecha_solicitud, s.estado,
       now() - s.fecha_solicitud AS tiempo_sin_atencion
  FROM solicitud s
  JOIN zona z ON z.id_zona = s.id_zona
 WHERE s.nivel_prioridad = 'CRITICA'
   AND s.estado IN ('PENDIENTE','PRIORIZADA','APROBADA')
   AND s.fecha_solicitud < now() - INTERVAL '4 hours';

-- 7.5 Función para la RLS del brigadista: asignaciones de su brigada.
CREATE OR REPLACE FUNCTION seguridad.asignaciones_de_mi_brigada()
RETURNS SETOF INTEGER
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT a.id_asignacion FROM asignacion a
   WHERE a.id_brigada = seguridad.claim_int('id_brigada');
$$;

-- =============================================================================
-- 8. ROLES (12) Y PRIVILEGIOS  (Tablas 119, 120 y 120-B del documento)
--    Roles de grupo (NOLOGIN). Para usarlos desde la app, Supabase debe
--    emitir el claim "role" del JWT con el nombre del rol (Custom Access
--    Token Hook); PostgREST cambia a ese rol en cada petición.
--    Nadie tiene DELETE sobre tablas maestras salvo DEV/DBA (sin borrado
--    físico: los cambios de estado se hacen con UPDATE).
-- =============================================================================
DO $$
DECLARE r TEXT;
BEGIN
  FOREACH r IN ARRAY ARRAY['grp_dev_dba', 'grp_arquitecto', 'grp_qa', 'grp_analista', 'grp_jefe_proyecto', 'grp_grupo_h', 'app_coord_logistico', 'app_enc_almacen', 'app_oper_zona', 'app_brigadista', 'app_comandante_coer', 'app_motor_ia'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN', r);
    END IF;
  END LOOP;
  -- PostgREST (Supabase) necesita poder cambiar a los roles de aplicación.
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator') THEN
    FOREACH r IN ARRAY ARRAY['app_coord_logistico', 'app_enc_almacen', 'app_oper_zona', 'app_brigadista', 'app_comandante_coer', 'app_motor_ia'] LOOP
      EXECUTE format('GRANT %I TO authenticator', r);
    END LOOP;
  END IF;
END $$;

COMMENT ON ROLE grp_dev_dba IS 'DEV / DBA: administración total del esquema y migraciones';
COMMENT ON ROLE grp_arquitecto IS 'Arquitecto (AS): lectura de esquema, roles y políticas';
COMMENT ON ROLE grp_qa IS 'Calidad (QA): lectura/escritura solo en el proyecto de pruebas';
COMMENT ON ROLE grp_analista IS 'Analista (AR): lectura para validar reglas de negocio';
COMMENT ON ROLE grp_jefe_proyecto IS 'Jefe de Proyecto (JP): lectura de paneles (vistas)';
COMMENT ON ROLE grp_grupo_h IS 'Grupo H (RR.HH.): su esquema y las entidades compartidas';
COMMENT ON ROLE app_coord_logistico IS 'Coordinador Logístico (ACT-05)';
COMMENT ON ROLE app_enc_almacen IS 'Encargado de Almacén (ACT-06)';
COMMENT ON ROLE app_oper_zona IS 'Operador de Zona (ACT-07) – RLS por zona';
COMMENT ON ROLE app_brigadista IS 'Brigadista (ACT-08) – RLS por brigada';
COMMENT ON ROLE app_comandante_coer IS 'Comandante / COER (ACT-09)';
COMMENT ON ROLE app_motor_ia IS 'Motor IA (EXT-01) – cuenta de servicio con mínimo privilegio';

GRANT USAGE ON SCHEMA public, seguridad TO grp_dev_dba, grp_arquitecto, grp_qa, grp_analista, grp_jefe_proyecto, grp_grupo_h, app_coord_logistico, app_enc_almacen, app_oper_zona, app_brigadista, app_comandante_coer, app_motor_ia;
GRANT USAGE ON SCHEMA auditoria TO grp_dev_dba, grp_arquitecto, app_coord_logistico, app_comandante_coer;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA seguridad TO grp_dev_dba, grp_arquitecto, grp_qa, grp_analista, grp_jefe_proyecto, grp_grupo_h, app_coord_logistico, app_enc_almacen, app_oper_zona, app_brigadista, app_comandante_coer, app_motor_ia;

-- Supabase concede por defecto privilegios a anon y authenticated en public:
-- se retiran para que solo operen los roles definidos aquí.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
  END IF;
END $$;

-- DEV / DBA: administración total del esquema y migraciones
GRANT SELECT, INSERT, UPDATE, DELETE ON emergencia TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON zona TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON tipo_personal TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON personal TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON competencia TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON personal_competencia TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON especialidad TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON personal_especialidad TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON capacitacion TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON personal_capacitacion TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON brigada TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON brigada_miembro TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON estado_personal TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON turno TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON disponibilidad_personal TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON estado_asignacion TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON asignacion TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON asignacion_personal TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON seguimiento_asignacion TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON categoria_recurso TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON proveedor TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON recurso_suministro TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON recurso_proveedor TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON solicitud TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON detalle_solicitud TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON distribucion TO grp_dev_dba;
GRANT SELECT, INSERT, UPDATE, DELETE ON detalle_distribucion TO grp_dev_dba;

-- Arquitecto (AS): lectura de esquema, roles y políticas
GRANT SELECT ON emergencia TO grp_arquitecto;
GRANT SELECT ON zona TO grp_arquitecto;
GRANT SELECT ON tipo_personal TO grp_arquitecto;
GRANT SELECT ON personal TO grp_arquitecto;
GRANT SELECT ON competencia TO grp_arquitecto;
GRANT SELECT ON personal_competencia TO grp_arquitecto;
GRANT SELECT ON especialidad TO grp_arquitecto;
GRANT SELECT ON personal_especialidad TO grp_arquitecto;
GRANT SELECT ON capacitacion TO grp_arquitecto;
GRANT SELECT ON personal_capacitacion TO grp_arquitecto;
GRANT SELECT ON brigada TO grp_arquitecto;
GRANT SELECT ON brigada_miembro TO grp_arquitecto;
GRANT SELECT ON estado_personal TO grp_arquitecto;
GRANT SELECT ON turno TO grp_arquitecto;
GRANT SELECT ON disponibilidad_personal TO grp_arquitecto;
GRANT SELECT ON estado_asignacion TO grp_arquitecto;
GRANT SELECT ON asignacion TO grp_arquitecto;
GRANT SELECT ON asignacion_personal TO grp_arquitecto;
GRANT SELECT ON seguimiento_asignacion TO grp_arquitecto;
GRANT SELECT ON categoria_recurso TO grp_arquitecto;
GRANT SELECT ON proveedor TO grp_arquitecto;
GRANT SELECT ON recurso_suministro TO grp_arquitecto;
GRANT SELECT ON recurso_proveedor TO grp_arquitecto;
GRANT SELECT ON solicitud TO grp_arquitecto;
GRANT SELECT ON detalle_solicitud TO grp_arquitecto;
GRANT SELECT ON distribucion TO grp_arquitecto;
GRANT SELECT ON detalle_distribucion TO grp_arquitecto;

-- Calidad (QA): lectura/escritura solo en el proyecto de pruebas
GRANT SELECT, INSERT, UPDATE ON emergencia TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON zona TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON tipo_personal TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON personal TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON competencia TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON personal_competencia TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON especialidad TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON personal_especialidad TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON capacitacion TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON personal_capacitacion TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON brigada TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON brigada_miembro TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON estado_personal TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON turno TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON disponibilidad_personal TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON estado_asignacion TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON asignacion TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON asignacion_personal TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON seguimiento_asignacion TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON categoria_recurso TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON proveedor TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON recurso_suministro TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON recurso_proveedor TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON solicitud TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON detalle_solicitud TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON distribucion TO grp_qa;
GRANT SELECT, INSERT, UPDATE ON detalle_distribucion TO grp_qa;

-- Analista (AR): lectura para validar reglas de negocio
GRANT SELECT ON emergencia TO grp_analista;
GRANT SELECT ON zona TO grp_analista;
GRANT SELECT ON tipo_personal TO grp_analista;
GRANT SELECT ON personal TO grp_analista;
GRANT SELECT ON competencia TO grp_analista;
GRANT SELECT ON personal_competencia TO grp_analista;
GRANT SELECT ON especialidad TO grp_analista;
GRANT SELECT ON personal_especialidad TO grp_analista;
GRANT SELECT ON capacitacion TO grp_analista;
GRANT SELECT ON personal_capacitacion TO grp_analista;
GRANT SELECT ON brigada TO grp_analista;
GRANT SELECT ON brigada_miembro TO grp_analista;
GRANT SELECT ON estado_personal TO grp_analista;
GRANT SELECT ON turno TO grp_analista;
GRANT SELECT ON disponibilidad_personal TO grp_analista;
GRANT SELECT ON estado_asignacion TO grp_analista;
GRANT SELECT ON asignacion TO grp_analista;
GRANT SELECT ON asignacion_personal TO grp_analista;
GRANT SELECT ON seguimiento_asignacion TO grp_analista;
GRANT SELECT ON categoria_recurso TO grp_analista;
GRANT SELECT ON proveedor TO grp_analista;
GRANT SELECT ON recurso_suministro TO grp_analista;
GRANT SELECT ON recurso_proveedor TO grp_analista;
GRANT SELECT ON solicitud TO grp_analista;
GRANT SELECT ON detalle_solicitud TO grp_analista;
GRANT SELECT ON distribucion TO grp_analista;
GRANT SELECT ON detalle_distribucion TO grp_analista;

-- Jefe de Proyecto (JP): lectura de paneles (vistas)
GRANT SELECT ON emergencia TO grp_jefe_proyecto;
GRANT SELECT ON zona TO grp_jefe_proyecto;
GRANT SELECT ON categoria_recurso TO grp_jefe_proyecto;
GRANT SELECT ON recurso_suministro TO grp_jefe_proyecto;
GRANT SELECT ON solicitud TO grp_jefe_proyecto;

-- Grupo H (RR.HH.): su esquema y las entidades compartidas
GRANT SELECT, INSERT, UPDATE ON emergencia TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON zona TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON tipo_personal TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON personal TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON competencia TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON personal_competencia TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON especialidad TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON personal_especialidad TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON capacitacion TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON personal_capacitacion TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON brigada TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON brigada_miembro TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON estado_personal TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON turno TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON disponibilidad_personal TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON estado_asignacion TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON asignacion TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON asignacion_personal TO grp_grupo_h;
GRANT SELECT, INSERT, UPDATE ON seguimiento_asignacion TO grp_grupo_h;

-- Coordinador Logístico (ACT-05)
GRANT SELECT ON emergencia TO app_coord_logistico;
GRANT SELECT ON zona TO app_coord_logistico;
GRANT SELECT ON categoria_recurso TO app_coord_logistico;
GRANT SELECT, INSERT, UPDATE ON proveedor TO app_coord_logistico;
GRANT SELECT ON recurso_suministro TO app_coord_logistico;
GRANT SELECT, INSERT, UPDATE ON recurso_proveedor TO app_coord_logistico;
GRANT SELECT ON solicitud TO app_coord_logistico;
GRANT SELECT ON detalle_solicitud TO app_coord_logistico;
GRANT SELECT, INSERT, UPDATE ON distribucion TO app_coord_logistico;
GRANT SELECT ON detalle_distribucion TO app_coord_logistico;

-- Encargado de Almacén (ACT-06)
GRANT SELECT ON emergencia TO app_enc_almacen;
GRANT SELECT ON zona TO app_enc_almacen;
GRANT SELECT, INSERT, UPDATE ON categoria_recurso TO app_enc_almacen;
GRANT SELECT ON proveedor TO app_enc_almacen;
GRANT SELECT, INSERT, UPDATE ON recurso_suministro TO app_enc_almacen;
GRANT SELECT ON recurso_proveedor TO app_enc_almacen;
GRANT SELECT ON solicitud TO app_enc_almacen;
GRANT SELECT ON detalle_solicitud TO app_enc_almacen;
GRANT SELECT ON distribucion TO app_enc_almacen;
GRANT SELECT ON detalle_distribucion TO app_enc_almacen;

-- Operador de Zona (ACT-07) – RLS por zona
GRANT SELECT ON emergencia TO app_oper_zona;
GRANT SELECT ON zona TO app_oper_zona;
GRANT SELECT ON categoria_recurso TO app_oper_zona;
GRANT SELECT ON recurso_suministro TO app_oper_zona;
GRANT SELECT, INSERT ON solicitud TO app_oper_zona;
GRANT SELECT, INSERT ON detalle_solicitud TO app_oper_zona;

-- Brigadista (ACT-08) – RLS por brigada
GRANT SELECT ON emergencia TO app_brigadista;
GRANT SELECT ON zona TO app_brigadista;
GRANT SELECT ON distribucion TO app_brigadista;
GRANT SELECT, INSERT, UPDATE ON detalle_distribucion TO app_brigadista;

-- Comandante / COER (ACT-09)
GRANT SELECT, INSERT, UPDATE ON emergencia TO app_comandante_coer;
GRANT SELECT, INSERT, UPDATE ON zona TO app_comandante_coer;
GRANT SELECT ON categoria_recurso TO app_comandante_coer;
GRANT SELECT ON proveedor TO app_comandante_coer;
GRANT SELECT ON recurso_suministro TO app_comandante_coer;
GRANT SELECT ON recurso_proveedor TO app_comandante_coer;
GRANT SELECT, UPDATE (estado, nivel_prioridad) ON solicitud TO app_comandante_coer;
GRANT SELECT ON detalle_solicitud TO app_comandante_coer;
GRANT SELECT ON distribucion TO app_comandante_coer;
GRANT SELECT ON detalle_distribucion TO app_comandante_coer;

-- Motor IA (EXT-01) – cuenta de servicio con mínimo privilegio
GRANT SELECT ON emergencia TO app_motor_ia;
GRANT SELECT ON zona TO app_motor_ia;
GRANT SELECT ON categoria_recurso TO app_motor_ia;
GRANT SELECT ON proveedor TO app_motor_ia;
GRANT SELECT ON recurso_suministro TO app_motor_ia;
GRANT SELECT, UPDATE (nivel_prioridad, estado) ON solicitud TO app_motor_ia;
GRANT SELECT ON detalle_solicitud TO app_motor_ia;
GRANT SELECT, UPDATE (ruta_asignada) ON distribucion TO app_motor_ia;

-- Vistas
GRANT SELECT ON personal_disponible TO grp_dev_dba, grp_arquitecto, grp_analista, grp_grupo_h, app_coord_logistico, app_comandante_coer;
GRANT SELECT ON v_distribucion_brigada TO grp_dev_dba, grp_arquitecto, grp_analista, grp_jefe_proyecto, app_coord_logistico, app_comandante_coer;
GRANT SELECT ON v_personal_listado TO grp_dev_dba, grp_arquitecto, grp_analista, grp_grupo_h;
GRANT SELECT ON v_alertas_stock TO grp_dev_dba, grp_arquitecto, grp_analista, grp_jefe_proyecto, app_coord_logistico, app_enc_almacen, app_comandante_coer;
GRANT SELECT ON v_alertas_caducidad TO grp_dev_dba, grp_arquitecto, grp_analista, grp_jefe_proyecto, app_coord_logistico, app_enc_almacen, app_comandante_coer;
GRANT SELECT ON v_solicitudes_criticas TO grp_dev_dba, grp_arquitecto, grp_analista, grp_jefe_proyecto, app_coord_logistico, app_comandante_coer;

-- Bitácora: solo lectura; el INSERT lo hacen los triggers (SECURITY DEFINER).
REVOKE ALL ON auditoria.bitacora FROM PUBLIC;
GRANT SELECT ON auditoria.bitacora TO grp_dev_dba, grp_arquitecto, app_coord_logistico, app_comandante_coer;
REVOKE EXECUTE ON FUNCTION auditoria.fn_registrar() FROM PUBLIC;

-- -----------------------------------------------------------------------------
-- 8.1 Custom Access Token Hook (Supabase Auth)
--     Copia app_metadata.rol al claim "role" del JWT para que PostgREST use el
--     rol de aplicación. Activar en: Authentication → Hooks → Custom Access
--     Token → función seguridad.custom_access_token_hook.
--     Asignar a cada usuario en app_metadata: {"rol": "app_oper_zona", "id_zona": 3}
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION seguridad.custom_access_token_hook(event JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
AS $$
DECLARE
  v_claims JSONB := event -> 'claims';
  v_rol    TEXT  := event -> 'claims' -> 'app_metadata' ->> 'rol';
BEGIN
  IF v_rol IN ('app_coord_logistico','app_enc_almacen','app_oper_zona',
               'app_brigadista','app_comandante_coer','app_motor_ia') THEN
    v_claims := jsonb_set(v_claims, '{role}', to_jsonb(v_rol));
  END IF;
  RETURN jsonb_set(event, '{claims}', v_claims);
END $$;

REVOKE EXECUTE ON FUNCTION seguridad.custom_access_token_hook(JSONB) FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
    GRANT USAGE ON SCHEMA seguridad TO supabase_auth_admin;
    GRANT EXECUTE ON FUNCTION seguridad.custom_access_token_hook(JSONB) TO supabase_auth_admin;
  END IF;
END $$;

-- =============================================================================
-- 9. SEGURIDAD A NIVEL DE FILA (RLS)
--    Se activa en las 27 tablas. Cada rol solo ve y modifica las filas que
--    su política permite; sin política, no ve nada.
-- =============================================================================
ALTER TABLE emergencia ENABLE ROW LEVEL SECURITY;
ALTER TABLE zona ENABLE ROW LEVEL SECURITY;
ALTER TABLE tipo_personal ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal ENABLE ROW LEVEL SECURITY;
ALTER TABLE competencia ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal_competencia ENABLE ROW LEVEL SECURITY;
ALTER TABLE especialidad ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal_especialidad ENABLE ROW LEVEL SECURITY;
ALTER TABLE capacitacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal_capacitacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE brigada ENABLE ROW LEVEL SECURITY;
ALTER TABLE brigada_miembro ENABLE ROW LEVEL SECURITY;
ALTER TABLE estado_personal ENABLE ROW LEVEL SECURITY;
ALTER TABLE turno ENABLE ROW LEVEL SECURITY;
ALTER TABLE disponibilidad_personal ENABLE ROW LEVEL SECURITY;
ALTER TABLE estado_asignacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE asignacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE asignacion_personal ENABLE ROW LEVEL SECURITY;
ALTER TABLE seguimiento_asignacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE categoria_recurso ENABLE ROW LEVEL SECURITY;
ALTER TABLE proveedor ENABLE ROW LEVEL SECURITY;
ALTER TABLE recurso_suministro ENABLE ROW LEVEL SECURITY;
ALTER TABLE recurso_proveedor ENABLE ROW LEVEL SECURITY;
ALTER TABLE solicitud ENABLE ROW LEVEL SECURITY;
ALTER TABLE detalle_solicitud ENABLE ROW LEVEL SECURITY;
ALTER TABLE distribucion ENABLE ROW LEVEL SECURITY;
ALTER TABLE detalle_distribucion ENABLE ROW LEVEL SECURITY;

-- emergencia
CREATE POLICY p_g_dev_dba_all ON emergencia FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON emergencia FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON emergencia FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON emergencia FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON emergencia FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON emergencia FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_jefe_proyecto_sel ON emergencia FOR SELECT TO grp_jefe_proyecto USING (true);
CREATE POLICY p_g_grupo_h_sel ON emergencia FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON emergencia FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON emergencia FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);
CREATE POLICY p_a_coord_logistico_sel ON emergencia FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON emergencia FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_oper_zona_sel ON emergencia FOR SELECT TO app_oper_zona USING (true);
CREATE POLICY p_a_brigadista_sel ON emergencia FOR SELECT TO app_brigadista USING (true);
CREATE POLICY p_a_comandante_coer_sel ON emergencia FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_comandante_coer_ins ON emergencia FOR INSERT TO app_comandante_coer WITH CHECK (true);
CREATE POLICY p_a_comandante_coer_upd ON emergencia FOR UPDATE TO app_comandante_coer USING (true) WITH CHECK (true);
CREATE POLICY p_a_motor_ia_sel ON emergencia FOR SELECT TO app_motor_ia USING (true);

-- zona
CREATE POLICY p_g_dev_dba_all ON zona FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON zona FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON zona FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON zona FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON zona FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON zona FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_jefe_proyecto_sel ON zona FOR SELECT TO grp_jefe_proyecto USING (true);
CREATE POLICY p_g_grupo_h_sel ON zona FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON zona FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON zona FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);
CREATE POLICY p_a_coord_logistico_sel ON zona FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON zona FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_oper_zona_sel ON zona FOR SELECT TO app_oper_zona USING (true);
CREATE POLICY p_a_brigadista_sel ON zona FOR SELECT TO app_brigadista USING (true);
CREATE POLICY p_a_comandante_coer_sel ON zona FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_comandante_coer_ins ON zona FOR INSERT TO app_comandante_coer WITH CHECK (true);
CREATE POLICY p_a_comandante_coer_upd ON zona FOR UPDATE TO app_comandante_coer USING (true) WITH CHECK (true);
CREATE POLICY p_a_motor_ia_sel ON zona FOR SELECT TO app_motor_ia USING (true);

-- tipo_personal
CREATE POLICY p_g_dev_dba_all ON tipo_personal FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON tipo_personal FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON tipo_personal FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON tipo_personal FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON tipo_personal FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON tipo_personal FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON tipo_personal FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON tipo_personal FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON tipo_personal FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- personal
CREATE POLICY p_g_dev_dba_all ON personal FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON personal FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON personal FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON personal FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON personal FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON personal FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON personal FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON personal FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON personal FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- competencia
CREATE POLICY p_g_dev_dba_all ON competencia FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON competencia FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON competencia FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON competencia FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON competencia FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON competencia FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON competencia FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON competencia FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON competencia FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- personal_competencia
CREATE POLICY p_g_dev_dba_all ON personal_competencia FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON personal_competencia FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON personal_competencia FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON personal_competencia FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON personal_competencia FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON personal_competencia FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON personal_competencia FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON personal_competencia FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON personal_competencia FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- especialidad
CREATE POLICY p_g_dev_dba_all ON especialidad FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON especialidad FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON especialidad FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON especialidad FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON especialidad FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON especialidad FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON especialidad FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON especialidad FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON especialidad FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- personal_especialidad
CREATE POLICY p_g_dev_dba_all ON personal_especialidad FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON personal_especialidad FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON personal_especialidad FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON personal_especialidad FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON personal_especialidad FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON personal_especialidad FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON personal_especialidad FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON personal_especialidad FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON personal_especialidad FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- capacitacion
CREATE POLICY p_g_dev_dba_all ON capacitacion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON capacitacion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON capacitacion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON capacitacion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON capacitacion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON capacitacion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON capacitacion FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON capacitacion FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON capacitacion FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- personal_capacitacion
CREATE POLICY p_g_dev_dba_all ON personal_capacitacion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON personal_capacitacion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON personal_capacitacion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON personal_capacitacion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON personal_capacitacion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON personal_capacitacion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON personal_capacitacion FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON personal_capacitacion FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON personal_capacitacion FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- brigada
CREATE POLICY p_g_dev_dba_all ON brigada FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON brigada FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON brigada FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON brigada FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON brigada FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON brigada FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON brigada FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON brigada FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON brigada FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- brigada_miembro
CREATE POLICY p_g_dev_dba_all ON brigada_miembro FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON brigada_miembro FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON brigada_miembro FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON brigada_miembro FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON brigada_miembro FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON brigada_miembro FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON brigada_miembro FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON brigada_miembro FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON brigada_miembro FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- estado_personal
CREATE POLICY p_g_dev_dba_all ON estado_personal FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON estado_personal FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON estado_personal FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON estado_personal FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON estado_personal FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON estado_personal FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON estado_personal FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON estado_personal FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON estado_personal FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- turno
CREATE POLICY p_g_dev_dba_all ON turno FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON turno FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON turno FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON turno FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON turno FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON turno FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON turno FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON turno FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON turno FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- disponibilidad_personal
CREATE POLICY p_g_dev_dba_all ON disponibilidad_personal FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON disponibilidad_personal FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON disponibilidad_personal FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON disponibilidad_personal FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON disponibilidad_personal FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON disponibilidad_personal FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON disponibilidad_personal FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON disponibilidad_personal FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON disponibilidad_personal FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- estado_asignacion
CREATE POLICY p_g_dev_dba_all ON estado_asignacion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON estado_asignacion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON estado_asignacion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON estado_asignacion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON estado_asignacion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON estado_asignacion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON estado_asignacion FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON estado_asignacion FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON estado_asignacion FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- asignacion
CREATE POLICY p_g_dev_dba_all ON asignacion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON asignacion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON asignacion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON asignacion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON asignacion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON asignacion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON asignacion FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON asignacion FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON asignacion FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- asignacion_personal
CREATE POLICY p_g_dev_dba_all ON asignacion_personal FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON asignacion_personal FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON asignacion_personal FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON asignacion_personal FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON asignacion_personal FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON asignacion_personal FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON asignacion_personal FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON asignacion_personal FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON asignacion_personal FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- seguimiento_asignacion
CREATE POLICY p_g_dev_dba_all ON seguimiento_asignacion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON seguimiento_asignacion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON seguimiento_asignacion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON seguimiento_asignacion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON seguimiento_asignacion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON seguimiento_asignacion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_grupo_h_sel ON seguimiento_asignacion FOR SELECT TO grp_grupo_h USING (true);
CREATE POLICY p_g_grupo_h_ins ON seguimiento_asignacion FOR INSERT TO grp_grupo_h WITH CHECK (true);
CREATE POLICY p_g_grupo_h_upd ON seguimiento_asignacion FOR UPDATE TO grp_grupo_h USING (true) WITH CHECK (true);

-- categoria_recurso
CREATE POLICY p_g_dev_dba_all ON categoria_recurso FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON categoria_recurso FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON categoria_recurso FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON categoria_recurso FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON categoria_recurso FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON categoria_recurso FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_jefe_proyecto_sel ON categoria_recurso FOR SELECT TO grp_jefe_proyecto USING (true);
CREATE POLICY p_a_coord_logistico_sel ON categoria_recurso FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON categoria_recurso FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_enc_almacen_ins ON categoria_recurso FOR INSERT TO app_enc_almacen WITH CHECK (true);
CREATE POLICY p_a_enc_almacen_upd ON categoria_recurso FOR UPDATE TO app_enc_almacen USING (true) WITH CHECK (true);
CREATE POLICY p_a_oper_zona_sel ON categoria_recurso FOR SELECT TO app_oper_zona USING (true);
CREATE POLICY p_a_comandante_coer_sel ON categoria_recurso FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_motor_ia_sel ON categoria_recurso FOR SELECT TO app_motor_ia USING (true);

-- proveedor
CREATE POLICY p_g_dev_dba_all ON proveedor FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON proveedor FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON proveedor FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON proveedor FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON proveedor FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON proveedor FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_a_coord_logistico_sel ON proveedor FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_coord_logistico_ins ON proveedor FOR INSERT TO app_coord_logistico WITH CHECK (true);
CREATE POLICY p_a_coord_logistico_upd ON proveedor FOR UPDATE TO app_coord_logistico USING (true) WITH CHECK (true);
CREATE POLICY p_a_enc_almacen_sel ON proveedor FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_comandante_coer_sel ON proveedor FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_motor_ia_sel ON proveedor FOR SELECT TO app_motor_ia USING (true);

-- recurso_suministro
CREATE POLICY p_g_dev_dba_all ON recurso_suministro FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON recurso_suministro FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON recurso_suministro FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON recurso_suministro FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON recurso_suministro FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON recurso_suministro FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_jefe_proyecto_sel ON recurso_suministro FOR SELECT TO grp_jefe_proyecto USING (true);
CREATE POLICY p_a_coord_logistico_sel ON recurso_suministro FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON recurso_suministro FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_enc_almacen_ins ON recurso_suministro FOR INSERT TO app_enc_almacen WITH CHECK (true);
CREATE POLICY p_a_enc_almacen_upd ON recurso_suministro FOR UPDATE TO app_enc_almacen USING (true) WITH CHECK (true);
CREATE POLICY p_a_oper_zona_sel ON recurso_suministro FOR SELECT TO app_oper_zona USING (true);
CREATE POLICY p_a_comandante_coer_sel ON recurso_suministro FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_motor_ia_sel ON recurso_suministro FOR SELECT TO app_motor_ia USING (true);

-- recurso_proveedor
CREATE POLICY p_g_dev_dba_all ON recurso_proveedor FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON recurso_proveedor FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON recurso_proveedor FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON recurso_proveedor FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON recurso_proveedor FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON recurso_proveedor FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_a_coord_logistico_sel ON recurso_proveedor FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_coord_logistico_ins ON recurso_proveedor FOR INSERT TO app_coord_logistico WITH CHECK (true);
CREATE POLICY p_a_coord_logistico_upd ON recurso_proveedor FOR UPDATE TO app_coord_logistico USING (true) WITH CHECK (true);
CREATE POLICY p_a_enc_almacen_sel ON recurso_proveedor FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_comandante_coer_sel ON recurso_proveedor FOR SELECT TO app_comandante_coer USING (true);

-- solicitud
CREATE POLICY p_g_dev_dba_all ON solicitud FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON solicitud FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON solicitud FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON solicitud FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON solicitud FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON solicitud FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_g_jefe_proyecto_sel ON solicitud FOR SELECT TO grp_jefe_proyecto USING (true);
CREATE POLICY p_a_coord_logistico_sel ON solicitud FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON solicitud FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_oper_zona_sel ON solicitud FOR SELECT TO app_oper_zona USING (id_zona = seguridad.claim_int('id_zona'));
CREATE POLICY p_a_oper_zona_ins ON solicitud FOR INSERT TO app_oper_zona WITH CHECK (id_zona = seguridad.claim_int('id_zona'));
CREATE POLICY p_a_comandante_coer_sel ON solicitud FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_comandante_coer_upd ON solicitud FOR UPDATE TO app_comandante_coer USING (true) WITH CHECK (true);
CREATE POLICY p_a_motor_ia_sel ON solicitud FOR SELECT TO app_motor_ia USING (true);
CREATE POLICY p_a_motor_ia_upd ON solicitud FOR UPDATE TO app_motor_ia USING (true) WITH CHECK (true);

-- detalle_solicitud
CREATE POLICY p_g_dev_dba_all ON detalle_solicitud FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON detalle_solicitud FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON detalle_solicitud FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON detalle_solicitud FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON detalle_solicitud FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON detalle_solicitud FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_a_coord_logistico_sel ON detalle_solicitud FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON detalle_solicitud FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_oper_zona_sel ON detalle_solicitud FOR SELECT TO app_oper_zona USING (id_solicitud IN (SELECT s.id_solicitud FROM solicitud s WHERE s.id_zona = seguridad.claim_int('id_zona')));
CREATE POLICY p_a_oper_zona_ins ON detalle_solicitud FOR INSERT TO app_oper_zona WITH CHECK (id_solicitud IN (SELECT s.id_solicitud FROM solicitud s WHERE s.id_zona = seguridad.claim_int('id_zona')));
CREATE POLICY p_a_comandante_coer_sel ON detalle_solicitud FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_motor_ia_sel ON detalle_solicitud FOR SELECT TO app_motor_ia USING (true);

-- distribucion
CREATE POLICY p_g_dev_dba_all ON distribucion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON distribucion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON distribucion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON distribucion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON distribucion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON distribucion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_a_coord_logistico_sel ON distribucion FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_coord_logistico_ins ON distribucion FOR INSERT TO app_coord_logistico WITH CHECK (true);
CREATE POLICY p_a_coord_logistico_upd ON distribucion FOR UPDATE TO app_coord_logistico USING (true) WITH CHECK (true);
CREATE POLICY p_a_enc_almacen_sel ON distribucion FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_brigadista_sel ON distribucion FOR SELECT TO app_brigadista USING (id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada()));
CREATE POLICY p_a_comandante_coer_sel ON distribucion FOR SELECT TO app_comandante_coer USING (true);
CREATE POLICY p_a_motor_ia_sel ON distribucion FOR SELECT TO app_motor_ia USING (true);
CREATE POLICY p_a_motor_ia_upd ON distribucion FOR UPDATE TO app_motor_ia USING (true) WITH CHECK (true);

-- detalle_distribucion
CREATE POLICY p_g_dev_dba_all ON detalle_distribucion FOR ALL TO grp_dev_dba USING (true) WITH CHECK (true);
CREATE POLICY p_g_arquitecto_sel ON detalle_distribucion FOR SELECT TO grp_arquitecto USING (true);
CREATE POLICY p_g_qa_sel ON detalle_distribucion FOR SELECT TO grp_qa USING (true);
CREATE POLICY p_g_qa_ins ON detalle_distribucion FOR INSERT TO grp_qa WITH CHECK (true);
CREATE POLICY p_g_qa_upd ON detalle_distribucion FOR UPDATE TO grp_qa USING (true) WITH CHECK (true);
CREATE POLICY p_g_analista_sel ON detalle_distribucion FOR SELECT TO grp_analista USING (true);
CREATE POLICY p_a_coord_logistico_sel ON detalle_distribucion FOR SELECT TO app_coord_logistico USING (true);
CREATE POLICY p_a_enc_almacen_sel ON detalle_distribucion FOR SELECT TO app_enc_almacen USING (true);
CREATE POLICY p_a_brigadista_sel ON detalle_distribucion FOR SELECT TO app_brigadista USING (id_distribucion IN (SELECT d.id_distribucion FROM distribucion d WHERE d.id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada())));
CREATE POLICY p_a_brigadista_ins ON detalle_distribucion FOR INSERT TO app_brigadista WITH CHECK (id_distribucion IN (SELECT d.id_distribucion FROM distribucion d WHERE d.id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada())));
CREATE POLICY p_a_brigadista_upd ON detalle_distribucion FOR UPDATE TO app_brigadista USING (id_distribucion IN (SELECT d.id_distribucion FROM distribucion d WHERE d.id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada()))) WITH CHECK (id_distribucion IN (SELECT d.id_distribucion FROM distribucion d WHERE d.id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada())));
CREATE POLICY p_a_comandante_coer_sel ON detalle_distribucion FOR SELECT TO app_comandante_coer USING (true);

-- =============================================================================
-- 10. DATOS SEMILLA DE CATÁLOGOS
-- =============================================================================
INSERT INTO tipo_personal (nombre, descripcion) VALUES
  ('Médico', 'Personal de salud'),
  ('Rescatista', 'Búsqueda y rescate'),
  ('Técnico', 'Soporte técnico y logístico de campo'),
  ('Administrativo', 'Soporte administrativo del COER');

INSERT INTO estado_personal (nombre, descripcion) VALUES
  ('DISPONIBLE', 'Puede ser asignado'),
  ('ASIGNADO', 'Desplegado en una asignación'),
  ('DESCANSO', 'Descanso obligatorio (control de fatiga, ISO 45001)'),
  ('NO DISPONIBLE', 'Licencia, enfermedad u otra causa');

INSERT INTO estado_asignacion (nombre) VALUES
  ('REGISTRADA'), ('APROBADA'), ('EN CURSO'), ('FINALIZADA'), ('CANCELADA');

INSERT INTO turno (nombre, hora_inicio, hora_fin) VALUES
  ('Día', '07:00', '19:00'),
  ('Noche', '19:00', '07:00');

INSERT INTO especialidad (nombre, descripcion) VALUES
  ('BREC', 'Búsqueda y rescate en estructuras colapsadas'),
  ('Atención prehospitalaria', 'Primera respuesta médica'),
  ('Rescate acuático', 'Rescate en ríos e inundaciones');

INSERT INTO competencia (nombre) VALUES
  ('Primeros auxilios'), ('Manejo de cuerdas'), ('Conducción 4x4'), ('Radiocomunicación');

INSERT INTO categoria_recurso (nombre, descripcion) VALUES
  ('Alimentos', 'Víveres no perecibles'),
  ('Agua', 'Agua envasada y potabilización'),
  ('Medicinas', 'Medicamentos e insumos médicos'),
  ('Refugio', 'Carpas, frazadas, colchones'),
  ('Herramientas', 'Herramientas y equipos de rescate');

COMMIT;

-- =============================================================================
-- 11. CONSULTAS DE VERIFICACIÓN (ejecutar después del script)
-- =============================================================================
-- Tablas de negocio en public (esperado: 27)
SELECT count(*) AS tablas FROM information_schema.tables
 WHERE table_schema = 'public' AND table_type = 'BASE TABLE';

-- Llaves foráneas (esperado: 30)
SELECT count(*) AS llaves_foraneas FROM information_schema.table_constraints
 WHERE table_schema = 'public' AND constraint_type = 'FOREIGN KEY';

-- Restricciones UNIQUE, CHECK con nombre, índices, roles y políticas
SELECT
  (SELECT count(*) FROM information_schema.table_constraints
    WHERE table_schema = 'public' AND constraint_type = 'UNIQUE')                      AS uniques,
  (SELECT count(*) FROM pg_indexes WHERE schemaname = 'public' AND indexname LIKE 'idx_%') AS indices,
  (SELECT count(*) FROM pg_roles WHERE rolname LIKE 'grp\_%' OR rolname LIKE 'app\_%')    AS roles,
  (SELECT count(*) FROM pg_policies WHERE schemaname = 'public')                          AS politicas_rls;

-- =============================================================================
-- LIMPIEZA (solo para reejecutar en un proyecto de pruebas; descomentar)
-- =============================================================================
-- DROP SCHEMA auditoria CASCADE;
-- DROP SCHEMA seguridad CASCADE;
-- DROP TABLE IF EXISTS detalle_distribucion, distribucion, detalle_solicitud, solicitud,
--   recurso_proveedor, recurso_suministro, proveedor, categoria_recurso,
--   seguimiento_asignacion, asignacion_personal, asignacion, estado_asignacion,
--   disponibilidad_personal, turno, estado_personal, brigada_miembro, brigada,
--   personal_capacitacion, capacitacion, personal_especialidad, especialidad,
--   personal_competencia, competencia, personal, tipo_personal, zona, emergencia CASCADE;
-- DROP FUNCTION IF EXISTS fn_recurso_audit_timestamp, fn_distribucion_rn17,
--   fn_disponibilidad_solapamiento, fn_recurso_estado_stock CASCADE;
-- DO $$ DECLARE r TEXT; BEGIN
--   FOREACH r IN ARRAY ARRAY['grp_dev_dba','grp_arquitecto','grp_qa','grp_analista',
--     'grp_jefe_proyecto','grp_grupo_h','app_coord_logistico','app_enc_almacen',
--     'app_oper_zona','app_brigadista','app_comandante_coer','app_motor_ia'] LOOP
--     EXECUTE format('DROP OWNED BY %I', r); EXECUTE format('DROP ROLE IF EXISTS %I', r);
--   END LOOP; END $$;
