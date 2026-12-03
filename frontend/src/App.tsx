import type { ReactElement } from 'react';
import { Navigate, Route, Routes } from 'react-router-dom';
import { useAuth } from './lib/auth';
import { ROLES, type Seccion } from './lib/roles';
import { Layout, SECCIONES } from './components/Layout';
import { Aviso, Boton, Cargando } from './components/ui';
import { Ingreso } from './pages/Ingreso';
import { PanelCoer } from './pages/coer/PanelCoer';
import { Emergencias } from './pages/coer/Emergencias';
import { Solicitudes } from './pages/logistica/Solicitudes';
import { NuevaSolicitud } from './pages/logistica/NuevaSolicitud';
import { Inventario } from './pages/logistica/Inventario';
import { Proveedores } from './pages/logistica/Proveedores';
import { Distribuciones } from './pages/logistica/Distribuciones';
import { MisEntregas } from './pages/logistica/MisEntregas';
import { PanelRrhh } from './pages/rrhh/PanelRrhh';
import { AsignarPersonal } from './pages/rrhh/AsignarPersonal';
import { Intervenciones } from './pages/rrhh/Intervenciones';
import { Personal } from './pages/rrhh/Personal';
import { Brigadas } from './pages/rrhh/Brigadas';
import { Disponibilidad } from './pages/rrhh/Disponibilidad';

const PAGINAS: Record<Seccion, ReactElement> = {
  panel: <PanelCoer />,
  emergencias: <Emergencias />,
  solicitudes: <Solicitudes />,
  'nueva-solicitud': <NuevaSolicitud />,
  inventario: <Inventario />,
  proveedores: <Proveedores />,
  distribuciones: <Distribuciones />,
  entregas: <MisEntregas />,
  'panel-rrhh': <PanelRrhh />,
  asignar: <AsignarPersonal />,
  intervenciones: <Intervenciones />,
  personal: <Personal />,
  brigadas: <Brigadas />,
  disponibilidad: <Disponibilidad />,
};

export function App() {
  const { cargando, perfil, salir } = useAuth();

  if (cargando) return <Cargando texto="Iniciando…" />;
  if (!perfil) return <Ingreso />;
  if (!perfil.rol) {
    return (
      <div style={{ maxWidth: 520, margin: '80px auto', padding: 20 }}>
        <Aviso tono="ambar">
          Su usuario ({perfil.email}) no tiene un rol asignado. Solicite al administrador que registre su rol
          en Supabase (app_metadata.rol) y verifique que el Custom Access Token Hook esté activo.
        </Aviso>
        <div style={{ marginTop: 16 }}><Boton variante="secundario" onClick={salir}>Cerrar sesión</Boton></div>
      </div>
    );
  }

  const secciones = ROLES[perfil.rol].secciones;
  return (
    <Routes>
      <Route element={<Layout />}>
        {secciones.map((s) => <Route key={s} path={SECCIONES[s].ruta} element={PAGINAS[s]} />)}
        <Route path="*" element={<Navigate to={SECCIONES[secciones[0]].ruta} replace />} />
      </Route>
    </Routes>
  );
}
