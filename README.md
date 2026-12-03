# SIGDN – Sistema Inteligente para Gestión de Desastres Naturales

Aplicación web para coordinar el personal de emergencia y el abastecimiento humanitario, con un Motor IA que prioriza solicitudes y recomienda al personal más idóneo. Organización de referencia: COER La Libertad.

Aplicación desplegada: https://sigdn.vercel.app/

## Integrantes

| Módulo de RR.HH. (Grupo H) | Módulo de Logística y Abastecimiento (Grupo D) |
|---|---|
| Fernández Muguerza, Andy Lee | Meza Córdova, Orlando Aryel |
| Ibañez Herrera, Luis Anthony | Rivas Machuca, Marlon Sebastián |
| Meléndez Quezada, Wilder Fabricio | Saldaña Zumarán, José Guillermo |
| Quispe Cesias, Andro | Toribio Flores, Joe Alexis |

Docente: Ing. Mendoza Corpus, Carlos Alfredo

Curso: Sistemas Integrados de Información · Universidad Privada Antenor Orrego · 2026

## Funcionalidades por usuario

| Usuario | Qué hace |
|---|---|
| Comandante COER | Panel de situación con mapa, declara emergencias, aprueba o rechaza solicitudes |
| Coordinador logístico | Prioriza solicitudes con IA, despacha distribuciones con brigadas de RR.HH., gestiona proveedores |
| Encargado de almacén | Inventario, ingresos de stock, alertas de stock mínimo y vencimiento |
| Operador de zona | Registra solicitudes de abastecimiento de su zona |
| Brigadista | Confirma entregas o reporta incidencias |
| Coordinador de RR.HH. | Asigna personal con IA, sigue intervenciones, gestiona personal, brigadas y disponibilidad |

## Motor IA

- Ranking de personal idóneo: filtra por reglas (disponibilidad, especialidad vigente, fatiga) y ordena con regresión logística, explicando cada recomendación.
- Priorización de solicitudes: regresión logística multinomial (baja, media, alta, crítica), con aprobación final del comandante.
- Pronóstico de stock: estima los días para agotar cada recurso según el consumo reciente.

Los modelos se entrenan con `ia/entrenar_modelos.py` y la predicción se ejecuta dentro de PostgreSQL. Cada recomendación queda registrada en `auditoria.recomendacion_ia`.

## Tecnologías

- Supabase: PostgreSQL, autenticación y seguridad a nivel de fila por rol
- React, Vite y TypeScript
- Python y scikit-learn para entrenar los modelos del Motor IA

## Estructura

```
database/   Scripts SQL en orden de ejecución (01 a 07)
ia/         Entrenamiento de los modelos del Motor IA
frontend/   Aplicación web
```

## Instalación y despliegue

1. Base de datos: ejecutar los scripts de `database/` en Supabase, en orden (ver `database/README.md`).
2. Aplicación web: importar el repositorio en Vercel con Root Directory `frontend` y las variables `VITE_SUPABASE_URL` y `VITE_SUPABASE_PUBLISHABLE_KEY` (ver `frontend/README.md`).

## Usuarios de demostración

`comandante@sigdn.test`, `logistica@sigdn.test`, `almacen@sigdn.test`, `operador@sigdn.test`, `brigadista@sigdn.test` y `rrhh@sigdn.test`. La contraseña se entrega aparte.
