import { useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Search, Sparkles, UserPlus } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { legible, PRIORIDADES } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Aviso, Barra, Boton, Cabecera, Campo, Cargando, Estado, Tarjeta, Vacio } from '../../components/ui';

const PRIORIDAD_POR_RIESGO: Record<string, string> = { CRITICO: 'CRITICA', ALTO: 'ALTA', MEDIO: 'MEDIA', BAJO: 'BAJA' };

export function AsignarPersonal() {
  const navegar = useNavigate();
  const cat = useDatos(() => Promise.all([api.emergencias(true), api.zonas(), api.especialidades(), api.competencias(), api.turnos(), api.brigadas()]));
  const [emergencia, setEmergencia] = useState<number | ''>('');
  const [zona, setZona] = useState<number | ''>('');
  const [esp, setEsp] = useState<number[]>([]);
  const [comp, setComp] = useState<number[]>([]);
  const [turno, setTurno] = useState<number | ''>('');
  const [resultado, setResultado] = useState<{ candidatos: api.Candidato[]; excluidos: { motivo: string; cantidad: number }[] } | null>(null);
  const [elegidos, setElegidos] = useState<number[]>([]);
  const [brigada, setBrigada] = useState<number | ''>('');
  const [prioridad, setPrioridad] = useState('ALTA');
  const buscar = useAccion();
  const crear = useAccion();

  // Al elegir la emergencia se precarga el perfil sugerido (especialidad y competencias).
  useEffect(() => {
    setResultado(null);
    if (emergencia === '') return;
    api.perfilEmergencia(emergencia).then((p) => { setEsp(p?.especialidades ?? []); setComp(p?.competencias ?? []); }).catch(() => {});
  }, [emergencia]);
  useEffect(() => {
    const z = cat.datos?.[1].find((x) => x.id_zona === zona);
    if (z) setPrioridad(PRIORIDAD_POR_RIESGO[z.nivel_riesgo] ?? 'MEDIA');
    setResultado(null);
  }, [zona, cat.datos]);

  const alternar = (lista: number[], set: (v: number[]) => void, id: number) => set(lista.includes(id) ? lista.filter((x) => x !== id) : [...lista, id]);

  const consultar = () => buscar.ejecutar(async () => {
    if (emergencia === '' || zona === '') return;
    const t = turno === '' ? null : turno;
    const [candidatos, excluidos] = await Promise.all([
      api.rankingCandidatos({ emergencia, zona, especialidades: esp, competencias: comp, turno: t, limite: 15 }),
      api.elegibilidad({ emergencia, especialidades: esp, turno: t }),
    ]);
    setResultado({ candidatos, excluidos: excluidos.filter((e) => e.motivo !== 'Elegible') });
    setElegidos(candidatos.slice(0, 4).map((c) => c.id_personal));
  });

  // Brigada sugerida: la más frecuente entre los elegidos.
  const brigadaSugerida = useMemo(() => {
    const cuenta = new Map<string, number>();
    resultado?.candidatos.filter((c) => elegidos.includes(c.id_personal)).forEach((c) => c.brigadas.forEach((b) => cuenta.set(b, (cuenta.get(b) ?? 0) + 1)));
    const nombre = [...cuenta.entries()].sort((a, b) => b[1] - a[1])[0]?.[0];
    return cat.datos?.[5].find((b) => b.nombre === nombre)?.id_brigada;
  }, [resultado, elegidos, cat.datos]);
  useEffect(() => { if (brigadaSugerida) setBrigada(brigadaSugerida); }, [brigadaSugerida]);

  const confirmar = async () => {
    if (emergencia === '' || zona === '' || brigada === '' || !elegidos.length) return;
    const orden = resultado!.candidatos.filter((c) => elegidos.includes(c.id_personal)).map((c) => c.id_personal);
    const ok = await crear.ejecutar(() => api.crearAsignacion({ emergencia, zona, brigada, prioridad, personal: orden }), 'Asignación creada');
    if (ok) navegar('/rrhh/intervenciones');
  };

  return (
    <>
      <Cabecera titulo="Asignar personal" descripcion="El Motor IA recomienda al personal más idóneo; usted decide a quién asignar." />
      <Estado cargando={cat.cargando} error={cat.error}>
        {cat.datos && (
          <Tarjeta>
            <div className="formulario" style={{ gridTemplateColumns: 'repeat(3, minmax(0,1fr))' }}>
              <Campo etiqueta="Emergencia">
                <select className="entrada" value={emergencia} onChange={(e) => setEmergencia(e.target.value === '' ? '' : Number(e.target.value))}>
                  <option value="">Seleccione…</option>
                  {cat.datos[0].map((e) => <option key={e.id_emergencia} value={e.id_emergencia}>{e.tipo}</option>)}
                </select>
              </Campo>
              <Campo etiqueta="Zona">
                <select className="entrada" value={zona} onChange={(e) => setZona(e.target.value === '' ? '' : Number(e.target.value))}>
                  <option value="">Seleccione…</option>
                  {cat.datos[1].map((z) => <option key={z.id_zona} value={z.id_zona}>{z.nombre}</option>)}
                </select>
              </Campo>
              <Campo etiqueta="Turno">
                <select className="entrada" value={turno} onChange={(e) => setTurno(e.target.value === '' ? '' : Number(e.target.value))}>
                  <option value="">Cualquiera</option>
                  {cat.datos[4].map((t) => <option key={t.id} value={t.id}>{t.nombre}</option>)}
                </select>
              </Campo>
            </div>
            <div className="formulario" style={{ marginTop: 16 }}>
              <Campo etiqueta="Especialidad obligatoria">
                <div className="chips">
                  {cat.datos[2].map((e) => (
                    <button key={e.id} type="button" className={`chip ${esp.includes(e.id) ? 'chip--activo' : ''}`} onClick={() => alternar(esp, setEsp, e.id)}>{e.nombre}</button>
                  ))}
                </div>
              </Campo>
              <Campo etiqueta="Competencias deseadas">
                <div className="chips">
                  {cat.datos[3].map((c) => (
                    <button key={c.id} type="button" className={`chip ${comp.includes(c.id) ? 'chip--activo' : ''}`} onClick={() => alternar(comp, setComp, c.id)}>{c.nombre}</button>
                  ))}
                </div>
              </Campo>
            </div>
            <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 16 }}>
              <Boton icono={<Search size={16} />} cargando={buscar.ocupado} disabled={emergencia === '' || zona === ''} onClick={consultar}>Buscar candidatos</Boton>
            </div>
          </Tarjeta>
        )}
      </Estado>

      {buscar.ocupado && !resultado && <Cargando texto="El Motor IA está evaluando al personal…" />}
      {resultado && (
        <Tarjeta className="mt" sinPadding titulo={<span style={{ display: 'inline-flex', gap: 8, alignItems: 'center' }}><Sparkles size={17} /> Candidatos recomendados</span>}
          acciones={<span className="sec">{resultado.candidatos.length} elegibles</span>}>
          {resultado.excluidos.length > 0 && (
            <div style={{ padding: '12px 18px 0' }}>
              <Aviso tono="azul">
                No elegibles: {resultado.excluidos.map((e) => `${e.cantidad} por “${e.motivo.toLowerCase()}”`).join('; ')}.
              </Aviso>
            </div>
          )}
          {resultado.candidatos.length ? (
            <div className="tabla-contenedor" style={{ marginTop: 8 }}>
              <table className="tabla">
                <thead><tr><th style={{ width: 40 }} /><th>Candidato</th><th>Idoneidad</th><th>Por qué</th><th>Brigada</th></tr></thead>
                <tbody>
                  {resultado.candidatos.map((c) => (
                    <tr key={c.id_personal} className="clic" onClick={() => alternar(elegidos, setElegidos, c.id_personal)}>
                      <td><input type="checkbox" className="chequeo" checked={elegidos.includes(c.id_personal)} readOnly aria-label={`Elegir a ${c.nombre_completo}`} /></td>
                      <td><div className="fuerte">{c.nombre_completo}</div><div className="sec">{c.tipo_personal}</div></td>
                      <td><div className="puntaje"><Barra valor={c.puntaje} tono={c.puntaje >= 80 ? 'verde' : c.puntaje >= 60 ? 'azul' : 'ambar'} /><strong>{c.puntaje.toFixed(0)}</strong></div></td>
                      <td><div className="razones">{c.razones.map((r) => <span key={r} className={`razon ${r.startsWith('A considerar') ? 'razon--alerta' : ''}`}>{r}</span>)}</div></td>
                      <td className="sec">{c.brigadas.join(', ') || '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay personal elegible con estos criterios. Pruebe quitar la especialidad obligatoria o el turno." />}
          {resultado.candidatos.length > 0 && (
            <div className="barra-acciones">
              <Campo etiqueta="Brigada responsable">
                <select className="entrada" value={brigada} onChange={(e) => setBrigada(e.target.value === '' ? '' : Number(e.target.value))}>
                  <option value="">Seleccione…</option>
                  {cat.datos?.[5].filter((b) => b.estado !== 'INACTIVA').map((b) => <option key={b.id_brigada} value={b.id_brigada}>{b.nombre}</option>)}
                </select>
              </Campo>
              <Campo etiqueta="Prioridad">
                <select className="entrada" value={prioridad} onChange={(e) => setPrioridad(e.target.value)}>
                  {PRIORIDADES.map((p) => <option key={p} value={p}>{legible(p)}</option>)}
                </select>
              </Campo>
              <div style={{ marginLeft: 'auto' }}>
                <Boton variante="exito" icono={<UserPlus size={16} />} cargando={crear.ocupado} disabled={!elegidos.length || brigada === ''} onClick={confirmar}>
                  Asignar {elegidos.length} {elegidos.length === 1 ? 'persona' : 'personas'}
                </Boton>
              </div>
            </div>
          )}
        </Tarjeta>
      )}
    </>
  );
}
