import { Link } from 'react-router-dom';
import { AlertOctagon, CalendarX2, ClipboardList, PackageX, Siren } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { haceTiempo, legible, numero, sumarDiasISO, tonoEstado } from '../../lib/formato';
import { Cabecera, Estado, Etiqueta, Indicador, Tarjeta, Vacio } from '../../components/ui';
import { LeyendaRiesgo, MapaZonas } from '../../components/MapaZonas';

export function PanelCoer() {
  const { perfil } = useAuth();
  const esAlmacen = perfil?.rol === 'app_enc_almacen';

  const { datos, error, cargando } = useDatos(async () => {
    const [emergencias, zonas, activas, pronostico, recursos, criticas] = await Promise.all([
      api.emergencias(true), api.zonas(), api.solicitudesActivasPorZona(), api.pronosticoStock(), api.recursos(),
      esAlmacen ? Promise.resolve([]) : api.solicitudesCriticas(),
    ]);
    return { emergencias, zonas, activas, pronostico, recursos, criticas };
  }, [esAlmacen]);

  const porZona: Record<number, number> = {};
  datos?.activas.forEach((s) => { porZona[s.id_zona] = (porZona[s.id_zona] ?? 0) + 1; });
  const enRiesgo = datos?.pronostico.filter((p) => p.nivel === 'CRITICO' || p.nivel === 'ALERTA') ?? [];
  const limite = sumarDiasISO(30);
  const porVencer = datos?.recursos.filter((r) => r.fecha_vencimiento && r.fecha_vencimiento <= limite && r.estado !== 'INACTIVO') ?? [];

  return (
    <>
      <Cabecera titulo="Panel de situación" descripcion="Estado actual de las emergencias y del abastecimiento." />
      <Estado cargando={cargando} error={error}>
        {datos && (
          <>
            <div className="rejilla rejilla--4">
              <Indicador tono="rojo" icono={<Siren size={20} />} etiqueta="Emergencias activas" valor={datos.emergencias.length} />
              <Indicador tono="azul" icono={<ClipboardList size={20} />} etiqueta="Solicitudes por atender" valor={datos.activas.length} />
              {esAlmacen
                ? <Indicador tono="ambar" icono={<CalendarX2 size={20} />} etiqueta="Por vencer en 30 días" valor={porVencer.length} />
                : <Indicador tono="ambar" icono={<AlertOctagon size={20} />} etiqueta="Críticas sin atender" valor={datos.criticas.length} detalle="Más de 4 horas" />}
              <Indicador tono="violeta" icono={<PackageX size={20} />} etiqueta="Recursos en riesgo" valor={enRiesgo.length} detalle="Se agotan en menos de 7 días" />
            </div>

            <div className="rejilla rejilla--panel mt">
              <Tarjeta titulo="Zonas afectadas" acciones={<LeyendaRiesgo />} sinPadding className="tarjeta--llena">
                <MapaZonas zonas={datos.zonas} activas={porZona} />
              </Tarjeta>

              <div className="rejilla">
                <Tarjeta titulo="Emergencias en curso">
                  <ul className="lista">
                    {datos.emergencias.map((e) => (
                      <li key={e.id_emergencia}>
                        <div><div className="fuerte">{e.tipo}</div><div className="sec">Desde {haceTiempo(e.fecha_registro)}</div></div>
                        <Etiqueta tono={tonoEstado(e.estado)}>{legible(e.estado)}</Etiqueta>
                      </li>
                    ))}
                  </ul>
                  {!datos.emergencias.length && <Vacio texto="No hay emergencias activas." />}
                </Tarjeta>

                {!esAlmacen && (
                  <Tarjeta titulo="Críticas sin atender" acciones={<Link to="/solicitudes">Ver solicitudes</Link>}>
                    {datos.criticas.length ? (
                      <ul className="lista">
                        {datos.criticas.slice(0, 5).map((c) => (
                          <li key={c.id_solicitud}>
                            <div><div className="fuerte">{c.zona}</div><div className="sec">Solicitud {c.id_solicitud} · {haceTiempo(c.fecha_solicitud)}</div></div>
                            <Etiqueta tono={tonoEstado(c.estado)}>{legible(c.estado)}</Etiqueta>
                          </li>
                        ))}
                      </ul>
                    ) : <Vacio texto="Ninguna solicitud crítica espera más de 4 horas." />}
                  </Tarjeta>
                )}
              </div>
            </div>

            <Tarjeta className="mt" titulo="Recursos que se agotarán pronto" acciones={<Link to="/inventario">Ver inventario</Link>} sinPadding>
              {enRiesgo.length ? (
                <div className="tabla-contenedor">
                  <table className="tabla">
                    <thead><tr><th>Recurso</th><th>Almacén</th><th className="num">Stock</th><th className="num">Consumo diario</th><th className="num">Días restantes</th><th>Nivel</th></tr></thead>
                    <tbody>
                      {enRiesgo.slice(0, 8).map((p) => (
                        <tr key={p.id_recurso}>
                          <td className="fuerte">{p.recurso}</td>
                          <td className="sec">{p.almacen}</td>
                          <td className="num">{numero(p.stock_actual)} {p.unidad_medida}</td>
                          <td className="num">{numero(p.consumo_diario)}</td>
                          <td className="num fuerte">{numero(p.dias_para_agotar)}</td>
                          <td><Etiqueta tono={tonoEstado(p.nivel)}>{legible(p.nivel)}</Etiqueta></td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : <Vacio texto="Ningún recurso se agotará en los próximos 7 días." />}
            </Tarjeta>
          </>
        )}
      </Estado>
    </>
  );
}
