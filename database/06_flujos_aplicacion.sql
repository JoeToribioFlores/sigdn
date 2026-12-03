-- =============================================================================
--  SIGDN – Flujos de la aplicación web (ejecutar DESPUÉS de 01 a 05)
--
--  No modifica ninguna tabla de negocio (siguen 27 tablas y 30 FK). Agrega:
--    1. RPC de Logística: resolver solicitud (Comandante) y consultar las
--       asignaciones de RR.HH. compatibles con una solicitud (RF-INT-03).
--    2. Trigger de entrega: al confirmar una distribución se descuenta el
--       stock y se actualiza el estado de la solicitud (RF-LG-09, UC-LG-04).
--    3. Lectura del detalle de la solicitud para el brigadista (su brigada).
--    4. RPC de RR.HH.: cambiar estado de disponibilidad, crear asignación a
--       partir del ranking IA y actualizar su estado (RF-RH-10/11/15/16/17).
-- =============================================================================
BEGIN;

-- =============================================================================
-- 1. LOGÍSTICA
-- =============================================================================

-- 1.1 Decisión del Comandante COER sobre una solicitud (aprobación humana, RNF-30).
--     Al aprobar, asigna a cada línea la cantidad disponible en almacén.
CREATE OR REPLACE FUNCTION public.logistica_resolver_solicitud(
  p_id_solicitud INTEGER, p_aprobar BOOLEAN, p_prioridad TEXT DEFAULT NULL)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_estado TEXT;
BEGIN
  SELECT s.estado INTO v_estado FROM solicitud s WHERE s.id_solicitud = p_id_solicitud FOR UPDATE;
  IF v_estado IS NULL THEN
    RAISE EXCEPTION 'La solicitud % no existe', p_id_solicitud;
  END IF;
  IF v_estado NOT IN ('PENDIENTE','PRIORIZADA') THEN
    RAISE EXCEPTION 'La solicitud ya fue resuelta (estado %)', v_estado;
  END IF;
  IF p_aprobar THEN
    UPDATE solicitud SET estado = 'APROBADA', nivel_prioridad = COALESCE(p_prioridad, nivel_prioridad)
     WHERE id_solicitud = p_id_solicitud;
    UPDATE detalle_solicitud ds
       SET cantidad_asignada = LEAST(ds.cantidad_solicitada, GREATEST(r.stock_actual, 0))
      FROM recurso_suministro r
     WHERE r.id_recurso = ds.id_recurso AND ds.id_solicitud = p_id_solicitud;
    RETURN 'APROBADA';
  END IF;
  UPDATE solicitud SET estado = 'RECHAZADA' WHERE id_solicitud = p_id_solicitud;
  UPDATE detalle_solicitud SET cantidad_asignada = 0 WHERE id_solicitud = p_id_solicitud;
  RETURN 'RECHAZADA';
END $$;

-- 1.2 Asignaciones de RR.HH. que pueden atender una solicitud: misma
--     emergencia y zona (RN-17) y estado activo. Logística no lee la tabla
--     asignacion (RNF-19); recibe solo estas columnas.
CREATE OR REPLACE FUNCTION public.logistica_asignaciones_para_solicitud(p_id_solicitud INTEGER)
RETURNS TABLE (id_asignacion INTEGER, brigada TEXT, estado TEXT, integrantes INTEGER, fecha_asignacion TIMESTAMPTZ)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT a.id_asignacion, b.nombre::TEXT, ea.nombre::TEXT,
         (SELECT count(*) FROM asignacion_personal ap WHERE ap.id_asignacion = a.id_asignacion)::INTEGER,
         a.fecha_asignacion
    FROM solicitud s
    JOIN asignacion a         ON a.id_emergencia = s.id_emergencia AND a.id_zona = s.id_zona
    JOIN brigada b            ON b.id_brigada = a.id_brigada
    JOIN estado_asignacion ea ON ea.id_estado_asignacion = a.id_estado_asignacion
   WHERE s.id_solicitud = p_id_solicitud
     AND ea.nombre IN ('REGISTRADA','APROBADA','EN CURSO')
   ORDER BY a.fecha_asignacion DESC;
$$;

-- 1.3 Al pasar una distribución a ENTREGADA: descontar stock y cerrar la solicitud.
CREATE OR REPLACE FUNCTION fn_distribucion_entregada()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_completa BOOLEAN;
BEGIN
  UPDATE recurso_suministro r
     SET stock_actual = GREATEST(r.stock_actual - t.cant, 0)
    FROM (SELECT dd.id_recurso, sum(dd.cantidad_entregada) AS cant
            FROM detalle_distribucion dd WHERE dd.id_distribucion = NEW.id_distribucion
           GROUP BY dd.id_recurso) t
   WHERE r.id_recurso = t.id_recurso;

  SELECT bool_and(COALESCE(e.cant, 0) >= COALESCE(ds.cantidad_asignada, ds.cantidad_solicitada))
    INTO v_completa
    FROM detalle_solicitud ds
    LEFT JOIN (SELECT dd.id_recurso, sum(dd.cantidad_entregada) AS cant
                 FROM detalle_distribucion dd
                 JOIN distribucion d ON d.id_distribucion = dd.id_distribucion
                WHERE d.id_solicitud = NEW.id_solicitud
                  AND (d.estado = 'ENTREGADA' OR d.id_distribucion = NEW.id_distribucion)
                GROUP BY dd.id_recurso) e ON e.id_recurso = ds.id_recurso
   WHERE ds.id_solicitud = NEW.id_solicitud;

  UPDATE solicitud SET estado = CASE WHEN v_completa THEN 'ATENDIDA' ELSE 'ATENDIDA PARCIAL' END
   WHERE id_solicitud = NEW.id_solicitud AND estado IN ('APROBADA','ATENDIDA PARCIAL');
  RETURN NEW;
END $$;

CREATE TRIGGER trg_distribucion_entregada
  AFTER UPDATE OF estado ON distribucion
  FOR EACH ROW
  WHEN (NEW.estado = 'ENTREGADA' AND OLD.estado IS DISTINCT FROM 'ENTREGADA')
  EXECUTE FUNCTION fn_distribucion_entregada();

-- 1.4 El brigadista necesita ver qué recursos y cantidades debe entregar.
GRANT SELECT ON detalle_solicitud TO app_brigadista;
CREATE POLICY p_a_brigadista_sel ON detalle_solicitud FOR SELECT TO app_brigadista
  USING (id_solicitud IN (SELECT d.id_solicitud FROM distribucion d
                           WHERE d.id_asignacion IN (SELECT seguridad.asignaciones_de_mi_brigada())));

-- =============================================================================
-- 2. RR.HH. (SECURITY INVOKER: se aplican los permisos y la RLS del usuario)
-- =============================================================================

-- 2.1 Cambia el estado de disponibilidad de una persona desde ahora:
--     cierra el intervalo vigente y abre uno nuevo (sin solapamiento).
CREATE OR REPLACE FUNCTION public.rrhh_cambiar_estado(
  p_id_personal INTEGER, p_estado TEXT, p_id_turno INTEGER DEFAULT NULL, p_hasta TIMESTAMPTZ DEFAULT NULL)
RETURNS INTEGER
LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_ahora  TIMESTAMPTZ := now();
  v_estado INTEGER;
  v_turno  INTEGER;
  v_hasta  TIMESTAMPTZ;
  v_id     INTEGER;
BEGIN
  SELECT id_estado_personal INTO v_estado FROM estado_personal WHERE nombre = p_estado;
  IF v_estado IS NULL THEN RAISE EXCEPTION 'Estado % no válido', p_estado; END IF;
  IF p_hasta IS NOT NULL AND p_hasta <= v_ahora THEN RAISE EXCEPTION 'La fecha de fin debe ser futura'; END IF;

  SELECT d.id_turno INTO v_turno FROM disponibilidad_personal d
   WHERE d.id_personal = p_id_personal AND d.fecha_inicio <= v_ahora
     AND (d.fecha_fin IS NULL OR d.fecha_fin > v_ahora)
   LIMIT 1;
  v_turno := COALESCE(p_id_turno, v_turno,
    (SELECT id_turno FROM turno WHERE nombre = CASE WHEN extract(hour FROM v_ahora AT TIME ZONE 'America/Lima') BETWEEN 7 AND 18
                                                    THEN 'Día' ELSE 'Noche' END));

  UPDATE disponibilidad_personal SET fecha_fin = v_ahora
   WHERE id_personal = p_id_personal AND fecha_inicio < v_ahora
     AND (fecha_fin IS NULL OR fecha_fin > v_ahora);

  v_hasta := COALESCE(p_hasta, (SELECT min(d.fecha_inicio) FROM disponibilidad_personal d
                                 WHERE d.id_personal = p_id_personal AND d.fecha_inicio > v_ahora));
  INSERT INTO disponibilidad_personal (id_personal, id_turno, id_estado_personal, fecha_inicio, fecha_fin)
  VALUES (p_id_personal, v_turno, v_estado, v_ahora, v_hasta)
  RETURNING id_disponibilidad INTO v_id;
  RETURN v_id;
END $$;

-- 2.2 Crea una asignación aprobada con el personal elegido del ranking IA
--     (UC-RH-07). Verifica que cada persona siga disponible.
CREATE OR REPLACE FUNCTION public.rrhh_crear_asignacion(
  p_id_emergencia INTEGER, p_id_zona INTEGER, p_id_brigada INTEGER, p_prioridad TEXT, p_personal INTEGER[])
RETURNS INTEGER
LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_id   INTEGER;
  v_p    INTEGER;
  v_i    INTEGER := 0;
  v_nom  TEXT;
BEGIN
  IF COALESCE(cardinality(p_personal), 0) = 0 THEN RAISE EXCEPTION 'Seleccione al menos una persona'; END IF;
  FOREACH v_p IN ARRAY p_personal LOOP
    IF NOT EXISTS (SELECT 1 FROM disponibilidad_personal d
                     JOIN estado_personal ep ON ep.id_estado_personal = d.id_estado_personal
                    WHERE d.id_personal = v_p AND ep.nombre = 'DISPONIBLE'
                      AND d.fecha_inicio <= now() AND (d.fecha_fin IS NULL OR d.fecha_fin > now())) THEN
      SELECT nombres || ' ' || apellidos INTO v_nom FROM personal WHERE id_personal = v_p;
      RAISE EXCEPTION '% ya no está disponible', COALESCE(v_nom, 'La persona ' || v_p);
    END IF;
  END LOOP;

  INSERT INTO asignacion (id_emergencia, id_zona, id_brigada, id_estado_asignacion, prioridad)
  VALUES (p_id_emergencia, p_id_zona, p_id_brigada,
          (SELECT id_estado_asignacion FROM estado_asignacion WHERE nombre = 'APROBADA'), p_prioridad)
  RETURNING id_asignacion INTO v_id;

  FOREACH v_p IN ARRAY p_personal LOOP
    v_i := v_i + 1;
    INSERT INTO asignacion_personal (id_asignacion, id_personal, rol_intervencion)
    VALUES (v_id, v_p, CASE WHEN v_i = 1 THEN 'Jefe de grupo' ELSE 'Integrante' END);
    PERFORM public.rrhh_cambiar_estado(v_p, 'ASIGNADO');
  END LOOP;

  INSERT INTO seguimiento_asignacion (id_asignacion, estado_actual) VALUES (v_id, 'APROBADA');
  UPDATE brigada SET estado = 'DESPLEGADA' WHERE id_brigada = p_id_brigada AND estado = 'ACTIVA';
  RETURN v_id;
END $$;

-- 2.3 Cambia el estado de una asignación. Al cerrarla, el personal pasa a
--     DESCANSO 8 h (control de fatiga, ISO 45001) y luego a DISPONIBLE.
CREATE OR REPLACE FUNCTION public.rrhh_actualizar_asignacion(p_id_asignacion INTEGER, p_estado TEXT)
RETURNS TEXT
LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_actual  TEXT;
  v_brigada INTEGER;
  v_p       INTEGER;
  v_desc    INTEGER;
BEGIN
  SELECT ea.nombre, a.id_brigada INTO v_actual, v_brigada
    FROM asignacion a JOIN estado_asignacion ea ON ea.id_estado_asignacion = a.id_estado_asignacion
   WHERE a.id_asignacion = p_id_asignacion FOR UPDATE OF a;
  IF v_actual IS NULL THEN RAISE EXCEPTION 'La asignación % no existe', p_id_asignacion; END IF;
  IF NOT ((v_actual = 'REGISTRADA' AND p_estado IN ('APROBADA','CANCELADA'))
       OR (v_actual = 'APROBADA'   AND p_estado IN ('EN CURSO','CANCELADA'))
       OR (v_actual = 'EN CURSO'   AND p_estado IN ('FINALIZADA','CANCELADA'))) THEN
    RAISE EXCEPTION 'No se puede pasar de % a %', v_actual, p_estado;
  END IF;

  UPDATE asignacion SET id_estado_asignacion = (SELECT id_estado_asignacion FROM estado_asignacion WHERE nombre = p_estado)
   WHERE id_asignacion = p_id_asignacion;
  INSERT INTO seguimiento_asignacion (id_asignacion, estado_actual) VALUES (p_id_asignacion, p_estado);

  IF p_estado IN ('FINALIZADA','CANCELADA') THEN
    SELECT id_estado_personal INTO v_desc FROM estado_personal WHERE nombre = 'DISPONIBLE';
    FOR v_p IN SELECT ap.id_personal FROM asignacion_personal ap WHERE ap.id_asignacion = p_id_asignacion LOOP
      IF EXISTS (SELECT 1 FROM disponibilidad_personal d
                   JOIN estado_personal ep ON ep.id_estado_personal = d.id_estado_personal
                  WHERE d.id_personal = v_p AND ep.nombre = 'ASIGNADO'
                    AND d.fecha_inicio <= now() AND (d.fecha_fin IS NULL OR d.fecha_fin > now())) THEN
        PERFORM public.rrhh_cambiar_estado(v_p, 'DESCANSO', NULL, now() + INTERVAL '8 hours');
        INSERT INTO disponibilidad_personal (id_personal, id_turno, id_estado_personal, fecha_inicio, fecha_fin)
        SELECT v_p, d.id_turno, v_desc, now() + INTERVAL '8 hours', NULL
          FROM disponibilidad_personal d
         WHERE d.id_personal = v_p AND d.fecha_inicio = now()
         LIMIT 1;
      END IF;
    END LOOP;
    IF NOT EXISTS (SELECT 1 FROM asignacion a JOIN estado_asignacion ea ON ea.id_estado_asignacion = a.id_estado_asignacion
                    WHERE a.id_brigada = v_brigada AND ea.nombre IN ('REGISTRADA','APROBADA','EN CURSO')) THEN
      UPDATE brigada SET estado = 'ACTIVA' WHERE id_brigada = v_brigada AND estado = 'DESPLEGADA';
    END IF;
  END IF;
  RETURN p_estado;
END $$;

-- =============================================================================
-- 3. PERMISOS DE EJECUCIÓN
-- =============================================================================
DO $$
DECLARE f TEXT;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.logistica_resolver_solicitud(INTEGER, BOOLEAN, TEXT)',
    'public.logistica_asignaciones_para_solicitud(INTEGER)',
    'public.rrhh_cambiar_estado(INTEGER, TEXT, INTEGER, TIMESTAMPTZ)',
    'public.rrhh_crear_asignacion(INTEGER, INTEGER, INTEGER, TEXT, INTEGER[])',
    'public.rrhh_actualizar_asignacion(INTEGER, TEXT)'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION ' || f || ' FROM PUBLIC';
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
      EXECUTE 'REVOKE EXECUTE ON FUNCTION ' || f || ' FROM anon, authenticated';
    END IF;
  END LOOP;
END $$;
REVOKE EXECUTE ON FUNCTION fn_distribucion_entregada() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.logistica_resolver_solicitud(INTEGER, BOOLEAN, TEXT) TO grp_dev_dba, app_comandante_coer;
GRANT EXECUTE ON FUNCTION public.logistica_asignaciones_para_solicitud(INTEGER) TO grp_dev_dba, app_coord_logistico, app_comandante_coer;
GRANT EXECUTE ON FUNCTION public.rrhh_cambiar_estado(INTEGER, TEXT, INTEGER, TIMESTAMPTZ),
                          public.rrhh_crear_asignacion(INTEGER, INTEGER, INTEGER, TEXT, INTEGER[]),
                          public.rrhh_actualizar_asignacion(INTEGER, TEXT)
  TO grp_dev_dba, grp_grupo_h, app_coord_rrhh;

COMMIT;
