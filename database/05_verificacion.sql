-- =============================================================================
--  SIGDN – Verificación (ejecutar al final; solo lectura)
-- =============================================================================

-- 1. Estructura: el modelo de negocio no cambia (esperado: 27 tablas, 30 FK)
SELECT
  (SELECT count(*) FROM information_schema.tables
    WHERE table_schema = 'public' AND table_type = 'BASE TABLE')                       AS tablas_negocio,
  (SELECT count(*) FROM information_schema.table_constraints
    WHERE table_schema = 'public' AND constraint_type = 'FOREIGN KEY')                 AS llaves_foraneas,
  (SELECT count(*) FROM pg_roles WHERE rolname LIKE 'grp\_%' OR rolname LIKE 'app\_%') AS roles,
  (SELECT count(*) FROM pg_policies WHERE schemaname = 'public')                       AS politicas_rls,
  (SELECT count(*) FROM ia.modelo WHERE activo)                                        AS modelos_activos;

-- 2. Volumen de datos por tabla
SELECT relname AS tabla, n_live_tup AS filas
  FROM pg_stat_user_tables WHERE schemaname IN ('public','auditoria','ia')
 ORDER BY schemaname, relname;

-- 3. Modelos activos y métricas
SELECT nombre, version, algoritmo, metricas FROM ia.modelo WHERE activo;

-- 4. Motor IA: elegibilidad y ranking para la emergencia en curso más reciente
SELECT * FROM ia_elegibilidad((SELECT max(id_emergencia) FROM emergencia));
SELECT posicion, nombre_completo, tipo_personal, puntaje, razones
  FROM ia_ranking_candidatos(
         (SELECT max(id_emergencia) FROM emergencia),
         (SELECT min(id_zona) FROM asignacion WHERE id_emergencia = (SELECT max(id_emergencia) FROM emergencia)),
         NULL, NULL, NULL, 5);

-- 5. Pronóstico de stock (los 5 más urgentes)
SELECT recurso, stock_actual, consumo_diario, dias_para_agotar, nivel FROM ia_pronostico_stock() LIMIT 5;

-- 6. Paneles
SELECT (SELECT count(*) FROM v_alertas_stock)        AS alertas_stock,
       (SELECT count(*) FROM v_alertas_caducidad)    AS alertas_caducidad,
       (SELECT count(*) FROM v_solicitudes_criticas) AS solicitudes_criticas,
       (SELECT count(*) FROM solicitud WHERE estado = 'PENDIENTE') AS pendientes_de_priorizar;
