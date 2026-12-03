export type Tono = 'rojo' | 'ambar' | 'verde' | 'azul' | 'gris' | 'violeta';

const fmtFecha = new Intl.DateTimeFormat('es-PE', { day: '2-digit', month: '2-digit', year: 'numeric' });
const fmtFechaHora = new Intl.DateTimeFormat('es-PE', {
  day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit',
});
const fmtNum = new Intl.NumberFormat('es-PE', { maximumFractionDigits: 2 });

export const fecha = (v?: string | null) => (v ? fmtFecha.format(new Date(v.length === 10 ? v + 'T12:00:00' : v)) : '—');
export const fechaHora = (v?: string | null) => (v ? fmtFechaHora.format(new Date(v)) : '—');
export const numero = (v?: number | string | null) => (v === null || v === undefined || v === '' ? '—' : fmtNum.format(Number(v)));

export function haceTiempo(v?: string | null): string {
  if (!v) return '—';
  const min = Math.round((Date.now() - new Date(v).getTime()) / 60000);
  if (min < 1) return 'ahora';
  if (min < 60) return `hace ${min} min`;
  const h = Math.round(min / 60);
  if (h < 48) return `hace ${h} h`;
  return `hace ${Math.round(h / 24)} días`;
}

/** Valor para un <input type="datetime-local"> en hora local. */
export function aInputFechaHora(d: Date): string {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}

export const hoyISO = () => new Date().toISOString().slice(0, 10);
export const sumarDiasISO = (dias: number) => new Date(Date.now() + dias * 86400000).toISOString().slice(0, 10);

export const PRIORIDADES = ['BAJA', 'MEDIA', 'ALTA', 'CRITICA'] as const;

export function tonoPrioridad(p?: string | null): Tono {
  return p === 'CRITICA' ? 'rojo' : p === 'ALTA' ? 'ambar' : p === 'MEDIA' ? 'azul' : 'gris';
}

export function tonoRiesgo(r?: string | null): Tono {
  return r === 'CRITICO' || r === 'MUY ALTO' ? 'rojo' : r === 'ALTO' ? 'ambar' : r === 'MEDIO' ? 'azul' : 'verde';
}

const TONOS_ESTADO: Record<string, Tono> = {
  PENDIENTE: 'ambar', PRIORIZADA: 'violeta', APROBADA: 'azul', 'ATENDIDA PARCIAL': 'ambar', ATENDIDA: 'verde', RECHAZADA: 'gris',
  PROGRAMADA: 'gris', 'EN TRANSITO': 'azul', ENTREGADA: 'verde', INCIDENCIA: 'rojo', ANULADA: 'gris',
  DISPONIBLE: 'verde', 'BAJO STOCK': 'ambar', AGOTADO: 'rojo', VENCIDO: 'rojo', INACTIVO: 'gris', ACTIVO: 'verde',
  ASIGNADO: 'azul', DESCANSO: 'ambar', 'NO DISPONIBLE': 'gris',
  REGISTRADA: 'gris', 'EN CURSO': 'azul', FINALIZADA: 'verde', CANCELADA: 'gris',
  ACTIVA: 'rojo', 'EN ATENCION': 'ambar', CONTROLADA: 'azul', CERRADA: 'gris', DESPLEGADA: 'azul', INACTIVA: 'gris',
  CRITICO: 'rojo', ALERTA: 'ambar', NORMAL: 'verde', 'SIN CONSUMO': 'gris',
};
export const tonoEstado = (e?: string | null): Tono => TONOS_ESTADO[e ?? ''] ?? 'gris';

/** Texto legible para valores del dominio en mayúsculas. */
export function legible(v?: string | null): string {
  if (!v) return '—';
  const esp: Record<string, string> = {
    CRITICA: 'Crítica', CRITICO: 'Crítico', 'EN TRANSITO': 'En tránsito', 'EN ATENCION': 'En atención',
    BASICO: 'Básico', 'ATENDIDA PARCIAL': 'Atendida parcial',
  };
  if (esp[v]) return esp[v];
  return v.charAt(0) + v.slice(1).toLowerCase();
}
