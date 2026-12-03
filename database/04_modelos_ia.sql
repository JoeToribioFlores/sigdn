-- =============================================================================
--  SIGDN – Modelos entrenados del Motor IA (generado por ia/entrenar_modelos.py)
--  Ejecutar después de las 3 partes de 03_poblacion. Activa la nueva versión de cada modelo;
--  las anteriores quedan guardadas en ia.modelo (trazabilidad, RNF-30).
-- =============================================================================
BEGIN;

UPDATE ia.modelo SET activo = FALSE WHERE nombre = 'ranking_personal';
INSERT INTO ia.modelo (nombre, version, algoritmo, caracteristicas, coeficientes, metricas, activo)
SELECT 'ranking_personal', COALESCE(max(version), 0) + 1, 'Regresión logística (scikit-learn)', ARRAY['f_especialidad', 'f_competencia', 'f_certificaciones', 'f_experiencia', 'f_experiencia_tipo', 'f_historial', 'f_carga'],
       '{"intercepto": 1.208698, "pesos": {"f_especialidad": 0.738634, "f_competencia": 0.067066, "f_certificaciones": 0.014163, "f_experiencia": -0.069475, "f_experiencia_tipo": 0.597331, "f_historial": 0.140569, "f_carga": -0.081848}, "media": {"f_especialidad": 0.602805, "f_competencia": 0.431215, "f_certificaciones": 0.281886, "f_experiencia": 0.365876, "f_experiencia_tipo": 0.262489, "f_historial": 0.646974, "f_carga": 0.030613}, "desv": {"f_especialidad": 0.489317, "f_competencia": 0.231658, "f_certificaciones": 0.248619, "f_experiencia": 0.277808, "f_experiencia_tipo": 0.282819, "f_historial": 0.177825, "f_carga": 0.066079}}'::jsonb,
       '{"registros_entrenamiento": 2680, "registros_prueba": 671, "auc": 0.748, "exactitud": 0.735, "auc_linea_base": 0.727, "validacion": "temporal 80/20 (se prueba con las intervenciones más recientes)"}'::jsonb, TRUE
  FROM ia.modelo WHERE nombre = 'ranking_personal';

UPDATE ia.modelo SET activo = FALSE WHERE nombre = 'prioridad_solicitud';
INSERT INTO ia.modelo (nombre, version, algoritmo, caracteristicas, coeficientes, metricas, activo)
SELECT 'prioridad_solicitud', COALESCE(max(version), 0) + 1, 'Regresión logística multinomial (scikit-learn)', ARRAY['f_riesgo', 'f_poblacion', 'f_severidad', 'f_recursos_criticos', 'f_volumen'],
       '{"clases": ["BAJA", "MEDIA", "ALTA", "CRITICA"], "intercepto": {"BAJA": -1.111817, "MEDIA": 1.581619, "ALTA": 1.2316, "CRITICA": -1.701403}, "pesos": {"BAJA": {"f_riesgo": -2.647356, "f_poblacion": -0.508185, "f_severidad": -1.188362, "f_recursos_criticos": -2.755469, "f_volumen": -0.641698}, "MEDIA": {"f_riesgo": -0.683884, "f_poblacion": -0.251853, "f_severidad": -0.346049, "f_recursos_criticos": -0.783453, "f_volumen": -0.141355}, "ALTA": {"f_riesgo": 0.848826, "f_poblacion": 0.233624, "f_severidad": 0.32903, "f_recursos_criticos": 0.910972, "f_volumen": 0.185257}, "CRITICA": {"f_riesgo": 2.482414, "f_poblacion": 0.526414, "f_severidad": 1.205382, "f_recursos_criticos": 2.627951, "f_volumen": 0.597796}}, "media": {"f_riesgo": 0.654497, "f_poblacion": 0.842404, "f_severidad": 0.650401, "f_recursos_criticos": 0.397966, "f_volumen": 0.642162}, "desv": {"f_riesgo": 0.150155, "f_poblacion": 0.070478, "f_severidad": 0.097645, "f_recursos_criticos": 0.35724, "f_volumen": 0.172405}}'::jsonb,
       '{"registros_entrenamiento": 898, "registros_prueba": 225, "exactitud": 0.644, "f1_macro": 0.641, "exactitud_linea_base": 0.364, "validacion": "temporal 80/20 (se prueba con las solicitudes más recientes)"}'::jsonb, TRUE
  FROM ia.modelo WHERE nombre = 'prioridad_solicitud';

COMMIT;
