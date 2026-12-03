import { useState } from 'react';
import { AlertTriangle, CheckCircle2, MapPin } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { fechaHora, legible, numero, tonoEstado } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Aviso, Boton, Cabecera, Estado, Etiqueta, Modal, Pestanas, Vacio } from '../../components/ui';

export function MisEntregas() {
  const { perfil } = useAuth();
  const [vista, setVista] = useState<'pendientes' | 'historial'>('pendientes');
  const { datos, error, cargando, recargar } = useDatos(() => api.misEntregas());
  const [conf, setConf] = useState<{ e: api.Entrega; cant: Record<number, string> } | null>(null);
  const { ejecutar, ocupado } = useAccion();

  const pendientes = (datos ?? []).filter((d) => d.estado === 'EN TRANSITO' || d.estado === 'PROGRAMADA');
  const historial = (datos ?? []).filter((d) => !['EN TRANSITO', 'PROGRAMADA'].includes(d.estado));

  const abrir = (e: api.Entrega) => {
    const cant: Record<number, string> = {};
    e.solicitud.detalle_solicitud.forEach((l) => {
      const ya = e.detalle_distribucion.find((d) => d.id_recurso === l.id_recurso);
      cant[l.id_recurso] = String(ya?.cantidad_entregada ?? l.cantidad_asignada ?? l.cantidad_solicitada);
    });
    setConf({ e, cant });
  };
  const confirmar = async () => {
    if (!conf) return;
    const c = Object.fromEntries(Object.entries(conf.cant).map(([k, v]) => [Number(k), Math.max(0, Number(v) || 0)]));
    if (await ejecutar(() => api.confirmarEntrega(conf.e, c), 'Entrega confirmada')) { setConf(null); recargar(); }
  };
  const incidencia = async (e: api.Entrega) => {
    if (await ejecutar(() => api.actualizarDistribucion(e.id_distribucion, { estado: 'INCIDENCIA' }), 'Incidencia reportada al coordinador')) recargar();
  };

  const tarjeta = (e: api.Entrega, acciones: boolean) => (
    <article key={e.id_distribucion} className="entrega">
      <div className="entrega__cab">
        <div>
          <h3>{e.solicitud.zona.nombre}</h3>
          <div className="sec">Distribución {e.id_distribucion} · programada {fechaHora(e.fecha_programada)}</div>
        </div>
        <Etiqueta tono={tonoEstado(e.estado)}>{legible(e.estado)}</Etiqueta>
      </div>
      {e.ruta_asignada && <p className="sec" style={{ margin: '0 0 10px', display: 'flex', gap: 6, alignItems: 'center' }}><MapPin size={15} />{e.ruta_asignada}</p>}
      <ul className="lista">
        {e.solicitud.detalle_solicitud.map((l) => (
          <li key={l.id_recurso}><span>{l.recurso_suministro.nombre}</span><strong>{numero(l.cantidad_asignada ?? l.cantidad_solicitada)} {l.recurso_suministro.unidad_medida}</strong></li>
        ))}
      </ul>
      {e.solicitud.observaciones && <p className="sec" style={{ marginBottom: 0 }}>{e.solicitud.observaciones}</p>}
      {acciones && e.estado === 'EN TRANSITO' && (
        <div style={{ display: 'flex', gap: 8, marginTop: 14, flexWrap: 'wrap' }}>
          <Boton variante="exito" icono={<CheckCircle2 size={16} />} onClick={() => abrir(e)}>Confirmar entrega</Boton>
          <Boton variante="peligro" icono={<AlertTriangle size={16} />} cargando={ocupado} onClick={() => incidencia(e)}>Reportar incidencia</Boton>
        </div>
      )}
      {acciones && e.estado === 'PROGRAMADA' && <p className="sec" style={{ marginBottom: 0 }}>Esperando despacho del coordinador logístico.</p>}
      {e.fecha_entrega_real && <p className="sec" style={{ marginBottom: 0 }}>Entregada {fechaHora(e.fecha_entrega_real)}</p>}
    </article>
  );

  return (
    <>
      <Cabecera titulo="Mis entregas" descripcion="Distribuciones asignadas a su brigada." />
      {!perfil?.idBrigada && <div style={{ marginBottom: 14 }}><Aviso tono="ambar">Su usuario no tiene una brigada asignada (app_metadata.id_brigada).</Aviso></div>}
      <Pestanas valor={vista} onCambio={setVista} opciones={[
        { valor: 'pendientes', texto: 'Por entregar', cuenta: pendientes.length }, { valor: 'historial', texto: 'Historial' },
      ]} />
      <Estado cargando={cargando} error={error}>
        {vista === 'pendientes'
          ? (pendientes.length ? pendientes.map((e) => tarjeta(e, true)) : <Vacio texto="No tiene entregas pendientes." />)
          : (historial.length ? historial.map((e) => tarjeta(e, false)) : <Vacio texto="Aún no hay entregas registradas." />)}
      </Estado>

      <Modal abierto={!!conf} titulo={`Confirmar entrega en ${conf?.e.solicitud.zona.nombre ?? ''}`} onCerrar={() => setConf(null)} ancho={520}
        pie={<><Boton variante="secundario" onClick={() => setConf(null)}>Cancelar</Boton><Boton variante="exito" cargando={ocupado} onClick={confirmar}>Confirmar</Boton></>}>
        {conf && (
          <>
            <p style={{ marginTop: 0 }} className="sec">Registre la cantidad realmente entregada de cada recurso.</p>
            <table className="tabla">
              <thead><tr><th>Recurso</th><th className="num">Asignado</th><th className="num">Entregado</th></tr></thead>
              <tbody>
                {conf.e.solicitud.detalle_solicitud.map((l) => (
                  <tr key={l.id_recurso}>
                    <td>{l.recurso_suministro.nombre}</td>
                    <td className="num sec">{numero(l.cantidad_asignada ?? l.cantidad_solicitada)}</td>
                    <td className="num" style={{ width: 140 }}>
                      <input className="entrada" type="number" min={0} step="any" value={conf.cant[l.id_recurso] ?? ''}
                        onChange={(ev) => setConf({ ...conf, cant: { ...conf.cant, [l.id_recurso]: ev.target.value } })} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </>
        )}
      </Modal>
    </>
  );
}
