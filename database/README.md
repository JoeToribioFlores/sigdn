# Base de datos SIGDN (Supabase / PostgreSQL 15+)

## Archivos (ejecutar en este orden, sobre un proyecto nuevo)

| Archivo | Contenido |
|---|---|
| `01_esquema_v1.1.sql` | Esquema del documento: 27 tablas, 30 FK, triggers, bitácora, vistas, 12 roles, RLS y catálogos semilla. Sin cambios. |
| `02_extension_v1.2.sql` | Rol `app_coord_rrhh`, permisos del brigadista para confirmar entregas, Motor IA (esquema `ia`) y RPC públicas. No modifica ninguna tabla de negocio. |
| `03_poblacion_parte1.sql` a `03_poblacion_parte3.sql` | Datos sintéticos de La Libertad: 300 personas, 30 brigadas, 22 zonas, 10 emergencias, ~18 meses de historial. Divididos en 3 partes de ~400 KB para que entren en el SQL Editor. |
| `04_modelos_ia.sql` | Coeficientes de los modelos entrenados (lo genera `ia/entrenar_modelos.py`). |
| `05_verificacion.sql` | Consultas de comprobación (solo lectura). |
| `06_flujos_aplicacion.sql` | Funciones y triggers de los flujos de la app: aprobación de solicitudes, vínculo con asignaciones de RR.HH., confirmación de entrega con descuento de stock y asignación de personal. No modifica tablas. |
| `07_usuarios_demo.sql` | Asigna el rol a los 6 usuarios de demostración (crearlos antes en Authentication → Users). |

## Opción A: SQL Editor de Supabase

Supabase → SQL Editor → New query → pegar cada archivo y ejecutar, en orden.

## Opción B: psql

Copie la cadena de conexión en Supabase → Project Settings → Database → Connection string (URI, modo *Session*).

```bash
export DATABASE_URL="postgresql://postgres.xxxx:CLAVE@aws-0-us-east-1.pooler.supabase.com:5432/postgres"
for f in 01_esquema_v1.1.sql 02_extension_v1.2.sql 03_poblacion_parte1.sql 03_poblacion_parte2.sql 03_poblacion_parte3.sql 04_modelos_ia.sql 06_flujos_aplicacion.sql; do
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$f" || break
done
psql "$DATABASE_URL" -f 05_verificacion.sql
```

Tiempo aproximado: menos de un minuto. Uso de almacenamiento: ~15 MB (la capa gratuita permite 500 MB).

## Después de ejecutar los scripts

1. **Activar el hook de roles**: Authentication → Hooks → Custom Access Token → función `seguridad.custom_access_token_hook`.
2. **Crear usuarios** de demostración y asignarles su rol con `07_usuarios_demo.sql` (crear antes los 6 usuarios en Authentication → Users, con "Auto Confirm User").
3. Opcional: activar `pg_cron` (Database → Extensions) y ejecutar la línea comentada al final de `02_extension_v1.2.sql` para priorizar solicitudes automáticamente cada 5 minutos.

## Regenerar datos o reentrenar

```bash
python herramientas/generar_poblacion.py          # vuelve a crear las 3 partes de 03_poblacion (semilla fija: mismo resultado)
cd ../ia && pip install -r requirements.txt
python entrenar_modelos.py --aplicar             # entrena con los datos de la BD y regenera 04_modelos_ia.sql
```

## Reejecutar sobre un proyecto existente

Use la sección `LIMPIEZA` al final de `01_esquema_v1.1.sql` y además:
`DROP SCHEMA ia CASCADE; DROP ROLE IF EXISTS app_coord_rrhh;` (previo `DROP OWNED BY app_coord_rrhh;`).
