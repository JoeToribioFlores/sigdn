-- =============================================================================
--  SIGDN – Roles de los usuarios de demostración
--
--  Paso previo (una vez): en Supabase → Authentication → Users → Add user →
--  Create new user, crear estos 6 usuarios con "Auto Confirm User" marcado:
--     comandante@sigdn.test   logistica@sigdn.test   almacen@sigdn.test
--     operador@sigdn.test     brigadista@sigdn.test  rrhh@sigdn.test
--  Luego ejecutar este script. Si un usuario ya había iniciado sesión, debe
--  cerrarla y volver a ingresar para recibir su rol.
-- =============================================================================
BEGIN;

UPDATE auth.users u
   SET raw_app_meta_data = COALESCE(u.raw_app_meta_data, '{}'::jsonb) || r.meta
  FROM (VALUES
    ('comandante@sigdn.test', jsonb_build_object('rol', 'app_comandante_coer')),
    ('logistica@sigdn.test',  jsonb_build_object('rol', 'app_coord_logistico')),
    ('almacen@sigdn.test',    jsonb_build_object('rol', 'app_enc_almacen')),
    -- Operador de Pacasmayo (zona con emergencia activa).
    ('operador@sigdn.test',   jsonb_build_object('rol', 'app_oper_zona',
                                'id_zona', (SELECT id_zona FROM public.zona WHERE nombre = 'Pacasmayo'))),
    -- Brigadista de la brigada con más distribuciones en tránsito.
    ('brigadista@sigdn.test', jsonb_build_object('rol', 'app_brigadista',
                                'id_brigada', (SELECT a.id_brigada FROM public.distribucion d
                                                 JOIN public.asignacion a ON a.id_asignacion = d.id_asignacion
                                                WHERE d.estado = 'EN TRANSITO'
                                                GROUP BY a.id_brigada ORDER BY count(*) DESC, a.id_brigada LIMIT 1))),
    ('rrhh@sigdn.test',       jsonb_build_object('rol', 'app_coord_rrhh'))
  ) AS r(email, meta)
 WHERE u.email = r.email;

COMMIT;

-- Verificación: deben aparecer los 6 usuarios con su rol.
SELECT email, raw_app_meta_data ->> 'rol' AS rol,
       raw_app_meta_data ->> 'id_zona' AS id_zona, raw_app_meta_data ->> 'id_brigada' AS id_brigada
  FROM auth.users WHERE email LIKE '%@sigdn.test' ORDER BY email;
