# SIGDN · Aplicación web

React 18 + Vite + TypeScript, conectada a Supabase (Auth, PostgREST y RLS).

## Pantallas por rol

| Rol | Pantallas |
|---|---|
| Comandante COER | Panel con mapa de zonas, Emergencias y zonas, Solicitudes (aprobar o rechazar), Distribuciones, Inventario |
| Coordinador logístico | Panel, Solicitudes (priorizar con IA), Distribuciones (programar y despachar con una brigada de RR.HH.), Proveedores, Inventario |
| Encargado de almacén | Panel, Inventario (ingresos, recursos, alertas), Proveedores |
| Operador de zona | Solicitudes de su zona, Nueva solicitud |
| Brigadista | Mis entregas (confirmar o reportar incidencia) |
| Coordinador de RR.HH. | Panel, Asignar personal (ranking IA), Intervenciones, Personal, Brigadas, Disponibilidad |

El rol se toma del token de Supabase. Cada consulta la valida la base de datos con GRANT y RLS, así que la interfaz solo decide qué se muestra.

## Estructura

```
src/
├── lib/        api.ts (todas las consultas), auth.tsx (sesión y rol), roles.ts, formato.ts
├── components/ Layout, componentes de interfaz, mapa, avisos
└── pages/      coer/, logistica/, rrhh/
```

## Comandos

```bash
npm install
npm run dev      # desarrollo en http://localhost:5173
npm run build    # compilación para producción (carpeta dist)
```

Variables de entorno: ver `.env.example`.
