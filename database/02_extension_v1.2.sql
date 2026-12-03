-- =============================================================================
--  SIGDN – Extensión v1.2 (ejecutar DESPUÉS de 01_esquema_v1.1.sql)
--
--  No modifica ninguna de las 27 tablas de negocio ni sus 30 llaves foráneas,
--  por lo que el MER (Pasos 01–08) se mantiene sin cambios.
--  Agrega solamente:
--    1. Rol de aplicación app_coord_rrhh (Coordinador de RR.HH.), que faltaba
--       para que el módulo de RR.HH. pueda operar desde la web.
--    2. Privilegios faltantes del brigadista para confirmar entregas (RF-LG-09).
--    3. Esquema "ia": modelos (coeficientes) y funciones del Motor IA (EXT-01).
--    4. auditoria.recomendacion_ia: trazabilidad de cada recomendación
--       automática (RNF-30). Igual que auditoria.bitacora, queda fuera del
--       modelo de negocio.
--    5. Funciones RPC públicas que consume el frontend.
-- =============================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS ia;
REVOKE ALL ON SCHEMA ia FROM PUBLIC;

-- =============================================================================
-- 1. ROL app_coord_rrhh
-- =============================================================================
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_coord_rrhh') THEN
    CREATE ROLE app_coord_rrhh NOLOGIN;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator') THEN
    GRANT app_coord_rrhh TO authenticator;
  END IF;
END $$;
COMMENT ON ROLE app_coord_rrhh IS 'Coordinador de RR.HH. (ACT-01) – gestión de personal, brigadas, disponibilidad y asignaciones';

GRANT USAGE ON SCHEMA public, seguridad TO app_coord_rrhh;
GRANT EXECUTE ON FUNCTION seguridad.claim(TEXT), seguridad.claim_int(TEXT) TO app_coord_rrhh;
GRANT SELECT ON emergencia, zona TO app_coord_rrhh;
GRANT SELECT, INSERT, UPDATE ON
  tipo_personal, personal, competencia, personal_competencia, especialidad,
  personal_especialidad, capacitacion, personal_capacitacion, brigada,
  brigada_miembro, estado_personal, turno, disponibilidad_personal,
  estado_asignacion, asignacion, asignacion_personal, seguimiento_asignacion
TO app_coord_rrhh;
GRANT SELECT ON personal_disponible, v_personal_listado, v_distribucion_brigada TO app_coord_rrhh;
GRANT USAGE ON SCHEMA auditoria TO app_coord_rrhh;
GRANT SELECT ON auditoria.bitacora TO app_coord_rrhh;

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['tipo_personal','personal','competencia','personal_competencia',
    'especialidad','personal_especialidad','capacitacion','personal_capacitacion','brigada',
    'brigada_miembro','estado_personal','turno','disponibilidad_personal','estado_asignacion',
    'asignacion','asignacion_personal','seguimiento_asignacion'] LOOP
    EXECUTE format('CREATE POLICY p_a_coord_rrhh_sel ON %I FOR SELECT TO app_coord_rrhh USING (true)', t);
    EXECUTE format('CREATE POLICY p_a_coord_rrhh_ins ON %I FOR INSERT TO app_coord_rrhh WITH CHECK (true)', t);
    EXECUTE format('CREATE POLICY p_a_coord_rrhh_upd ON %I FOR UPDATE TO app_coord_rrhh USING (true) WITH CHECK (true)', t);
  END LOOP;
  CREATE POLICY p_a_coord_rrhh_sel ON emergencia FOR SELECT TO app_coord_rrhh USING (true);
  CREATE POLICY p_a_coord_rrhh_sel ON zona FOR SELECT TO app_coord_rrhh USING (true);
END $$;

-- Custom Access Token Hook: se reemplaza para incluir app_coord_rrhh.
CREATE OR REPLACE FUNCTION seguridad.custom_access_token_hook(event JSONB)
RETURNS JSONB
LANGUAGE plpgsql STABLE
AS $$
DECLARE
  v_claims JSONB := event -> 'claims';
  v_rol    TEXT  := event -> 'claims' -> 'app_metadata' ->> 'rol';
BEGIN
  IF v_rol IN ('app_coord_logistico','app_enc_almacen','app_oper_zona','app_brigadista',
               'app_comandante_coer','app_motor_ia','app_coord_rrhh') THEN
    v_claims := jsonb_set(v_claims, '{role}', to_jsonb(v_rol));
  END IF;
  RETURN jsonb_set(event, '{claims}', v_claims);
END $$;

-- =============================================================================
-- 2. BRIGADISTA: confirmación de entrega (RF-LG-09)
--    En v1.1 solo podía leer distribucion; necesita registrar estado y
--    fecha_entrega_real, y ver el nombre de los recursos y la zona de destino.
-- =============================================================================
GRANT UPDATE (estado, fecha_entrega_real) ON distribucion TO app_brigadista;
GRANT SELECT ON recurso_suministro, categoria_recurso, solicitud TO app_brigadista;

CREATE POLICY p_a_brigadista_upd ON distribucion FOR UPDATE TO app_brigadista
  USING (id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada()))
  WITH CHECK (id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada()));
CREATE POLICY p_a_brigadista_sel ON recurso_suministro FOR SELECT TO app_brigadista USING (true);
CREATE POLICY p_a_brigadista_sel ON categoria_recurso FOR SELECT TO app_brigadista USING (true);
CREATE POLICY p_a_brigadista_sel ON solicitud FOR SELECT TO app_brigadista
  USING (id_solicitud IN (SELECT d.id_solicitud FROM distribucion d
                           WHERE d.id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada())));

-- =============================================================================
-- 3. MODELOS DEL MOTOR IA
--    Cada modelo guarda sus coeficientes en JSON. El entrenamiento se hace
--    fuera (ia/entrenar_modelos.py, scikit-learn) y la predicción se calcula
--    aquí, dentro de PostgreSQL, sin servidores adicionales.
-- =============================================================================
CREATE TABLE ia.modelo (
  id_modelo        INTEGER GENERATED ALWAYS AS IDENTITY,
  nombre           TEXT        NOT NULL,
  version          INTEGER     NOT NULL,
  algoritmo        TEXT        NOT NULL,
  caracteristicas  TEXT[]      NOT NULL,
  coeficientes     JSONB       NOT NULL,
  metricas         JSONB,
  activo           BOOLEAN     NOT NULL DEFAULT FALSE,
  fecha            TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT pk_modelo PRIMARY KEY (id_modelo),
  CONSTRAINT uq_modelo_version UNIQUE (nombre, version),
  CONSTRAINT ck_modelo_nombre CHECK (nombre IN ('ranking_personal','prioridad_solicitud'))
);
CREATE UNIQUE INDEX uq_modelo_activo ON ia.modelo (nombre) WHERE activo;
COMMENT ON TABLE ia.modelo IS 'Modelos del Motor IA (EXT-01). Fuera del modelo de negocio.';

-- Modelos base (v0): ponderación experta. Se usan hasta cargar 04_modelos_ia.sql.
INSERT INTO ia.modelo (nombre, version, algoritmo, caracteristicas, coeficientes, metricas, activo) VALUES
('ranking_personal', 0, 'Ponderación experta (línea base)',
 ARRAY['f_especialidad','f_competencia','f_certificaciones','f_experiencia','f_experiencia_tipo','f_historial','f_carga'],
 '{"intercepto": -2.5,
   "pesos": {"f_especialidad": 2.0, "f_competencia": 1.5, "f_certificaciones": 0.6, "f_experiencia": 0.5,
             "f_experiencia_tipo": 1.0, "f_historial": 1.0, "f_carga": -2.0}}', NULL, TRUE),
('prioridad_solicitud', 0, 'Ponderación experta (línea base)',
 ARRAY['f_riesgo','f_poblacion','f_severidad','f_recursos_criticos','f_volumen'],
 '{"clases": ["BAJA","MEDIA","ALTA","CRITICA"],
   "intercepto": {"BAJA": 0, "MEDIA": -7.5, "ALTA": -18, "CRITICA": -31.5},
   "pesos": {
     "BAJA":    {"f_riesgo": 0,    "f_poblacion": 0,   "f_severidad": 0,   "f_recursos_criticos": 0, "f_volumen": 0},
     "MEDIA":   {"f_riesgo": 6.6,  "f_poblacion": 3.6, "f_severidad": 4.5, "f_recursos_criticos": 3, "f_volumen": 1.5},
     "ALTA":    {"f_riesgo": 13.2, "f_poblacion": 7.2, "f_severidad": 9,   "f_recursos_criticos": 6, "f_volumen": 3},
     "CRITICA": {"f_riesgo": 19.8, "f_poblacion": 10.8,"f_severidad": 13.5,"f_recursos_criticos": 9, "f_volumen": 4.5}}}',
 NULL, TRUE);

-- =============================================================================
-- 4. TRAZABILIDAD DE RECOMENDACIONES (RNF-30)
-- =============================================================================
CREATE TABLE auditoria.recomendacion_ia (
  id_recomendacion BIGINT GENERATED ALWAYS AS IDENTITY,
  fecha            TIMESTAMPTZ NOT NULL DEFAULT now(),
  usuario          TEXT,
  rol_bd           TEXT        NOT NULL,
  tipo             TEXT        NOT NULL,
  modelo           TEXT        NOT NULL,
  entrada          JSONB       NOT NULL,
  salida           JSONB       NOT NULL,
  CONSTRAINT pk_recomendacion_ia PRIMARY KEY (id_recomendacion),
  CONSTRAINT ck_recomendacion_tipo CHECK (tipo IN ('RANKING_PERSONAL','PRIORIZACION_SOLICITUDES'))
);
CREATE INDEX idx_recomendacion_fecha ON auditoria.recomendacion_ia (fecha DESC);
CREATE TRIGGER trg_recomendacion_inmutable
  BEFORE UPDATE OR DELETE ON auditoria.recomendacion_ia
  FOR EACH ROW EXECUTE FUNCTION auditoria.fn_inmutable();
REVOKE ALL ON auditoria.recomendacion_ia FROM PUBLIC;
GRANT SELECT ON auditoria.recomendacion_ia TO grp_dev_dba, grp_arquitecto, app_coord_rrhh, app_comandante_coer;

CREATE OR REPLACE FUNCTION ia.registrar(p_tipo TEXT, p_modelo TEXT, p_entrada JSONB, p_salida JSONB)
RETURNS VOID LANGUAGE sql SECURITY DEFINER SET search_path = public, auditoria AS $$
  INSERT INTO auditoria.recomendacion_ia (usuario, rol_bd, tipo, modelo, entrada, salida)
  VALUES (seguridad.claim('sub'), COALESCE(NULLIF(current_setting('role', true), 'none'), session_user),
          p_tipo, p_modelo, p_entrada, p_salida);
$$;

-- =============================================================================
-- 5. FUNCIONES DEL MOTOR IA (esquema ia, no expuestas)
-- =============================================================================
CREATE OR REPLACE FUNCTION ia.nivel_num(p TEXT) RETURNS NUMERIC LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p WHEN 'BASICO' THEN 0.25 WHEN 'INTERMEDIO' THEN 0.5 WHEN 'AVANZADO' THEN 0.75 WHEN 'EXPERTO' THEN 1 ELSE 0 END::NUMERIC;
$$;
CREATE OR REPLACE FUNCTION ia.riesgo_num(p TEXT) RETURNS NUMERIC LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p WHEN 'BAJO' THEN 0.25 WHEN 'MEDIO' THEN 0.5 WHEN 'ALTO' THEN 0.75 WHEN 'CRITICO' THEN 1 ELSE 0 END::NUMERIC;
$$;
CREATE OR REPLACE FUNCTION ia.severidad_num(p TEXT) RETURNS NUMERIC LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE p WHEN 'BAJO' THEN 0.2 WHEN 'MEDIO' THEN 0.4 WHEN 'ALTO' THEN 0.6 WHEN 'MUY ALTO' THEN 0.8 WHEN 'CRITICO' THEN 1 ELSE 0 END::NUMERIC;
$$;

-- Clase de emergencia a partir de emergencia.tipo (p. ej. "Inundación – Río Chicama").
CREATE OR REPLACE FUNCTION ia.clase_emergencia(p_tipo TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN p_tipo ILIKE 'sismo%'          THEN 'SISMO'
    WHEN p_tipo ILIKE 'deslizamiento%'  THEN 'DESLIZAMIENTO'
    WHEN p_tipo ILIKE 'huaico%'         THEN 'HUAICO'
    WHEN p_tipo ILIKE 'inundaci%'       THEN 'INUNDACION'
    WHEN p_tipo ILIKE 'lluvia%'         THEN 'LLUVIAS'
    WHEN p_tipo ILIKE 'incendio%'       THEN 'INCENDIO'
    ELSE 'OTRO' END;
$$;

-- Perfil requerido por defecto según la clase de emergencia (el coordinador
-- puede cambiarlo en la interfaz).
CREATE OR REPLACE FUNCTION ia.perfil_emergencia(p_tipo TEXT, OUT especialidades INTEGER[], OUT competencias INTEGER[])
LANGUAGE sql STABLE SET search_path = public AS $$
  WITH p AS (
    SELECT CASE ia.clase_emergencia(p_tipo)
             WHEN 'SISMO' THEN ARRAY['BREC'] WHEN 'DESLIZAMIENTO' THEN ARRAY['BREC'] WHEN 'HUAICO' THEN ARRAY['BREC']
             WHEN 'INUNDACION' THEN ARRAY['Rescate acuático'] WHEN 'LLUVIAS' THEN ARRAY['Rescate acuático']
             ELSE ARRAY['Atención prehospitalaria'] END AS esp,
           CASE ia.clase_emergencia(p_tipo)
             WHEN 'SISMO' THEN ARRAY['Manejo de cuerdas','Primeros auxilios']
             WHEN 'DESLIZAMIENTO' THEN ARRAY['Manejo de cuerdas','Conducción 4x4']
             WHEN 'HUAICO' THEN ARRAY['Manejo de cuerdas','Conducción 4x4']
             WHEN 'INUNDACION' THEN ARRAY['Conducción 4x4','Primeros auxilios']
             WHEN 'LLUVIAS' THEN ARRAY['Conducción 4x4','Primeros auxilios']
             WHEN 'INCENDIO' THEN ARRAY['Radiocomunicación','Primeros auxilios']
             ELSE ARRAY['Primeros auxilios','Radiocomunicación'] END AS comp)
  SELECT (SELECT array_agg(e.id_especialidad ORDER BY e.id_especialidad) FROM especialidad e, p WHERE e.nombre = ANY (p.esp)),
         (SELECT array_agg(c.id_competencia ORDER BY c.id_competencia) FROM competencia c, p WHERE c.nombre = ANY (p.comp));
$$;

-- Horas en estado ASIGNADO de una persona dentro de [p_desde, p_hasta).
CREATE OR REPLACE FUNCTION ia.horas_asignado(p_id INTEGER, p_desde TIMESTAMPTZ, p_hasta TIMESTAMPTZ)
RETURNS NUMERIC LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT COALESCE(sum(GREATEST(0, extract(epoch FROM
           LEAST(COALESCE(d.fecha_fin, 'infinity'), p_hasta) - GREATEST(d.fecha_inicio, p_desde))) / 3600), 0)::NUMERIC
    FROM disponibilidad_personal d
    JOIN estado_personal ep ON ep.id_estado_personal = d.id_estado_personal
   WHERE d.id_personal = p_id AND ep.nombre = 'ASIGNADO'
     AND d.fecha_inicio < p_hasta AND COALESCE(d.fecha_fin, 'infinity') > p_desde;
$$;

-- Características de un candidato en un momento dado (todas en [0,1]).
-- Se usan igual para entrenar (historial) y para predecir (ahora).
CREATE OR REPLACE FUNCTION ia.features_persona(p_id INTEGER, p_momento TIMESTAMPTZ, p_clase TEXT,
                                               p_esp INTEGER[], p_comp INTEGER[])
RETURNS JSONB LANGUAGE sql STABLE SET search_path = public AS $$
  WITH previas AS (
    SELECT count(*) AS n,
           count(*) FILTER (WHERE ia.clase_emergencia(e.tipo) = p_clase) AS n_clase,
           count(*) FILTER (WHERE ea.nombre IN ('FINALIZADA','CANCELADA')) AS cerradas,
           count(*) FILTER (WHERE ea.nombre = 'FINALIZADA') AS exitos
      FROM asignacion_personal ap
      JOIN asignacion a         ON a.id_asignacion = ap.id_asignacion
      JOIN emergencia e         ON e.id_emergencia = a.id_emergencia
      JOIN estado_asignacion ea ON ea.id_estado_asignacion = a.id_estado_asignacion
     WHERE ap.id_personal = p_id
       AND a.fecha_asignacion < p_momento - INTERVAL '24 hours')
  SELECT jsonb_build_object(
    'f_especialidad', CASE WHEN COALESCE(cardinality(p_esp), 0) = 0 THEN 1 ELSE
        round((SELECT count(*) FROM personal_especialidad pe
                WHERE pe.id_personal = p_id AND pe.id_especialidad = ANY (p_esp)
                  AND (pe.vigencia IS NULL OR pe.vigencia >= p_momento::date))::NUMERIC / cardinality(p_esp), 4) END,
    'f_competencia', round(CASE WHEN COALESCE(cardinality(p_comp), 0) = 0 THEN
        COALESCE((SELECT avg(ia.nivel_num(pc.nivel)) FROM personal_competencia pc WHERE pc.id_personal = p_id), 0)
      ELSE COALESCE((SELECT sum(ia.nivel_num(pc.nivel)) FROM personal_competencia pc
                      WHERE pc.id_personal = p_id AND pc.id_competencia = ANY (p_comp)), 0) / cardinality(p_comp) END, 4),
    'f_certificaciones', round(LEAST((SELECT count(*) FROM personal_capacitacion c
                      WHERE c.id_personal = p_id AND c.fecha_obtencion <= p_momento::date
                        AND (c.vencimiento IS NULL OR c.vencimiento >= p_momento::date)), 5) / 5.0, 4),
    'f_experiencia',      round(LEAST(pr.n, 20) / 20.0, 4),
    'f_experiencia_tipo', round(LEAST(pr.n_clase, 10) / 10.0, 4),
    'f_historial',        round((pr.exitos + 1.0) / (pr.cerradas + 2.0), 4),
    'f_carga',            round(LEAST(ia.horas_asignado(p_id, p_momento - INTERVAL '72 hours', p_momento), 72) / 72.0, 4))
  FROM previas pr;
$$;

-- Características de una solicitud de abastecimiento (todas en [0,1]).
CREATE OR REPLACE FUNCTION ia.features_solicitud(p_id INTEGER)
RETURNS JSONB LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT jsonb_build_object(
    'f_riesgo',     ia.riesgo_num(z.nivel_riesgo),
    'f_poblacion',  round(LEAST(ln((1 + COALESCE(z.poblacion_afectada, 0))::NUMERIC) / ln(300001.0), 1), 4),
    'f_severidad',  ia.severidad_num(e.nivel_severidad),
    'f_recursos_criticos', round(COALESCE((
        SELECT avg(CASE WHEN c.nombre IN ('Medicinas','Agua') THEN 1 ELSE 0 END)
          FROM detalle_solicitud ds
          JOIN recurso_suministro r ON r.id_recurso = ds.id_recurso
          JOIN categoria_recurso c  ON c.id_categoria = r.id_categoria
         WHERE ds.id_solicitud = s.id_solicitud), 0), 4),
    'f_volumen', round(LEAST(ln(1 + COALESCE((SELECT sum(ds.cantidad_solicitada) FROM detalle_solicitud ds
                                                WHERE ds.id_solicitud = s.id_solicitud), 0)) / ln(1 + 5000.0), 1), 4))
  FROM solicitud s
  JOIN zona z       ON z.id_zona = s.id_zona
  JOIN emergencia e ON e.id_emergencia = s.id_emergencia
  WHERE s.id_solicitud = p_id;
$$;

CREATE OR REPLACE FUNCTION ia.modelo_activo(p_nombre TEXT, OUT version INTEGER, OUT algoritmo TEXT, OUT coeficientes JSONB)
LANGUAGE sql STABLE AS $$
  SELECT m.version, m.algoritmo, m.coeficientes FROM ia.modelo m WHERE m.nombre = p_nombre AND m.activo;
$$;

-- Regresión logística binaria: devuelve el logit y la contribución de cada
-- característica (peso × valor estandarizado), que sirve para explicar.
CREATE OR REPLACE FUNCTION ia.puntuar_binario(m JSONB, x JSONB, OUT logit NUMERIC, OUT contribuciones JSONB)
LANGUAGE sql IMMUTABLE AS $$
  SELECT (m ->> 'intercepto')::NUMERIC + COALESCE(sum(c.v), 0),
         COALESCE(jsonb_object_agg(c.k, round(c.v, 4)), '{}'::jsonb)
    FROM (SELECT w.key AS k,
                 w.value::NUMERIC * ((x ->> w.key)::NUMERIC - COALESCE((m -> 'media' ->> w.key)::NUMERIC, 0))
                   / COALESCE(NULLIF((m -> 'desv' ->> w.key)::NUMERIC, 0), 1) AS v
            FROM jsonb_each_text(m -> 'pesos') w) c;
$$;

-- Regresión logística multinomial: devuelve la probabilidad de cada clase.
CREATE OR REPLACE FUNCTION ia.puntuar_multiclase(m JSONB, x JSONB)
RETURNS JSONB LANGUAGE sql IMMUTABLE AS $$
  WITH logits AS (
    SELECT cl.clase,
           (m -> 'intercepto' ->> cl.clase)::NUMERIC + COALESCE((
             SELECT sum(w.value::NUMERIC * ((x ->> w.key)::NUMERIC - COALESCE((m -> 'media' ->> w.key)::NUMERIC, 0))
                        / COALESCE(NULLIF((m -> 'desv' ->> w.key)::NUMERIC, 0), 1))
               FROM jsonb_each_text(m -> 'pesos' -> cl.clase) w), 0) AS z
      FROM jsonb_array_elements_text(m -> 'clases') cl(clase)),
  mx AS (SELECT max(z) AS zm FROM logits)
  SELECT jsonb_object_agg(l.clase, round(exp(l.z - mx.zm) / (SELECT sum(exp(l2.z - mx.zm)) FROM logits l2), 4))
    FROM logits l, mx;
$$;

-- Texto legible para explicar una contribución.
CREATE OR REPLACE FUNCTION ia.razon(k TEXT, v NUMERIC) RETURNS TEXT LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE k
    WHEN 'f_especialidad'     THEN CASE WHEN v > 0 THEN 'Tiene la especialidad requerida vigente' ELSE 'Le falta la especialidad requerida' END
    WHEN 'f_competencia'      THEN CASE WHEN v > 0 THEN 'Buen nivel en las competencias requeridas' ELSE 'Nivel bajo en las competencias requeridas' END
    WHEN 'f_certificaciones'  THEN CASE WHEN v > 0 THEN 'Certificaciones al día' ELSE 'Pocas certificaciones vigentes' END
    WHEN 'f_experiencia'      THEN CASE WHEN v > 0 THEN 'Amplia experiencia en intervenciones' ELSE 'Poca experiencia en intervenciones' END
    WHEN 'f_experiencia_tipo' THEN CASE WHEN v > 0 THEN 'Experiencia en emergencias similares' ELSE 'Sin experiencia en emergencias similares' END
    WHEN 'f_historial'        THEN CASE WHEN v > 0 THEN 'Buen historial de intervenciones' ELSE 'Historial de intervenciones irregular' END
    WHEN 'f_carga'            THEN CASE WHEN v > 0 THEN 'Descansado (poca carga reciente)' ELSE 'Carga de trabajo reciente alta' END
    ELSE k END;
$$;

-- Evaluación de elegibilidad (reglas obligatorias, RF-RH-13) para todo el personal.
CREATE OR REPLACE FUNCTION ia.evaluar_candidatos(p_esp INTEGER[], p_id_turno INTEGER, p_momento TIMESTAMPTZ DEFAULT now())
RETURNS TABLE (id_personal INTEGER, elegible BOOLEAN, motivo TEXT)
LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT p.id_personal, r.motivo IS NULL, COALESCE(r.motivo, 'Elegible')
    FROM personal p
    LEFT JOIN LATERAL (
      SELECT d.id_turno, ep.nombre AS estado
        FROM disponibilidad_personal d
        JOIN estado_personal ep ON ep.id_estado_personal = d.id_estado_personal
       WHERE d.id_personal = p.id_personal
         AND p_momento >= d.fecha_inicio AND (d.fecha_fin IS NULL OR p_momento < d.fecha_fin)
       LIMIT 1) disp ON true
    CROSS JOIN LATERAL (SELECT CASE
      WHEN NOT p.estado THEN 'Personal inactivo'
      WHEN disp.estado IS NULL THEN 'Sin disponibilidad registrada'
      WHEN disp.estado <> 'DISPONIBLE' THEN 'Estado actual: ' || initcap(lower(disp.estado))
      WHEN p_id_turno IS NOT NULL AND disp.id_turno <> p_id_turno THEN 'Turno distinto al requerido'
      WHEN EXISTS (SELECT 1 FROM asignacion_personal ap
                     JOIN asignacion a ON a.id_asignacion = ap.id_asignacion
                     JOIN estado_asignacion ea ON ea.id_estado_asignacion = a.id_estado_asignacion
                    WHERE ap.id_personal = p.id_personal AND ea.nombre IN ('REGISTRADA','APROBADA','EN CURSO'))
        THEN 'Ya está en una intervención activa'
      WHEN ia.horas_asignado(p.id_personal, p_momento - INTERVAL '24 hours', p_momento) > 12
        THEN 'Fatiga: más de 12 h de trabajo en las últimas 24 h'
      WHEN COALESCE(cardinality(p_esp), 0) > 0 AND (
             SELECT count(*) FROM personal_especialidad pe
              WHERE pe.id_personal = p.id_personal AND pe.id_especialidad = ANY (p_esp)
                AND (pe.vigencia IS NULL OR pe.vigencia >= p_momento::date)) < cardinality(p_esp)
        THEN 'No tiene la especialidad obligatoria vigente'
      END AS motivo) r;
$$;

-- Priorización de solicitudes (usada por la RPC y por pg_cron).
CREATE OR REPLACE FUNCTION ia.priorizar(p_ids INTEGER[] DEFAULT NULL)
RETURNS TABLE (id_solicitud INTEGER, zona TEXT, prioridad_anterior TEXT, prioridad_nueva TEXT,
               confianza NUMERIC, probabilidades JSONB, regla TEXT)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, ia AS $$
DECLARE
  v_mod RECORD;
  v_orden CONSTANT TEXT[] := ARRAY['BAJA','MEDIA','ALTA','CRITICA'];
BEGIN
  SELECT * INTO v_mod FROM ia.modelo_activo('prioridad_solicitud');
  RETURN QUERY
  WITH objetivo AS (
    SELECT s.id_solicitud, s.nivel_prioridad, s.fecha_solicitud, z.nombre AS zona,
           ia.puntuar_multiclase(v_mod.coeficientes, ia.features_solicitud(s.id_solicitud)) AS pr
      FROM solicitud s JOIN zona z ON z.id_zona = s.id_zona
     WHERE (p_ids IS NULL AND s.estado = 'PENDIENTE')
        OR (s.id_solicitud = ANY (p_ids) AND s.estado IN ('PENDIENTE','PRIORIZADA'))
     FOR UPDATE OF s),
  pred AS (
    SELECT o.*, best.clase, best.p
      FROM objetivo o
      CROSS JOIN LATERAL (SELECT key AS clase, value::NUMERIC AS p FROM jsonb_each_text(o.pr)
                           ORDER BY value::NUMERIC DESC LIMIT 1) best),
  final AS (
    SELECT p.*,
           CASE WHEN p.clase <> 'CRITICA' AND p.fecha_solicitud < now() - INTERVAL '4 hours'
                THEN v_orden[array_position(v_orden, p.clase) + 1] ELSE p.clase END AS nueva,
           CASE WHEN p.clase <> 'CRITICA' AND p.fecha_solicitud < now() - INTERVAL '4 hours'
                THEN 'Modelo + escalamiento por más de 4 h sin atención' ELSE 'Modelo' END AS regla
      FROM pred p),
  upd AS (
    UPDATE solicitud s SET nivel_prioridad = f.nueva, estado = 'PRIORIZADA'
      FROM final f WHERE s.id_solicitud = f.id_solicitud
    RETURNING s.id_solicitud)
  SELECT f.id_solicitud, f.zona::TEXT, f.nivel_prioridad::TEXT, f.nueva, round(f.p, 3), f.pr, f.regla
    FROM final f JOIN upd u ON u.id_solicitud = f.id_solicitud
   ORDER BY array_position(v_orden, f.nueva) DESC, f.p DESC;
END $$;

-- Conjuntos de entrenamiento (solo historial cerrado, sin fuga de información).
CREATE OR REPLACE VIEW ia.v_dataset_ranking AS
SELECT ap.id_asignacion_personal, a.fecha_asignacion, ap.id_personal,
       ia.features_persona(ap.id_personal, a.fecha_asignacion, ia.clase_emergencia(e.tipo),
                           pf.especialidades, pf.competencias) AS x,
       (ea.nombre = 'FINALIZADA') AS exito
  FROM asignacion_personal ap
  JOIN asignacion a         ON a.id_asignacion = ap.id_asignacion
  JOIN emergencia e         ON e.id_emergencia = a.id_emergencia
  JOIN estado_asignacion ea ON ea.id_estado_asignacion = a.id_estado_asignacion
  CROSS JOIN LATERAL ia.perfil_emergencia(e.tipo) pf
 WHERE ea.nombre IN ('FINALIZADA','CANCELADA');

CREATE OR REPLACE VIEW ia.v_dataset_prioridad AS
SELECT s.id_solicitud, s.fecha_solicitud, ia.features_solicitud(s.id_solicitud) AS x,
       s.nivel_prioridad AS prioridad
  FROM solicitud s
 WHERE s.estado IN ('APROBADA','ATENDIDA PARCIAL','ATENDIDA','RECHAZADA');

-- =============================================================================
-- 6. RPC PÚBLICAS (las consume el frontend con supabase.rpc)
-- =============================================================================

-- 6.1 RankingIA de personal idóneo (RF-RH-13, RF-RH-14, RNF-07, UC-RH-06).
CREATE OR REPLACE FUNCTION public.ia_ranking_candidatos(
  p_id_emergencia INTEGER, p_id_zona INTEGER,
  p_especialidades INTEGER[] DEFAULT NULL, p_competencias INTEGER[] DEFAULT NULL,
  p_id_turno INTEGER DEFAULT NULL, p_limite INTEGER DEFAULT 20)
RETURNS TABLE (posicion INTEGER, id_personal INTEGER, nombre_completo TEXT, tipo_personal TEXT,
               brigadas TEXT[], puntaje NUMERIC, razones TEXT[], contribuciones JSONB, modelo TEXT)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, ia AS $$
DECLARE
  v_tipo TEXT;
  v_esp  INTEGER[];
  v_comp INTEGER[];
  v_mod  RECORD;
  v_lbl  TEXT;
  v_salida JSONB := '[]';
BEGIN
  SELECT e.tipo INTO v_tipo FROM emergencia e WHERE e.id_emergencia = p_id_emergencia;
  IF v_tipo IS NULL THEN RAISE EXCEPTION 'Emergencia % no existe', p_id_emergencia; END IF;
  IF NOT EXISTS (SELECT 1 FROM zona z WHERE z.id_zona = p_id_zona) THEN
    RAISE EXCEPTION 'Zona % no existe', p_id_zona;
  END IF;
  SELECT pf.especialidades, pf.competencias INTO v_esp, v_comp FROM ia.perfil_emergencia(v_tipo) pf;
  v_esp  := COALESCE(p_especialidades, v_esp);
  v_comp := COALESCE(p_competencias, v_comp);
  SELECT * INTO v_mod FROM ia.modelo_activo('ranking_personal');
  v_lbl := 'ranking_personal v' || v_mod.version;

  FOR posicion, id_personal, nombre_completo, tipo_personal, brigadas, puntaje, razones, contribuciones, modelo IN
    WITH cand AS (
      SELECT ev.id_personal AS idp,
             ia.features_persona(ev.id_personal, now(), ia.clase_emergencia(v_tipo), v_esp, v_comp) AS x
        FROM ia.evaluar_candidatos(v_esp, p_id_turno) ev
       WHERE ev.elegible),
    sc AS (
      SELECT c.idp, pb.logit, pb.contribuciones AS ct
        FROM cand c CROSS JOIN LATERAL ia.puntuar_binario(v_mod.coeficientes, c.x) pb),
    top AS (
      SELECT row_number() OVER (ORDER BY sc.logit DESC, sc.idp)::INTEGER AS pos, sc.*
        FROM sc ORDER BY sc.logit DESC, sc.idp LIMIT GREATEST(p_limite, 1))
    SELECT t.pos, t.idp, (p.nombres || ' ' || p.apellidos)::TEXT, tp.nombre::TEXT,
           ARRAY(SELECT b.nombre::TEXT FROM brigada_miembro bm JOIN brigada b ON b.id_brigada = bm.id_brigada
                  WHERE bm.id_personal = t.idp AND b.estado <> 'INACTIVA' ORDER BY b.nombre),
           round(100 / (1 + exp(-t.logit)), 1),
           ARRAY(SELECT ia.razon(c.key, c.value::NUMERIC) FROM jsonb_each_text(t.ct) c
                  WHERE c.value::NUMERIC > 0.05 ORDER BY c.value::NUMERIC DESC LIMIT 3)
           || ARRAY(SELECT 'A considerar: ' || ia.razon(c.key, c.value::NUMERIC) FROM jsonb_each_text(t.ct) c
                     WHERE c.value::NUMERIC < -0.3 ORDER BY c.value::NUMERIC LIMIT 1),
           t.ct, v_lbl
      FROM top t
      JOIN personal p       ON p.id_personal = t.idp
      JOIN tipo_personal tp ON tp.id_tipo_personal = p.id_tipo_personal
     ORDER BY t.pos
  LOOP
    v_salida := v_salida || jsonb_build_object('id_personal', id_personal, 'puntaje', puntaje);
    RETURN NEXT;
  END LOOP;

  PERFORM ia.registrar('RANKING_PERSONAL', v_lbl,
    jsonb_build_object('id_emergencia', p_id_emergencia, 'id_zona', p_id_zona, 'especialidades', v_esp,
                       'competencias', v_comp, 'id_turno', p_id_turno, 'limite', p_limite),
    jsonb_build_object('candidatos', v_salida));
END $$;

-- 6.2 Resumen de elegibilidad: cuántos quedan fuera y por qué (curso alterno UC-RH-06).
CREATE OR REPLACE FUNCTION public.ia_elegibilidad(
  p_id_emergencia INTEGER, p_especialidades INTEGER[] DEFAULT NULL, p_id_turno INTEGER DEFAULT NULL)
RETURNS TABLE (motivo TEXT, cantidad INTEGER)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, ia AS $$
  SELECT ev.motivo, count(*)::INTEGER
    FROM emergencia e
    CROSS JOIN LATERAL ia.perfil_emergencia(e.tipo) pf
    CROSS JOIN LATERAL ia.evaluar_candidatos(COALESCE(p_especialidades, pf.especialidades), p_id_turno) ev
   WHERE e.id_emergencia = p_id_emergencia
   GROUP BY ev.motivo
   ORDER BY count(*) DESC;
$$;

-- 6.3 Perfil sugerido para una emergencia (para precargar el formulario).
CREATE OR REPLACE FUNCTION public.ia_perfil_emergencia(p_id_emergencia INTEGER)
RETURNS TABLE (especialidades INTEGER[], competencias INTEGER[])
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, ia AS $$
  SELECT pf.especialidades, pf.competencias
    FROM emergencia e CROSS JOIN LATERAL ia.perfil_emergencia(e.tipo) pf
   WHERE e.id_emergencia = p_id_emergencia;
$$;

-- 6.4 Priorización de solicitudes (RF-LG-07, RNF-08). Sin parámetros procesa
--     todas las PENDIENTE; con p_ids recalcula solo esas.
CREATE OR REPLACE FUNCTION public.ia_priorizar_solicitudes(p_ids INTEGER[] DEFAULT NULL)
RETURNS TABLE (id_solicitud INTEGER, zona TEXT, prioridad_anterior TEXT, prioridad_nueva TEXT,
               confianza NUMERIC, probabilidades JSONB, regla TEXT)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, ia AS $$
DECLARE
  v_salida JSONB := '[]';
  v_ver INTEGER;
BEGIN
  SELECT m.version INTO v_ver FROM ia.modelo_activo('prioridad_solicitud') m;
  FOR id_solicitud, zona, prioridad_anterior, prioridad_nueva, confianza, probabilidades, regla IN
    SELECT * FROM ia.priorizar(p_ids)
  LOOP
    v_salida := v_salida || jsonb_build_object('id_solicitud', id_solicitud, 'prioridad', prioridad_nueva,
                                               'confianza', confianza, 'regla', regla);
    RETURN NEXT;
  END LOOP;
  IF jsonb_array_length(v_salida) > 0 THEN
    PERFORM ia.registrar('PRIORIZACION_SOLICITUDES', 'prioridad_solicitud v' || v_ver,
                         jsonb_build_object('ids', p_ids), jsonb_build_object('resultados', v_salida));
  END IF;
END $$;

-- 6.5 Pronóstico de agotamiento de stock: consumo diario con suavizado
--     exponencial (vida media ~7 días) sobre las entregas de los últimos 30 días.
CREATE OR REPLACE FUNCTION public.ia_pronostico_stock()
RETURNS TABLE (id_recurso INTEGER, recurso TEXT, categoria TEXT, unidad_medida TEXT, almacen TEXT,
               stock_actual NUMERIC, stock_minimo NUMERIC, consumo_diario NUMERIC,
               dias_para_agotar NUMERIC, fecha_agotamiento DATE, nivel TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  WITH consumo AS (
    SELECT dd.id_recurso,
           (sum(dd.cantidad_entregada * exp(-extract(epoch FROM now() - d.fecha_entrega_real) / 86400 / 10))
             / (SELECT sum(exp(-g / 10.0)) FROM generate_series(0, 29) g))::NUMERIC AS diario
      FROM detalle_distribucion dd
      JOIN distribucion d ON d.id_distribucion = dd.id_distribucion
     WHERE d.estado = 'ENTREGADA' AND d.fecha_entrega_real >= now() - INTERVAL '30 days'
     GROUP BY dd.id_recurso)
  SELECT r.id_recurso, r.nombre::TEXT, c.nombre::TEXT, r.unidad_medida::TEXT, r.almacen_ubicacion::TEXT,
         r.stock_actual, r.stock_minimo, round(COALESCE(co.diario, 0), 2),
         CASE WHEN COALESCE(co.diario, 0) > 0 THEN round(r.stock_actual / co.diario, 1) END,
         CASE WHEN COALESCE(co.diario, 0) > 0 THEN (now() + make_interval(days => floor(r.stock_actual / co.diario)::INT))::date END,
         CASE WHEN COALESCE(co.diario, 0) = 0 THEN 'SIN CONSUMO'
              WHEN r.stock_actual / co.diario < 3 THEN 'CRITICO'
              WHEN r.stock_actual / co.diario < 7 THEN 'ALERTA'
              ELSE 'NORMAL' END
    FROM recurso_suministro r
    JOIN categoria_recurso c ON c.id_categoria = r.id_categoria
    LEFT JOIN consumo co     ON co.id_recurso = r.id_recurso
   WHERE r.estado <> 'INACTIVO'
   ORDER BY CASE WHEN COALESCE(co.diario, 0) > 0 THEN r.stock_actual / co.diario END NULLS LAST;
$$;

-- 6.6 Modelos activos y sus métricas (para mostrarlos en la interfaz).
CREATE OR REPLACE FUNCTION public.ia_modelos()
RETURNS TABLE (nombre TEXT, version INTEGER, algoritmo TEXT, metricas JSONB, fecha TIMESTAMPTZ)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ia AS $$
  SELECT m.nombre, m.version, m.algoritmo, m.metricas, m.fecha FROM ia.modelo m WHERE m.activo ORDER BY m.nombre;
$$;

-- =============================================================================
-- 7. PERMISOS DE EJECUCIÓN DE LAS RPC
-- =============================================================================
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA ia FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.ia_ranking_candidatos(INTEGER, INTEGER, INTEGER[], INTEGER[], INTEGER, INTEGER),
                           public.ia_elegibilidad(INTEGER, INTEGER[], INTEGER),
                           public.ia_perfil_emergencia(INTEGER),
                           public.ia_priorizar_solicitudes(INTEGER[]),
                           public.ia_pronostico_stock(),
                           public.ia_modelos() FROM PUBLIC;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE EXECUTE ON FUNCTION public.ia_ranking_candidatos(INTEGER, INTEGER, INTEGER[], INTEGER[], INTEGER, INTEGER),
                               public.ia_elegibilidad(INTEGER, INTEGER[], INTEGER),
                               public.ia_perfil_emergencia(INTEGER),
                               public.ia_priorizar_solicitudes(INTEGER[]),
                               public.ia_pronostico_stock(),
                               public.ia_modelos() FROM anon, authenticated;
  END IF;
END $$;

GRANT EXECUTE ON FUNCTION public.ia_ranking_candidatos(INTEGER, INTEGER, INTEGER[], INTEGER[], INTEGER, INTEGER),
                          public.ia_elegibilidad(INTEGER, INTEGER[], INTEGER),
                          public.ia_perfil_emergencia(INTEGER)
  TO grp_dev_dba, grp_grupo_h, app_coord_rrhh;
GRANT EXECUTE ON FUNCTION public.ia_priorizar_solicitudes(INTEGER[])
  TO grp_dev_dba, app_coord_logistico, app_comandante_coer, app_motor_ia;
GRANT EXECUTE ON FUNCTION public.ia_pronostico_stock()
  TO grp_dev_dba, grp_jefe_proyecto, app_coord_logistico, app_enc_almacen, app_comandante_coer, app_motor_ia;
GRANT EXECUTE ON FUNCTION public.ia_modelos()
  TO grp_dev_dba, grp_arquitecto, grp_analista, grp_jefe_proyecto, grp_grupo_h, app_coord_logistico,
     app_enc_almacen, app_oper_zona, app_brigadista, app_comandante_coer, app_motor_ia, app_coord_rrhh;

COMMIT;

-- =============================================================================
-- 8. OPCIONAL: priorización automática cada 5 minutos (Motor IA en segundo plano)
--    Requiere activar la extensión pg_cron en Supabase:
--    Database → Extensions → pg_cron. Luego ejecutar:
-- =============================================================================
-- SELECT cron.schedule('ia-priorizar-pendientes', '*/5 * * * *', $$SELECT count(*) FROM ia.priorizar()$$);
