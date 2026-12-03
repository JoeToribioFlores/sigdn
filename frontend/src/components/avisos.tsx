import { createContext, useCallback, useContext, useState, type ReactNode } from 'react';
import { CheckCircle2, AlertTriangle } from 'lucide-react';

type Aviso = { id: number; texto: string; tipo: 'ok' | 'error' };
const Ctx = createContext<(texto: string, tipo?: 'ok' | 'error') => void>(() => {});

export function AvisosProvider({ children }: { children: ReactNode }) {
  const [lista, setLista] = useState<Aviso[]>([]);
  const avisar = useCallback((texto: string, tipo: 'ok' | 'error' = 'ok') => {
    const id = Date.now() + Math.random();
    setLista((l) => [...l, { id, texto, tipo }]);
    setTimeout(() => setLista((l) => l.filter((a) => a.id !== id)), tipo === 'error' ? 6000 : 3500);
  }, []);
  return (
    <Ctx.Provider value={avisar}>
      {children}
      <div className="avisos" aria-live="polite">
        {lista.map((a) => (
          <div key={a.id} className={`toast toast--${a.tipo}`}>
            {a.tipo === 'ok' ? <CheckCircle2 size={18} /> : <AlertTriangle size={18} />}
            <span>{a.texto}</span>
          </div>
        ))}
      </div>
    </Ctx.Provider>
  );
}

export const useAvisar = () => useContext(Ctx);

/** Ejecuta una acción mostrando éxito o error. Devuelve true si salió bien. */
export function useAccion() {
  const avisar = useAvisar();
  const [ocupado, setOcupado] = useState(false);
  const ejecutar = useCallback(async (fn: () => Promise<unknown>, exito?: string) => {
    setOcupado(true);
    try {
      await fn();
      if (exito) avisar(exito);
      return true;
    } catch (e) {
      avisar(e instanceof Error ? e.message : String(e), 'error');
      return false;
    } finally {
      setOcupado(false);
    }
  }, [avisar]);
  return { ejecutar, ocupado };
}
