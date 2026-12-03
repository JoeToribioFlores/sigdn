import { useState } from 'react';
import { RefreshCcw, Search } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { fechaHora, legible, tonoEstado } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Pestanas, Tarjeta, Vacio } from '../../components/ui';

const ESTADOS = ['DISPONIBLE', 'ASIGNADO', 'DESCANSO', 'NO DISPONIBLE'];

export function Disponibilidad() {
  const { datos, error, cargando, recargar } = useDatos(() => Promise.all([api.disponibilidadActual(), api.turnos()]));
  const [filtro, setFiltro] = useState<string>('DISPONIBLE');
  const [buscar, setBuscar] = useState('');
  const [cambio, setCambio] = useState<{ p: api.PersonaDisponible; estado: string; turno: string; hasta: string } | null>(null);
  const { ejecutar, ocupado } = useAccion();

  const todos = datos?.[0] ?? [];
  const lista = todos.filter((p) => (filtro === 'TODOS' || p.estado === filtro) && (!buscar || p.nombres.toLowerCase().includes(buscar.toLowerCase())));

  const guardar = async () => {
    if (!cambio) return;
    const ok = await ejecutar(() => api.cambiarEstadoPersonal(
      cambio.p.id_personal, cambio.estado, cambio.turno ? Number(cambio.turno) : null, cambio.hasta ? new Date(cambio.hasta).toISOString() : null,
    ), 'Disponibilidad actualizada');
    if (ok) { setCambio(null); recargar(); }
  };

  return (
    <>
      <Cabecera titulo="Disponibilidad" descripcion="Situación actual del personal y registro de cambios de estado." />
      <Pestanas valor={filtro} onCambio={setFiltro} opciones={[
        ...ESTADOS.map((e) => ({ valor: e, texto: legible(e), cuenta: todos.filter((p) => p.estado === e).length })),
        { valor: 'TODOS', texto: 'Todos', cuenta: todos.length },
      ]} />
      <div className="filtros">
        <div className="buscar"><Search size={16} /><input className="entrada" placeholder="Buscar por nombre" value={buscar} onChange={(e) => setBuscar(e.target.value)} /></div>
      </div>
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {lista.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Nombre</th><th>Tipo</th><th>Especialidades</th><th>Estado</th><th>Desde</th><th>Hasta</th><th /></tr></thead>
                <tbody>
                  {lista.map((p) => (
                    <tr key={p.id_personal}>
                      <td className="fuerte">{p.nombres}</td>
                      <td>{p.tipo_personal}</td>
                      <td className="sec">{p.especialidades.join(', ') || '—'}</td>
                      <td><Etiqueta tono={tonoEstado(p.estado)}>{legible(p.estado)}</Etiqueta></td>
                      <td className="sec">{fechaHora(p.fecha_inicio)}</td>
                      <td className="sec">{p.fecha_fin ? fechaHora(p.fecha_fin) : 'Indefinido'}</td>
                      <td className="acciones"><Boton variante="fantasma" className="btn--chico" icono={<RefreshCcw size={15} />}
                        onClick={() => setCambio({ p, estado: p.estado === 'DISPONIBLE' ? 'NO DISPONIBLE' : 'DISPONIBLE', turno: '', hasta: '' })}>Cambiar</Boton></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay personal en este estado." />}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!cambio} titulo={`Cambiar estado de ${cambio?.p.nombres ?? ''}`} onCerrar={() => setCambio(null)} ancho={480}
        pie={<><Boton variante="secundario" onClick={() => setCambio(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={guardar}>Guardar</Boton></>}>
        {cambio && (
          <div className="formulario">
            <Campo etiqueta="Nuevo estado">
              <select className="entrada" value={cambio.estado} onChange={(e) => setCambio({ ...cambio, estado: e.target.value })}>
                {ESTADOS.filter((e) => e !== 'ASIGNADO').map((e) => <option key={e} value={e}>{legible(e)}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Turno">
              <select className="entrada" value={cambio.turno} onChange={(e) => setCambio({ ...cambio, turno: e.target.value })}>
                <option value="">Mantener actual</option>
                {datos?.[1].map((t) => <option key={t.id} value={t.id}>{t.nombre}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Hasta (opcional)" ancho="completo" ayuda="Déjelo vacío si no tiene fecha de término.">
              <input className="entrada" type="datetime-local" value={cambio.hasta} onChange={(e) => setCambio({ ...cambio, hasta: e.target.value })} />
            </Campo>
          </div>
        )}
      </Modal>
    </>
  );
}
