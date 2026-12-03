import { useMemo, useState } from 'react';
import { Ban, Send, Truck } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { aInputFechaHora, fechaHora, haceTiempo, legible, numero, tonoEstado, tonoPrioridad, tonoRiesgo } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Aviso, Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Pestanas, Tarjeta, Vacio } from '../../components/ui';

type Vista = 'despachar' | 'curso' | 'cerradas';
type Programar = { sol: api.Solicitud; dist?: api.Distribucion; asignacion: string; fecha: string; ruta: string; riesgo: boolean };

export function Distribuciones() {
  const { perfil } = useAuth();
  const edita = perfil?.rol === 'app_coord_logistico';
  const [vista, setVista] = useState<Vista>('despachar');
  const { datos, error, cargando, recargar } = useDatos(async () => {
    const [d, s] = await Promise.all([api.distribuciones(), api.solicitudes(['APROBADA'])]);
    return [d, await api.brigadasDeDistribucion(d.map((x) => x.id_distribucion)), s] as const;
  });
  const [prog, setProg] = useState<Programar | null>(null);
  const asig = useDatos(() => (prog ? api.asignacionesParaSolicitud(prog.sol.id_solicitud) : Promise.resolve([])), [prog?.sol.id_solicitud]);
  const { ejecutar, ocupado } = useAccion();

  const brigada = useMemo(() => new Map(datos?.[1].map((b) => [b.id_distribucion, b.brigada])), [datos]);
  const dist = datos?.[0] ?? [];
  const conDistribucion = new Set(dist.filter((d) => d.estado !== 'ANULADA').map((d) => d.id_solicitud));
  const porDespachar = (datos?.[2] ?? []).filter((s) => !conDistribucion.has(s.id_solicitud));
  const enCurso = dist.filter((d) => ['PROGRAMADA', 'EN TRANSITO', 'INCIDENCIA'].includes(d.estado));
  const cerradas = dist.filter((d) => ['ENTREGADA', 'ANULADA'].includes(d.estado));
  const riesgoAlto = (r?: string) => r === 'ALTO' || r === 'CRITICO';

  const abrir = (sol: api.Solicitud, d?: api.Distribucion) => setProg({
    sol, dist: d, asignacion: d?.id_asignacion ? String(d.id_asignacion) : '', fecha: aInputFechaHora(new Date()),
    ruta: d?.ruta_asignada ?? `Almacén Central Trujillo → ${sol.zona.nombre}`, riesgo: d?.aprobacion_riesgo ?? false,
  });

  const guardar = async (despachar: boolean) => {
    if (!prog) return;
    const idAsig = prog.asignacion ? Number(prog.asignacion) : null;
    const cuerpo = {
      id_asignacion: idAsig, fecha_programada: new Date(prog.fecha).toISOString(), ruta_asignada: prog.ruta,
      aprobacion_riesgo: prog.riesgo, estado: despachar ? 'EN TRANSITO' : 'PROGRAMADA',
    };
    const ok = await ejecutar(
      () => (prog.dist ? api.actualizarDistribucion(prog.dist.id_distribucion, cuerpo) : api.crearDistribucion({ id_solicitud: prog.sol.id_solicitud, ...cuerpo })),
      despachar ? 'Distribución despachada' : 'Distribución programada',
    );
    if (ok) { setProg(null); recargar(); }
  };
  const anular = async (d: api.Distribucion) => {
    if (await ejecutar(() => api.actualizarDistribucion(d.id_distribucion, { estado: 'ANULADA' }), 'Distribución anulada')) recargar();
  };

  const tablaDist = (l: api.Distribucion[], acciones: boolean) => l.length ? (
    <div className="tabla-contenedor">
      <table className="tabla">
        <thead><tr><th>N.º</th><th>Destino</th><th>Brigada</th><th>Programada</th><th>Entrega</th><th>Estado</th>{acciones && <th />}</tr></thead>
        <tbody>
          {l.map((d) => (
            <tr key={d.id_distribucion}>
              <td className="sec">{d.id_distribucion}</td>
              <td><div className="fuerte">{d.solicitud.zona.nombre}</div><div className="sec">{d.solicitud.emergencia.tipo}</div></td>
              <td>{brigada.get(d.id_distribucion) ?? <span className="sec">Sin asignar</span>}</td>
              <td className="sec">{fechaHora(d.fecha_programada)}</td>
              <td className="sec">{fechaHora(d.fecha_entrega_real)}</td>
              <td><Etiqueta tono={tonoEstado(d.estado)}>{legible(d.estado)}</Etiqueta></td>
              {acciones && (
                <td className="acciones">
                  {d.estado === 'PROGRAMADA' && (
                    <Boton variante="fantasma" className="btn--chico" icono={<Send size={15} />}
                      onClick={() => { const s = { id_solicitud: d.id_solicitud, zona: d.solicitud.zona, emergencia: d.solicitud.emergencia } as api.Solicitud; abrir(s, d); }}>Despachar</Boton>
                  )}
                  <Boton variante="fantasma" className="btn--chico" icono={<Ban size={15} />} onClick={() => anular(d)}>Anular</Boton>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  ) : <Vacio texto="No hay distribuciones en esta vista." />;

  return (
    <>
      <Cabecera titulo="Distribuciones" descripcion="Despacho de solicitudes aprobadas con una brigada asignada por RR.HH." />
      <Pestanas valor={vista} onCambio={setVista} opciones={[
        { valor: 'despachar', texto: 'Por despachar', cuenta: porDespachar.length },
        { valor: 'curso', texto: 'En curso', cuenta: enCurso.length },
        { valor: 'cerradas', texto: 'Cerradas' },
      ]} />
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {vista === 'despachar' && (porDespachar.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Solicitud</th><th>Destino</th><th>Recursos</th><th>Prioridad</th><th>Aprobada</th>{edita && <th />}</tr></thead>
                <tbody>
                  {porDespachar.map((s) => (
                    <tr key={s.id_solicitud}>
                      <td className="sec">{s.id_solicitud}</td>
                      <td><div className="fuerte">{s.zona.nombre}</div><div className="sec">{s.emergencia.tipo}</div></td>
                      <td className="sec">{s.detalle_solicitud.map((d) => `${d.recurso_suministro.nombre} (${numero(d.cantidad_asignada ?? d.cantidad_solicitada)})`).join(', ')}</td>
                      <td><Etiqueta tono={tonoPrioridad(s.nivel_prioridad)}>{legible(s.nivel_prioridad)}</Etiqueta></td>
                      <td className="sec">{haceTiempo(s.fecha_solicitud)}</td>
                      {edita && <td className="acciones"><Boton className="btn--chico" icono={<Truck size={15} />} onClick={() => abrir(s)}>Programar</Boton></td>}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay solicitudes aprobadas pendientes de despacho." />)}
          {vista === 'curso' && tablaDist(enCurso, edita)}
          {vista === 'cerradas' && tablaDist(cerradas, false)}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!prog} titulo={`Despacho a ${prog?.sol.zona.nombre ?? ''}`} onCerrar={() => setProg(null)} ancho={600}
        pie={prog && (
          <>
            <Boton variante="secundario" cargando={ocupado} onClick={() => guardar(false)}>Solo programar</Boton>
            <Boton icono={<Send size={16} />} cargando={ocupado}
              disabled={!prog.asignacion || (riesgoAlto(prog.sol.zona.nivel_riesgo) && !prog.riesgo)} onClick={() => guardar(true)}>Despachar ahora</Boton>
          </>
        )}>
        {prog && (
          <div className="formulario">
            <Campo etiqueta="Brigada (asignación de RR.HH.)" ancho="completo"
              ayuda="Solo se muestran asignaciones activas de la misma emergencia y zona.">
              <Estado cargando={asig.cargando} error={asig.error}>
                {asig.datos?.length ? (
                  <select className="entrada" value={prog.asignacion} onChange={(e) => setProg({ ...prog, asignacion: e.target.value })}>
                    <option value="">Seleccione…</option>
                    {asig.datos.map((a) => <option key={a.id_asignacion} value={a.id_asignacion}>{a.brigada} · {a.integrantes} integrantes · {legible(a.estado)}</option>)}
                  </select>
                ) : <Aviso tono="ambar">RR.HH. aún no asignó personal a esta zona. Puede programar el despacho y asignar la brigada después.</Aviso>}
              </Estado>
            </Campo>
            <Campo etiqueta="Fecha programada"><input className="entrada" type="datetime-local" value={prog.fecha} onChange={(e) => setProg({ ...prog, fecha: e.target.value })} /></Campo>
            <Campo etiqueta="Riesgo de la zona"><div style={{ paddingTop: 8 }}><Etiqueta tono={tonoRiesgo(prog.sol.zona.nivel_riesgo)}>{legible(prog.sol.zona.nivel_riesgo)}</Etiqueta></div></Campo>
            <Campo etiqueta="Ruta" ancho="completo"><input className="entrada" maxLength={255} value={prog.ruta} onChange={(e) => setProg({ ...prog, ruta: e.target.value })} /></Campo>
            {riesgoAlto(prog.sol.zona.nivel_riesgo) && (
              <label className="chequeo campo--completo">
                <input type="checkbox" checked={prog.riesgo} onChange={(e) => setProg({ ...prog, riesgo: e.target.checked })} />
                Confirmo que la ruta fue evaluada y es segura para la brigada (zona de riesgo alto).
              </label>
            )}
          </div>
        )}
      </Modal>
    </>
  );
}
