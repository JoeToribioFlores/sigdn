import { createClient, type SupabaseClient } from '@supabase/supabase-js';

let cliente: SupabaseClient | null = null;

/** Cliente de Supabase. En el navegador se crea con las variables de entorno de Vite. */
export function db(): SupabaseClient {
  if (!cliente) {
    const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
    const clave = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
    if (!url || !clave) {
      throw new Error('Faltan VITE_SUPABASE_URL y VITE_SUPABASE_PUBLISHABLE_KEY (ver .env.example)');
    }
    cliente = createClient(url, clave, { auth: { persistSession: true, autoRefreshToken: true } });
  }
  return cliente;
}

/** Permite inyectar otro cliente (pruebas automáticas). */
export function usarCliente(c: SupabaseClient) {
  cliente = c;
}
