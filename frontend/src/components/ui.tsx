import { useEffect, type ButtonHTMLAttributes, type ReactNode } from 'react';
import { AlertTriangle, Inbox, Loader2, X } from 'lucide-react';
import type { Tono } from '../lib/formato';

type Variante = 'primario' | 'secundario' | 'fantasma' | 'peligro' | 'exito';

export function Boton({ variante = 'primario', icono, cargando, children, className = '', ...p }:
  ButtonHTMLAttributes<HTMLButtonElement> & { variante?: Variante; icono?: ReactNode; cargando?: boolean }) {
  return (
    <button className={`btn btn--${variante} ${className}`} disabled={cargando || p.disabled} {...p}>
      {cargando ? <Loader2 size={16} className="girar" /> : icono}
      {children && <span>{children}</span>}
    </button>
  );
}

export function Etiqueta({ tono = 'gris', children }: { tono?: Tono; children: ReactNode }) {
  return <span className={`etiqueta etiqueta--${tono}`}>{children}</span>;
}

export function Tarjeta({ titulo, acciones, children, className = '', sinPadding }:
  { titulo?: ReactNode; acciones?: ReactNode; children: ReactNode; className?: string; sinPadding?: boolean }) {
  return (
    <section className={`tarjeta ${className}`}>
      {(titulo || acciones) && (
        <header className="tarjeta__cab">
          {titulo && <h2>{titulo}</h2>}
          {acciones && <div className="tarjeta__acciones">{acciones}</div>}
        </header>
      )}
      <div className={sinPadding ? '' : 'tarjeta__cuerpo'}>{children}</div>
    </section>
  );
}

export function Cabecera({ titulo, descripcion, acciones }: { titulo: string; descripcion?: string; acciones?: ReactNode }) {
  return (
    <div className="cabecera">
      <div>
        <h1>{titulo}</h1>
        {descripcion && <p>{descripcion}</p>}
      </div>
      {acciones && <div className="cabecera__acciones">{acciones}</div>}
    </div>
  );
}

export function Indicador({ etiqueta, valor, tono = 'azul', icono, detalle }:
  { etiqueta: string; valor: ReactNode; tono?: Tono; icono?: ReactNode; detalle?: string }) {
  return (
    <div className={`indicador indicador--${tono}`}>
      {icono && <div className="indicador__icono">{icono}</div>}
      <div>
        <div className="indicador__valor">{valor}</div>
        <div className="indicador__etiqueta">{etiqueta}</div>
        {detalle && <div className="indicador__detalle">{detalle}</div>}
      </div>
    </div>
  );
}

export function Vacio({ texto, icono }: { texto: string; icono?: ReactNode }) {
  return <div className="vacio">{icono ?? <Inbox size={28} />}<p>{texto}</p></div>;
}

export function Cargando({ texto = 'Cargando…' }: { texto?: string }) {
  return <div className="vacio"><Loader2 size={24} className="girar" /><p>{texto}</p></div>;
}

export function Aviso({ tono = 'rojo', children }: { tono?: Tono; children: ReactNode }) {
  return <div className={`aviso aviso--${tono}`}><AlertTriangle size={18} /><div>{children}</div></div>;
}

/** Muestra carga, error o el contenido. */
export function Estado({ cargando, error, children }: { cargando: boolean; error: string | null; children: ReactNode }) {
  if (error) return <Aviso>{error}</Aviso>;
  if (cargando) return <Cargando />;
  return <>{children}</>;
}

export function Modal({ abierto, titulo, onCerrar, children, pie, ancho = 560 }:
  { abierto: boolean; titulo: string; onCerrar: () => void; children: ReactNode; pie?: ReactNode; ancho?: number }) {
  useEffect(() => {
    if (!abierto) return;
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && onCerrar();
    window.addEventListener('keydown', esc);
    return () => window.removeEventListener('keydown', esc);
  }, [abierto, onCerrar]);
  if (!abierto) return null;
  return (
    <div className="modal" onMouseDown={(e) => e.target === e.currentTarget && onCerrar()}>
      <div className="modal__caja" style={{ maxWidth: ancho }} role="dialog" aria-modal="true" aria-label={titulo}>
        <header className="modal__cab">
          <h2>{titulo}</h2>
          <button className="icono-btn" onClick={onCerrar} aria-label="Cerrar"><X size={18} /></button>
        </header>
        <div className="modal__cuerpo">{children}</div>
        {pie && <footer className="modal__pie">{pie}</footer>}
      </div>
    </div>
  );
}

export function Campo({ etiqueta, children, ayuda, ancho }: { etiqueta: string; children: ReactNode; ayuda?: string; ancho?: 'completo' }) {
  return (
    <label className={`campo ${ancho === 'completo' ? 'campo--completo' : ''}`}>
      <span className="campo__etiqueta">{etiqueta}</span>
      {children}
      {ayuda && <span className="campo__ayuda">{ayuda}</span>}
    </label>
  );
}

export function Pestanas<T extends string>({ opciones, valor, onCambio }:
  { opciones: { valor: T; texto: string; cuenta?: number }[]; valor: T; onCambio: (v: T) => void }) {
  return (
    <div className="pestanas" role="tablist">
      {opciones.map((o) => (
        <button key={o.valor} role="tab" aria-selected={valor === o.valor}
          className={`pestana ${valor === o.valor ? 'pestana--activa' : ''}`} onClick={() => onCambio(o.valor)}>
          {o.texto}{o.cuenta !== undefined && <span className="pestana__cuenta">{o.cuenta}</span>}
        </button>
      ))}
    </div>
  );
}

export function Barra({ valor, tono = 'azul' }: { valor: number; tono?: Tono }) {
  return <div className="barra"><div className={`barra__relleno barra__relleno--${tono}`} style={{ width: `${Math.max(0, Math.min(100, valor))}%` }} /></div>;
}
