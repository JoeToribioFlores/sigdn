import { useState } from 'react';
import { Link } from 'react-router-dom';
import { Sparkles } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { fechaHora, haceTiempo, legible, tonoEstado, tonoPrioridad } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Boton, Cabecera, Estado, Etiqueta, Modal, Pestanas, Tarjeta, Vacio } from '../../components/ui';

const ACTIVAS = ['REGISTRADA', 'APROBADA', 'EN CURSO'];
const SIGUIENTE: Record<string, { estado: string; texto: string; variante: 'primario' | 'exito' | 'peligro' }[]> = {
  REGISTRADA: [{ estado: 'APROBADA', texto: 'Aprobar', variante: 'primario' }, { estado: 'CANCELADA', texto: 'Cancelar', variante: 'peligro' }],
  APROBADA: [{ estado: 'EN CURSO', texto: 'Iniciar intervención', variante: 'primario' }, { estado: 'CANCELADA', texto: 'Cancelar', variante: 'peligro' }],
  'EN CURSO': [{ estado: 'FINALIZADA', texto: 'Finalizar', variante: 'exito' }, { estado: 'CANCELADA', texto: 'Cancelar', variante: 'peligro' }],
};

export function Intervenciones() {
  const [vista, setVista] = useState<'activas' | 'historial'>('activas');
  const { datos, error, cargando, recargar } = useDatos(
    () => api.asignaciones(vista === 'activas' ? ACTIVAS : ['FINALIZADA', 'CANCELADA']), [vista]);
  const [sel, setSel] = useState<api.Asignacion | null>(null);
  const detalle = useDatos(() => (sel ? Promise.all([api.integrantesAsignacion(sel.id_asignacion), api.seguimientoAsignacion(sel.id_asignacion)]) : Promise.resolve(null)), [sel?.id_asignacion]);
  const { ejecutar, ocupado } = useAccion();

  const cambiar = async (estado: string) => {
    if (!sel) return;
    const msg = estado === 'FINALIZADA' || estado === 'CANCELADA' ? 'Intervención cerrada. El personal pasa a descanso por 8 horas.' : 'Estado actualizado';
    if (await ejecutar(() => api.actualizarAsignacion(sel.id_asignacion, estado), msg)) { setSel(null); recargar(); }
  };

  return (
    <>
      <Cabecera titulo="Intervenciones" descripcion="Seguimiento de las asignaciones de personal."
        acciones={<Link to="/rrhh/asignar"><Boton icono={<Sparkles size={17} />}>Nueva asignación</Boton></Link>} />
      <Pestanas valor={vista} onCambio={setVista} opciones={[{ valor: 'activas', texto: 'Activas' }, { valor: 'historial', texto: 'Historial' }]} />
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {datos?.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>N.º</th><th>Zona</th><th>Emergencia</th><th>Brigada</th><th className="num">Personas</th><th>Prioridad</th><th>Estado</th><th>Inicio</th></tr></thead>
                <tbody>
                  {datos.map((a) => (
                    <tr key={a.id_asignacion} className="clic" onClick={() => setSel(a)}>
                      <td className="sec">{a.id_asignacion}</td>
                      <td className="fuerte">{a.zona.nombre}</td>
                      <td>{a.emergencia.tipo}</td>
                      <td>{a.brigada.nombre}</td>
                      <td className="num">{a.asignacion_personal[0]?.count ?? 0}</td>
                      <td><Etiqueta tono={tonoPrioridad(a.prioridad)}>{legible(a.prioridad)}</Etiqueta></td>
                      <td><Etiqueta tono={tonoEstado(a.estado_asignacion.nombre)}>{legible(a.estado_asignacion.nombre)}</Etiqueta></td>
                      <td className="sec">{haceTiempo(a.fecha_asignacion)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto={vista === 'activas' ? 'No hay intervenciones activas.' : 'Sin historial.'} />}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!sel} titulo={`Intervención ${sel?.id_asignacion ?? ''} · ${sel?.zona.nombre ?? ''}`} onCerrar={() => setSel(null)} ancho={620}
        pie={sel && (SIGUIENTE[sel.estado_asignacion.nombre] ?? []).length
          ? SIGUIENTE[sel.estado_asignacion.nombre].map((s) => <Boton key={s.estado} variante={s.variante} cargando={ocupado} onClick={() => cambiar(s.estado)}>{s.texto}</Boton>)
          : <Boton variante="secundario" onClick={() => setSel(null)}>Cerrar</Boton>}>
        {sel && (
          <>
            <div className="datos">
              <div className="dato"><span>Emergencia</span><strong>{sel.emergencia.tipo}</strong></div>
              <div className="dato"><span>Brigada</span><strong>{sel.brigada.nombre}</strong></div>
              <div className="dato"><span>Estado</span><Etiqueta tono={tonoEstado(sel.estado_asignacion.nombre)}>{legible(sel.estado_asignacion.nombre)}</Etiqueta></div>
            </div>
            <Estado cargando={detalle.cargando} error={detalle.error}>
              {detalle.datos && (
                <div className="rejilla rejilla--2">
                  <div>
                    <h3 style={{ fontSize: 15, marginBottom: 6 }}>Personal</h3>
                    <ul className="lista">
                      {detalle.datos[0].map((p, i) => (
                        <li key={i}><div><div className="fuerte">{p.personal.nombres} {p.personal.apellidos}</div><div className="sec">{p.personal.tipo_personal.nombre}</div></div><span className="sec">{p.rol_intervencion}</span></li>
                      ))}
                    </ul>
                  </div>
                  <div>
                    <h3 style={{ fontSize: 15, marginBottom: 6 }}>Seguimiento</h3>
                    <ul className="lista">
                      {detalle.datos[1].map((s, i) => (
                        <li key={i}><Etiqueta tono={tonoEstado(s.estado_actual)}>{legible(s.estado_actual)}</Etiqueta><span className="sec">{fechaHora(s.fecha_registro)}</span></li>
                      ))}
                    </ul>
                  </div>
                </div>
              )}
            </Estado>
          </>
        )}
      </Modal>
    </>
  );
}
