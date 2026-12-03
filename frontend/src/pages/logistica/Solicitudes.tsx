import { useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { Check, FilePlus2, Sparkles, X } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { fechaHora, haceTiempo, legible, numero, PRIORIDADES, tonoEstado, tonoPrioridad, tonoRiesgo } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Aviso, Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Pestanas, Tarjeta, Vacio } from '../../components/ui';

type Vista = 'revisar' | 'aprobadas' | 'atendidas' | 'rechazadas';
const FILTRO: Record<Vista, string[]> = {
  revisar: ['PENDIENTE', 'PRIORIZADA'], aprobadas: ['APROBADA'], atendidas: ['ATENDIDA', 'ATENDIDA PARCIAL'], rechazadas: ['RECHAZADA'],
};
const ORDEN = (p: string) => PRIORIDADES.indexOf(p as (typeof PRIORIDADES)[number]);

export function Solicitudes() {
  const { perfil } = useAuth();
  const puedePriorizar = perfil?.rol === 'app_coord_logistico' || perfil?.rol === 'app_comandante_coer';
  const puedeResolver = perfil?.rol === 'app_comandante_coer';
  const [vista, setVista] = useState<Vista>('revisar');
  const { datos, error, cargando, recargar } = useDatos(() => api.solicitudes(FILTRO[vista]), [vista]);
  const [sel, setSel] = useState<api.Solicitud | null>(null);
  const [prioridad, setPrioridad] = useState('MEDIA');
  const { ejecutar, ocupado } = useAccion();

  const lista = useMemo(() => {
    const l = [...(datos ?? [])];
    if (vista === 'revisar') l.sort((a, b) => ORDEN(b.nivel_prioridad) - ORDEN(a.nivel_prioridad) || a.fecha_solicitud.localeCompare(b.fecha_solicitud));
    return l;
  }, [datos, vista]);
  const pendientes = datos?.filter((s) => s.estado === 'PENDIENTE').length ?? 0;

  const [mensajeIA, setMensajeIA] = useState<string | null>(null);
  const priorizar = async () => {
    let n = 0;
    const ok = await ejecutar(async () => { n = (await api.priorizarConIA()).length; });
    if (ok) {
      setVista('revisar');
      recargar();
      setMensajeIA(n ? `Se priorizaron ${n} solicitudes pendientes. Revise las críticas primero.` : 'No había solicitudes pendientes de priorizar.');
    }
  };

  const resolver = async (aprobar: boolean) => {
    if (!sel) return;
    if (await ejecutar(() => api.resolverSolicitud(sel.id_solicitud, aprobar, prioridad), aprobar ? 'Solicitud aprobada' : 'Solicitud rechazada')) {
      setSel(null);
      recargar();
    }
  };

  return (
    <>
      <Cabecera titulo={perfil?.rol === 'app_oper_zona' ? 'Solicitudes de mi zona' : 'Solicitudes de abastecimiento'}
        descripcion={puedeResolver ? 'Revise la prioridad sugerida y apruebe o rechace cada solicitud.' : undefined}
        acciones={<>
          {perfil?.rol === 'app_oper_zona' && <Link to="/solicitudes/nueva"><Boton icono={<FilePlus2 size={17} />}>Nueva solicitud</Boton></Link>}
          {puedePriorizar && <Boton icono={<Sparkles size={17} />} cargando={ocupado && !sel} onClick={priorizar}>Priorizar con IA</Boton>}
        </>} />

      {mensajeIA && <div style={{ marginBottom: 14 }}><Aviso tono="azul">{mensajeIA}</Aviso></div>}

      <Pestanas valor={vista} onCambio={(v) => { setVista(v); setMensajeIA(null); }}
        opciones={[
          { valor: 'revisar', texto: 'Por revisar', cuenta: vista === 'revisar' ? datos?.length : undefined },
          { valor: 'aprobadas', texto: 'Aprobadas' }, { valor: 'atendidas', texto: 'Atendidas' }, { valor: 'rechazadas', texto: 'Rechazadas' },
        ]} />

      {vista === 'revisar' && pendientes > 0 && puedePriorizar && !mensajeIA && (
        <div style={{ marginBottom: 14 }}><Aviso tono="ambar">Hay {pendientes} solicitudes sin priorizar. Use “Priorizar con IA” para ordenarlas por urgencia.</Aviso></div>
      )}

      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {lista.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>N.º</th><th>Zona</th><th>Emergencia</th><th>Recursos</th><th>Prioridad</th><th>Estado</th><th>Registro</th></tr></thead>
                <tbody>
                  {lista.map((s) => (
                    <tr key={s.id_solicitud} className="clic" onClick={() => { setSel(s); setPrioridad(s.nivel_prioridad); }}>
                      <td className="sec">{s.id_solicitud}</td>
                      <td className="fuerte">{s.zona.nombre}</td>
                      <td>{s.emergencia.tipo}</td>
                      <td className="sec">{s.detalle_solicitud.map((d) => d.recurso_suministro.nombre).slice(0, 2).join(', ')}{s.detalle_solicitud.length > 2 ? ` y ${s.detalle_solicitud.length - 2} más` : ''}</td>
                      <td>{s.estado === 'PENDIENTE' ? <span className="sec">Sin priorizar</span> : <Etiqueta tono={tonoPrioridad(s.nivel_prioridad)}>{legible(s.nivel_prioridad)}</Etiqueta>}</td>
                      <td><Etiqueta tono={tonoEstado(s.estado)}>{legible(s.estado)}</Etiqueta></td>
                      <td className="sec">{haceTiempo(s.fecha_solicitud)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay solicitudes en esta vista." />}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!sel} titulo={`Solicitud ${sel?.id_solicitud ?? ''}`} onCerrar={() => setSel(null)} ancho={640}
        pie={sel && puedeResolver && ['PENDIENTE', 'PRIORIZADA'].includes(sel.estado) ? (
          <>
            <Boton variante="peligro" icono={<X size={16} />} cargando={ocupado} onClick={() => resolver(false)}>Rechazar</Boton>
            <Boton variante="exito" icono={<Check size={16} />} cargando={ocupado} onClick={() => resolver(true)}>Aprobar</Boton>
          </>
        ) : <Boton variante="secundario" onClick={() => setSel(null)}>Cerrar</Boton>}>
        {sel && (
          <>
            <div className="datos">
              <div className="dato"><span>Zona</span><strong>{sel.zona.nombre}</strong><Etiqueta tono={tonoRiesgo(sel.zona.nivel_riesgo)}>Riesgo {legible(sel.zona.nivel_riesgo).toLowerCase()}</Etiqueta></div>
              <div className="dato"><span>Emergencia</span><strong>{sel.emergencia.tipo}</strong></div>
              <div className="dato"><span>Registrada</span><strong>{fechaHora(sel.fecha_solicitud)}</strong><Etiqueta tono={tonoEstado(sel.estado)}>{legible(sel.estado)}</Etiqueta></div>
            </div>
            {sel.observaciones && <p className="sec" style={{ marginTop: 0 }}>{sel.observaciones}</p>}
            <table className="tabla">
              <thead><tr><th>Recurso</th><th className="num">Solicitado</th><th className="num">Asignado</th></tr></thead>
              <tbody>
                {sel.detalle_solicitud.map((d) => (
                  <tr key={d.id_detalle_solicitud}>
                    <td>{d.recurso_suministro.nombre}</td>
                    <td className="num">{numero(d.cantidad_solicitada)} {d.recurso_suministro.unidad_medida}</td>
                    <td className="num">{d.cantidad_asignada === null ? '—' : `${numero(d.cantidad_asignada)} ${d.recurso_suministro.unidad_medida}`}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            {puedeResolver && ['PENDIENTE', 'PRIORIZADA'].includes(sel.estado) && (
              <div className="formulario" style={{ marginTop: 16 }}>
                <Campo etiqueta="Prioridad" ayuda={sel.estado === 'PRIORIZADA' ? 'Sugerida por el Motor IA. Puede ajustarla.' : 'Aún no fue priorizada por el Motor IA.'}>
                  <select className="entrada" value={prioridad} onChange={(e) => setPrioridad(e.target.value)}>
                    {PRIORIDADES.map((p) => <option key={p} value={p}>{legible(p)}</option>)}
                  </select>
                </Campo>
                <div className="campo__ayuda" style={{ alignSelf: 'center' }}>Al aprobar se reserva para cada recurso la cantidad disponible en almacén.</div>
              </div>
            )}
          </>
        )}
      </Modal>
    </>
  );
}
