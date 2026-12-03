# SIGDN – Sistema Inteligente para Gestión de Desastres Naturales

Aplicación web para coordinar el personal de emergencia y el abastecimiento humanitario, con un Motor IA que prioriza solicitudes y recomienda al personal más idóneo. Organización de referencia: COER La Libertad.

## Integrantes

| Módulo de RR.HH. (Grupo H) | Módulo de Logística y Abastecimiento (Grupo D) |
|---|---|
| Fernández Muguerza, Andy Lee | Meza Córdova, Orlando Aryel |
| Ibañez Herrera, Luis Anthony | Rivas Machuca, Marlon Sebastián |
| Meléndez Quezada, Wilder Fabricio | Saldaña Zumarán, José Guillermo |
| Quispe Cesias, Andro | Toribio Flores, Joe Alexis |

Docente: Ing. Mendoza Corpus, Carlos Alfredo

Curso: Sistemas Integrados de Información · Universidad Privada Antenor Orrego · 2026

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

## Instalación

- Base de datos: `database/README.md`
- Aplicación web: `frontend/README.md`
