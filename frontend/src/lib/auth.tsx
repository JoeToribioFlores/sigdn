import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import type { Session } from '@supabase/supabase-js';
import { db } from './db';
import { esRol, type Rol } from './roles';

export interface Perfil {
  email: string;
  rol: Rol | null;
  idZona: number | null;
  idBrigada: number | null;
}

interface Estado {
  cargando: boolean;
  perfil: Perfil | null;
  ingresar: (email: string, clave: string) => Promise<void>;
  salir: () => Promise<void>;
}

const Ctx = createContext<Estado | null>(null);

function leerToken(token: string): Record<string, unknown> {
  try {
    const base = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    const json = decodeURIComponent(
      atob(base).split('').map((c) => '%' + c.charCodeAt(0).toString(16).padStart(2, '0')).join(''),
    );
    return JSON.parse(json);
  } catch {
    return {};
  }
}

/** El rol sale del claim "role" que escribe el Custom Access Token Hook. */
function perfilDe(s: Session | null): Perfil | null {
  if (!s) return null;
  const claims = leerToken(s.access_token);
  const meta = (claims.app_metadata ?? {}) as Record<string, unknown>;
  const num = (v: unknown) => (v === undefined || v === null || v === '' ? null : Number(v));
  return {
    email: s.user.email ?? '',
    rol: esRol(claims.role) ? claims.role : null,
    idZona: num(meta.id_zona),
    idBrigada: num(meta.id_brigada),
  };
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [cargando, setCargando] = useState(true);
  const [perfil, setPerfil] = useState<Perfil | null>(null);

  useEffect(() => {
    db().auth.getSession().then(({ data }) => {
      setPerfil(perfilDe(data.session));
      setCargando(false);
    });
    const { data } = db().auth.onAuthStateChange((_e, s) => setPerfil(perfilDe(s)));
    return () => data.subscription.unsubscribe();
  }, []);

  const ingresar = async (email: string, clave: string) => {
    const { error } = await db().auth.signInWithPassword({ email, password: clave });
    if (error) throw new Error(error.message === 'Invalid login credentials' ? 'Correo o contraseña incorrectos' : error.message);
  };
  const salir = async () => {
    await db().auth.signOut();
  };

  return <Ctx.Provider value={{ cargando, perfil, ingresar, salir }}>{children}</Ctx.Provider>;
}

export function useAuth() {
  const c = useContext(Ctx);
  if (!c) throw new Error('useAuth fuera de AuthProvider');
  return c;
}
