import { useMemo, useState } from 'react';
import { Plus, Search } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { fecha, hoyISO, legible, tonoEstado } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Pestanas, Tarjeta, Vacio } from '../../components/ui';

const NIVELES = ['BASICO', 'INTERMEDIO', 'AVANZADO', 'EXPERTO'];
type Pest = 'especialidades' | 'competencias' | 'capacitaciones';

export function Personal() {
  const { datos, error, cargando, recargar } = useDatos(() => Promise.all([
    api.personalListado(), api.disponibilidadActual(), api.tiposPersonal(), api.especialidades(), api.competencias(), api.capacitaciones(),
  ]));
  const [buscar, setBuscar] = useState('');
  const [tipo, setTipo] = useState('');
  const [nuevo, setNuevo] = useState<Record<string, string> | null>(null);
  const [verId, setVerId] = useState<number | null>(null);
  const [pest, setPest] = useState<Pest>('especialidades');
  const [add, setAdd] = useState<Record<string, string>>({});
  const det = useDatos(() => (verId ? api.personaDetalle(verId) : Promise.resolve(null)), [verId]);
  const { ejecutar, ocupado } = useAccion();

  const estado = useMemo(() => new Map(datos?.[1].map((p) => [p.id_personal, p.estado])), [datos]);
  const lista = (datos?.[0] ?? []).filter((p) =>
    (!tipo || p.tipo_personal === tipo) &&
    (!buscar || `${p.nombres} ${p.apellidos} ${p.dni_enmascarado}`.toLowerCase().includes(buscar.toLowerCase())));

  const crear = async () => {
    if (!nuevo?.dni || !nuevo.nombres || !nuevo.apellidos || !nuevo.id_tipo_personal) return;
    if (await ejecutar(() => api.guardarPersona({ ...nuevo, id_tipo_personal: Number(nuevo.id_tipo_personal) }), 'Persona registrada')) { setNuevo(null); recargar(); }
  };
  const agregar = async () => {
    if (!verId) return;
    const fn = pest === 'especialidades'
      ? () => api.agregarEspecialidad({ id_personal: verId, id_especialidad: Number(add.id), nivel: add.nivel ?? 'BASICO', vigencia: add.fecha || null })
      : pest === 'competencias'
        ? () => api.agregarCompetencia({ id_personal: verId, id_competencia: Number(add.id), nivel: add.nivel ?? 'BASICO' })
        : () => api.agregarCapacitacion({ id_personal: verId, id_capacitacion: Number(add.id), fecha_obtencion: add.obtencion || hoyISO(), vencimiento: add.fecha || null });
    if (await ejecutar(fn, 'Registro agregado')) { setAdd({}); det.recargar(); }
  };
  const activar = async () => {
    if (!det.datos) return;
    if (await ejecutar(() => api.activarPersona(det.datos!.id_personal, !det.datos!.estado), det.datos.estado ? 'Persona desactivada' : 'Persona activada')) { det.recargar(); recargar(); }
  };

  const opciones = pest === 'especialidades' ? datos?.[3] : pest === 'competencias' ? datos?.[4] : datos?.[5];
  const p = det.datos;

  return (
    <>
      <Cabecera titulo="Personal" descripcion="Registro del personal de emergencia. El DNI se muestra enmascarado."
        acciones={<Boton icono={<Plus size={17} />} onClick={() => setNuevo({})}>Registrar persona</Boton>} />
      <div className="filtros">
        <div className="buscar"><Search size={16} /><input className="entrada" placeholder="Buscar por nombre o DNI" value={buscar} onChange={(e) => setBuscar(e.target.value)} /></div>
        <select className="entrada" value={tipo} onChange={(e) => setTipo(e.target.value)}>
          <option value="">Todos los tipos</option>
          {datos?.[2].map((t) => <option key={t.id}>{t.nombre}</option>)}
        </select>
        <span className="sec">{lista.length} personas</span>
      </div>
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {lista.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Nombre</th><th>DNI</th><th>Tipo</th><th>Situación actual</th><th>Registro</th></tr></thead>
                <tbody>
                  {lista.map((x) => (
                    <tr key={x.id_personal} className="clic" onClick={() => { setVerId(x.id_personal); setPest('especialidades'); setAdd({}); }}>
                      <td className="fuerte">{x.apellidos}, {x.nombres}</td>
                      <td className="sec">{x.dni_enmascarado}</td>
                      <td>{x.tipo_personal}</td>
                      <td>{estado.get(x.id_personal) ? <Etiqueta tono={tonoEstado(estado.get(x.id_personal))}>{legible(estado.get(x.id_personal))}</Etiqueta> : <span className="sec">Sin registro</span>}</td>
                      <td>{x.estado ? <Etiqueta tono="verde">Activo</Etiqueta> : <Etiqueta>Inactivo</Etiqueta>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay personas que coincidan." />}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!nuevo} titulo="Registrar persona" onCerrar={() => setNuevo(null)}
        pie={<><Boton variante="secundario" onClick={() => setNuevo(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={crear}>Registrar</Boton></>}>
        {nuevo && (
          <div className="formulario">
            <Campo etiqueta="Nombres"><input className="entrada" maxLength={100} value={nuevo.nombres ?? ''} onChange={(e) => setNuevo({ ...nuevo, nombres: e.target.value })} /></Campo>
            <Campo etiqueta="Apellidos"><input className="entrada" maxLength={120} value={nuevo.apellidos ?? ''} onChange={(e) => setNuevo({ ...nuevo, apellidos: e.target.value })} /></Campo>
            <Campo etiqueta="DNI o documento"><input className="entrada" maxLength={20} value={nuevo.dni ?? ''} onChange={(e) => setNuevo({ ...nuevo, dni: e.target.value.replace(/[^0-9A-Za-z]/g, '') })} /></Campo>
            <Campo etiqueta="Tipo de personal">
              <select className="entrada" value={nuevo.id_tipo_personal ?? ''} onChange={(e) => setNuevo({ ...nuevo, id_tipo_personal: e.target.value })}>
                <option value="">Seleccione…</option>
                {datos?.[2].map((t) => <option key={t.id} value={t.id}>{t.nombre}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Fecha de nacimiento"><input className="entrada" type="date" value={nuevo.fecha_nacimiento ?? ''} onChange={(e) => setNuevo({ ...nuevo, fecha_nacimiento: e.target.value })} /></Campo>
            <Campo etiqueta="Teléfono"><input className="entrada" maxLength={30} value={nuevo.telefono ?? ''} onChange={(e) => setNuevo({ ...nuevo, telefono: e.target.value })} /></Campo>
            <Campo etiqueta="Correo electrónico" ancho="completo"><input className="entrada" type="email" maxLength={120} value={nuevo.email ?? ''} onChange={(e) => setNuevo({ ...nuevo, email: e.target.value })} /></Campo>
          </div>
        )}
      </Modal>

      <Modal abierto={!!verId} titulo={p ? `${p.nombres} ${p.apellidos}` : 'Personal'} onCerrar={() => setVerId(null)} ancho={680}
        pie={<>{p && <Boton variante={p.estado ? 'peligro' : 'secundario'} cargando={ocupado} onClick={activar}>{p.estado ? 'Desactivar' : 'Activar'}</Boton>}
          <Boton variante="secundario" onClick={() => setVerId(null)}>Cerrar</Boton></>}>
        <Estado cargando={det.cargando} error={det.error}>
          {p && (
            <>
              <div className="datos">
                <div className="dato"><span>Tipo</span><strong>{p.tipo_personal.nombre}</strong></div>
                <div className="dato"><span>Teléfono</span><strong>{p.telefono ?? '—'}</strong></div>
                <div className="dato"><span>Correo</span><strong style={{ wordBreak: 'break-all' }}>{p.email ?? '—'}</strong></div>
              </div>
              <Pestanas valor={pest} onCambio={(v) => { setPest(v); setAdd({}); }} opciones={[
                { valor: 'especialidades', texto: 'Especialidades', cuenta: p.personal_especialidad.length },
                { valor: 'competencias', texto: 'Competencias', cuenta: p.personal_competencia.length },
                { valor: 'capacitaciones', texto: 'Capacitaciones', cuenta: p.personal_capacitacion.length },
              ]} />
              <ul className="lista">
                {pest === 'especialidades' && p.personal_especialidad.map((e: { id_personal_especialidad: number; nivel: string; vigencia: string | null; especialidad: { nombre: string } }) => (
                  <li key={e.id_personal_especialidad}><span className="fuerte">{e.especialidad.nombre}</span>
                    <span>{legible(e.nivel)} · <span className="sec" style={{ color: e.vigencia && e.vigencia < hoyISO() ? 'var(--rojo)' : undefined }}>{e.vigencia ? `vigente hasta ${fecha(e.vigencia)}` : 'sin vencimiento'}</span></span></li>
                ))}
                {pest === 'competencias' && p.personal_competencia.map((c: { id_personal_competencia: number; nivel: string; competencia: { nombre: string } }) => (
                  <li key={c.id_personal_competencia}><span className="fuerte">{c.competencia.nombre}</span><span>{legible(c.nivel)}</span></li>
                ))}
                {pest === 'capacitaciones' && p.personal_capacitacion.map((c: { id_personal_capacitacion: number; fecha_obtencion: string; vencimiento: string | null; capacitacion: { nombre: string } }) => (
                  <li key={c.id_personal_capacitacion}><span className="fuerte">{c.capacitacion.nombre}</span>
                    <span className="sec" style={{ color: c.vencimiento && c.vencimiento < hoyISO() ? 'var(--rojo)' : undefined }}>{fecha(c.fecha_obtencion)} – {c.vencimiento ? fecha(c.vencimiento) : 'sin vencimiento'}</span></li>
                ))}
              </ul>
              <div className="formulario" style={{ gridTemplateColumns: 'minmax(0,2fr) minmax(0,1fr) minmax(0,1fr) auto', alignItems: 'end', marginTop: 14 }}>
                <Campo etiqueta="Agregar">
                  <select className="entrada" value={add.id ?? ''} onChange={(e) => setAdd({ ...add, id: e.target.value })}>
                    <option value="">Seleccione…</option>
                    {opciones?.map((o) => <option key={o.id} value={o.id}>{o.nombre}</option>)}
                  </select>
                </Campo>
                {pest === 'capacitaciones'
                  ? <Campo etiqueta="Obtenida"><input className="entrada" type="date" value={add.obtencion ?? ''} onChange={(e) => setAdd({ ...add, obtencion: e.target.value })} /></Campo>
                  : <Campo etiqueta="Nivel"><select className="entrada" value={add.nivel ?? 'BASICO'} onChange={(e) => setAdd({ ...add, nivel: e.target.value })}>{NIVELES.map((n) => <option key={n} value={n}>{legible(n)}</option>)}</select></Campo>}
                {pest !== 'competencias'
                  ? <Campo etiqueta="Vence"><input className="entrada" type="date" value={add.fecha ?? ''} onChange={(e) => setAdd({ ...add, fecha: e.target.value })} /></Campo>
                  : <span />}
                <Boton cargando={ocupado} disabled={!add.id} onClick={agregar}>Agregar</Boton>
              </div>
            </>
          )}
        </Estado>
      </Modal>
    </>
  );
}
