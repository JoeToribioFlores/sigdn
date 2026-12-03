import { useState } from 'react';
import { NavLink, Outlet } from 'react-router-dom';
import {
  Activity, AlertOctagon, Boxes, CalendarClock, ClipboardList, FilePlus2, Gauge, LogOut, Menu, PackageCheck,
  Sparkles, Truck, UserRoundCog, Users, UsersRound, Warehouse, X,
} from 'lucide-react';
import { useAuth } from '../lib/auth';
import { ROLES, type Seccion } from '../lib/roles';

export const SECCIONES: Record<Seccion, { ruta: string; texto: string; icono: JSX.Element }> = {
  panel: { ruta: '/panel', texto: 'Panel', icono: <Gauge size={18} /> },
  emergencias: { ruta: '/emergencias', texto: 'Emergencias y zonas', icono: <AlertOctagon size={18} /> },
  solicitudes: { ruta: '/solicitudes', texto: 'Solicitudes', icono: <ClipboardList size={18} /> },
  'nueva-solicitud': { ruta: '/solicitudes/nueva', texto: 'Nueva solicitud', icono: <FilePlus2 size={18} /> },
  inventario: { ruta: '/inventario', texto: 'Inventario', icono: <Warehouse size={18} /> },
  proveedores: { ruta: '/proveedores', texto: 'Proveedores', icono: <Boxes size={18} /> },
  distribuciones: { ruta: '/distribuciones', texto: 'Distribuciones', icono: <Truck size={18} /> },
  entregas: { ruta: '/entregas', texto: 'Mis entregas', icono: <PackageCheck size={18} /> },
  'panel-rrhh': { ruta: '/rrhh', texto: 'Panel', icono: <Gauge size={18} /> },
  asignar: { ruta: '/rrhh/asignar', texto: 'Asignar personal', icono: <Sparkles size={18} /> },
  intervenciones: { ruta: '/rrhh/intervenciones', texto: 'Intervenciones', icono: <Activity size={18} /> },
  personal: { ruta: '/rrhh/personal', texto: 'Personal', icono: <UsersRound size={18} /> },
  brigadas: { ruta: '/rrhh/brigadas', texto: 'Brigadas', icono: <Users size={18} /> },
  disponibilidad: { ruta: '/rrhh/disponibilidad', texto: 'Disponibilidad', icono: <CalendarClock size={18} /> },
};

export function Layout() {
  const { perfil, salir } = useAuth();
  const [abierto, setAbierto] = useState(false);
  const rol = perfil?.rol ? ROLES[perfil.rol] : null;

  return (
    <div className="app">
      <aside className={`lateral ${abierto ? 'lateral--abierto' : ''}`}>
        <div className="marca">
          <div className="marca__logo" aria-hidden>
            <svg viewBox="0 0 32 32" width="34" height="34"><rect width="32" height="32" rx="6" fill="#fff" fillOpacity=".12" /><path d="M16 6 27 25H5Z" fill="none" stroke="#fff" strokeWidth="2.2" strokeLinejoin="round" /><path d="M16 13v6" stroke="#F87171" strokeWidth="2.2" strokeLinecap="round" /><circle cx="16" cy="22" r="1.3" fill="#F87171" /></svg>
          </div>
          <div>
            <strong>SIGDN</strong>
            <span>COER La Libertad</span>
          </div>
          <button className="icono-btn lateral__cerrar" onClick={() => setAbierto(false)} aria-label="Cerrar menú"><X size={18} /></button>
        </div>
        {rol && <div className="lateral__modulo">{rol.modulo}</div>}
        <nav className="menu">
          {rol?.secciones.map((s) => (
            <NavLink key={s} to={SECCIONES[s].ruta} end onClick={() => setAbierto(false)}
              className={({ isActive }) => `menu__item ${isActive ? 'menu__item--activo' : ''}`}>
              {SECCIONES[s].icono}<span>{SECCIONES[s].texto}</span>
            </NavLink>
          ))}
        </nav>
        <div className="usuario">
          <div className="usuario__avatar"><UserRoundCog size={18} /></div>
          <div className="usuario__datos">
            <strong>{rol?.nombre ?? 'Sin rol'}</strong>
            <span title={perfil?.email}>{perfil?.email}</span>
          </div>
          <button className="icono-btn" onClick={salir} title="Cerrar sesión" aria-label="Cerrar sesión"><LogOut size={18} /></button>
        </div>
      </aside>
      {abierto && <div className="velo" onClick={() => setAbierto(false)} />}
      <div className="principal">
        <header className="barra-sup">
          <button className="icono-btn barra-sup__menu" onClick={() => setAbierto(true)} aria-label="Abrir menú"><Menu size={20} /></button>
          <span className="barra-sup__titulo">Sistema Inteligente para Gestión de Desastres Naturales</span>
          <span className="barra-sup__inst">Proyecto académico · UPAO</span>
        </header>
        <main className="contenido">
          <Outlet />
        </main>
      </div>
    </div>
  );
}
