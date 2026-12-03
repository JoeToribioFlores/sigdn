import { Link } from 'react-router-dom';
import { Activity, BadgeAlert, Moon, UserCheck } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { fecha, haceTiempo, hoyISO, legible, sumarDiasISO, tonoEstado, tonoPrioridad } from '../../lib/formato';
import { Cabecera, Estado, Etiqueta, Indicador, Tarjeta, Vacio } from '../../components/ui';

export function PanelRrhh() {
  const { datos, error, cargando } = useDatos(() => Promise.all([
    api.disponibilidadActual(), api.asignaciones(['REGISTRADA', 'APROBADA', 'EN CURSO']),
    api.certificacionesPorVencer(hoyISO(), sumarDiasISO(30)), api.modelosIA(),
  ]));
  const cuenta = (e: string) => datos?.[0].filter((p) => p.estado === e).length ?? 0;
  const ranking = datos?.[3].find((m) => m.nombre === 'ranking_personal');

  return (
    <>
      <Cabecera titulo="Panel de RR.HH." descripcion="Disponibilidad del personal e intervenciones en curso." />
      <Estado cargando={cargando} error={error}>
        {datos && (
          <>
            <div className="rejilla rejilla--4">
              <Indicador tono="verde" icono={<UserCheck size={20} />} etiqueta="Disponibles" valor={cuenta('DISPONIBLE')} />
              <Indicador tono="azul" icono={<Activity size={20} />} etiqueta="Asignados" valor={cuenta('ASIGNADO')} detalle={`${datos[1].length} intervenciones activas`} />
              <Indicador tono="ambar" icono={<Moon size={20} />} etiqueta="En descanso" valor={cuenta('DESCANSO')} detalle="Control de fatiga" />
              <Indicador tono="rojo" icono={<BadgeAlert size={20} />} etiqueta="Certificaciones por vencer" valor={datos[2].length} detalle="Próximos 30 días" />
            </div>

            <div className="rejilla rejilla--panel mt">
              <Tarjeta titulo="Intervenciones activas" acciones={<Link to="/rrhh/intervenciones">Ver todas</Link>} sinPadding>
                {datos[1].length ? (
                  <div className="tabla-contenedor">
                    <table className="tabla">
                      <thead><tr><th>Zona</th><th>Brigada</th><th className="num">Personas</th><th>Prioridad</th><th>Estado</th></tr></thead>
                      <tbody>
                        {datos[1].slice(0, 8).map((a) => (
                          <tr key={a.id_asignacion}>
                            <td><div className="fuerte">{a.zona.nombre}</div><div className="sec">{a.emergencia.tipo} · {haceTiempo(a.fecha_asignacion)}</div></td>
                            <td>{a.brigada.nombre}</td>
                            <td className="num">{a.asignacion_personal[0]?.count ?? 0}</td>
                            <td><Etiqueta tono={tonoPrioridad(a.prioridad)}>{legible(a.prioridad)}</Etiqueta></td>
                            <td><Etiqueta tono={tonoEstado(a.estado_asignacion.nombre)}>{legible(a.estado_asignacion.nombre)}</Etiqueta></td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                ) : <Vacio texto="No hay intervenciones activas." />}
              </Tarjeta>

              <div className="rejilla">
                <Tarjeta titulo="Certificaciones por vencer">
                  {datos[2].length ? (
                    <ul className="lista">
                      {datos[2].slice(0, 6).map((c, i) => (
                        <li key={i}>
                          <div><div className="fuerte">{c.personal.nombres} {c.personal.apellidos}</div><div className="sec">{c.capacitacion.nombre}</div></div>
                          <span className="sec">{fecha(c.vencimiento)}</span>
                        </li>
                      ))}
                    </ul>
                  ) : <Vacio texto="Ninguna certificación vence en 30 días." />}
                </Tarjeta>
                {ranking && (
                  <Tarjeta titulo="Motor IA de asignación">
                    <p style={{ margin: 0 }}>{ranking.algoritmo}, versión {ranking.version}.</p>
                    {ranking.metricas && (
                      <p className="sec" style={{ marginBottom: 0 }}>
                        AUC {ranking.metricas.auc} frente a {ranking.metricas.auc_linea_base} de la ponderación experta,
                        validado con {ranking.metricas.registros_prueba} intervenciones recientes.
                      </p>
                    )}
                  </Tarjeta>
                )}
              </div>
            </div>
          </>
        )}
      </Estado>
    </>
  );
}
