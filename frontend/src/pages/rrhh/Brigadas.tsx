import { useState } from 'react';
import { Pencil, Plus, UserPlus } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { fecha, legible, tonoEstado } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Tarjeta, Vacio } from '../../components/ui';

const ROLES = ['Jefe de brigada', 'Subjefe', 'Rescatista', 'Paramédico', 'Conductor', 'Radio operador', 'Técnico de campo'];

export function Brigadas() {
  const { datos, error, cargando, recargar } = useDatos(() => Promise.all([api.brigadas(), api.personalListado()]));
  const [ver, setVer] = useState<{ id_brigada: number; nombre: string; estado: string } | null>(null);
  const [editar, setEditar] = useState<{ id_brigada?: number; nombre: string; estado: string } | null>(null);
  const [nuevoMiembro, setNuevoMiembro] = useState({ id_personal: '', rol: ROLES[2] });
  const miembros = useDatos(() => (ver ? api.miembrosBrigada(ver.id_brigada) : Promise.resolve([])), [ver?.id_brigada]);
  const { ejecutar, ocupado } = useAccion();

  const guardar = async () => {
    if (!editar?.nombre.trim()) return;
    if (await ejecutar(() => api.guardarBrigada(editar), 'Brigada guardada')) { setEditar(null); recargar(); }
  };
  const agregar = async () => {
    if (!ver || !nuevoMiembro.id_personal) return;
    const ok = await ejecutar(() => api.agregarMiembro({ id_brigada: ver.id_brigada, id_personal: Number(nuevoMiembro.id_personal), rol_brigada: nuevoMiembro.rol }), 'Integrante agregado');
    if (ok) { setNuevoMiembro({ id_personal: '', rol: ROLES[2] }); miembros.recargar(); recargar(); }
  };
  const yaEsta = new Set(miembros.datos?.map((m) => m.personal.id_personal));

  return (
    <>
      <Cabecera titulo="Brigadas" descripcion="Equipos de respuesta y sus integrantes."
        acciones={<Boton icono={<Plus size={17} />} onClick={() => setEditar({ nombre: '', estado: 'ACTIVA' })}>Nueva brigada</Boton>} />
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {datos?.[0].length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Brigada</th><th className="num">Integrantes</th><th>Estado</th><th>Creada</th><th /></tr></thead>
                <tbody>
                  {datos[0].map((b) => (
                    <tr key={b.id_brigada} className="clic" onClick={() => setVer(b)}>
                      <td className="fuerte">{b.nombre}</td>
                      <td className="num">{b.brigada_miembro[0]?.count ?? 0}</td>
                      <td><Etiqueta tono={tonoEstado(b.estado)}>{legible(b.estado)}</Etiqueta></td>
                      <td className="sec">{fecha(b.fecha_creacion)}</td>
                      <td className="acciones" onClick={(e) => e.stopPropagation()}><Boton variante="fantasma" icono={<Pencil size={15} />} onClick={() => setEditar(b)}>Editar</Boton></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay brigadas registradas." />}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!editar} titulo={editar?.id_brigada ? 'Editar brigada' : 'Nueva brigada'} onCerrar={() => setEditar(null)} ancho={460}
        pie={<><Boton variante="secundario" onClick={() => setEditar(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={guardar}>Guardar</Boton></>}>
        {editar && (
          <div className="formulario">
            <Campo etiqueta="Nombre" ancho="completo"><input className="entrada" maxLength={100} value={editar.nombre} onChange={(e) => setEditar({ ...editar, nombre: e.target.value })} /></Campo>
            <Campo etiqueta="Estado" ancho="completo">
              <select className="entrada" value={editar.estado} onChange={(e) => setEditar({ ...editar, estado: e.target.value })}>
                {['ACTIVA', 'DESPLEGADA', 'INACTIVA'].map((s) => <option key={s} value={s}>{legible(s)}</option>)}
              </select>
            </Campo>
          </div>
        )}
      </Modal>

      <Modal abierto={!!ver} titulo={ver?.nombre ?? ''} onCerrar={() => setVer(null)} ancho={620}
        pie={<Boton variante="secundario" onClick={() => setVer(null)}>Cerrar</Boton>}>
        <Estado cargando={miembros.cargando} error={miembros.error}>
          {miembros.datos?.length ? (
            <ul className="lista">
              {miembros.datos.map((m) => (
                <li key={m.id_brigada_miembro}>
                  <div><div className="fuerte">{m.personal.nombres} {m.personal.apellidos}</div><div className="sec">{m.personal.tipo_personal.nombre}</div></div>
                  <span className="sec">{m.rol_brigada}</span>
                </li>
              ))}
            </ul>
          ) : <Vacio texto="La brigada no tiene integrantes." />}
        </Estado>
        <div className="formulario" style={{ gridTemplateColumns: 'minmax(0,2fr) minmax(0,1fr) auto', alignItems: 'end', marginTop: 14 }}>
          <Campo etiqueta="Agregar integrante">
            <select className="entrada" value={nuevoMiembro.id_personal} onChange={(e) => setNuevoMiembro({ ...nuevoMiembro, id_personal: e.target.value })}>
              <option value="">Seleccione…</option>
              {datos?.[1].filter((p) => p.estado && !yaEsta.has(p.id_personal)).map((p) => <option key={p.id_personal} value={p.id_personal}>{p.apellidos}, {p.nombres} · {p.tipo_personal}</option>)}
            </select>
          </Campo>
          <Campo etiqueta="Rol">
            <select className="entrada" value={nuevoMiembro.rol} onChange={(e) => setNuevoMiembro({ ...nuevoMiembro, rol: e.target.value })}>
              {ROLES.map((r) => <option key={r}>{r}</option>)}
            </select>
          </Campo>
          <Boton icono={<UserPlus size={16} />} cargando={ocupado} disabled={!nuevoMiembro.id_personal} onClick={agregar}>Agregar</Boton>
        </div>
      </Modal>
    </>
  );
}
