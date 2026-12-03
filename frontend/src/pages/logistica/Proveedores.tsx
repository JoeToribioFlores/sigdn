import { useState } from 'react';
import { Pencil, Plus, Search } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { legible, numero, tonoEstado } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Aviso, Barra, Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Tarjeta, Vacio } from '../../components/ui';

const TIPOS = ['Alimentos', 'Agua', 'Medicinas', 'Refugio', 'Herramientas'];
const rucValido = (r: string) => /^(10|15|17|20)\d{9}$/.test(r);

export function Proveedores() {
  const { perfil } = useAuth();
  const edita = perfil?.rol === 'app_coord_logistico';
  const { datos, error, cargando, recargar } = useDatos(() => Promise.all([api.proveedores(), api.recursos()]));
  const [buscar, setBuscar] = useState('');
  const [editar, setEditar] = useState<Partial<api.Proveedor> | null>(null);
  const [ver, setVer] = useState<api.Proveedor | null>(null);
  const [nuevo, setNuevo] = useState({ id_recurso: '', precio: '', tiempo: '' });
  const recursosProv = useDatos(() => (ver ? api.recursosDeProveedor(ver.id_proveedor) : Promise.resolve([])), [ver?.id_proveedor]);
  const { ejecutar, ocupado } = useAccion();

  const lista = (datos?.[0] ?? []).filter((p) => !buscar || p.razon_social.toLowerCase().includes(buscar.toLowerCase()) || p.ruc.includes(buscar));
  const rucMal = !!editar?.ruc && !rucValido(editar.ruc);

  const guardar = async () => {
    if (!editar?.razon_social?.trim() || !editar.ruc || rucMal || !editar.tipo_proveedor) return;
    if (await ejecutar(() => api.guardarProveedor(editar), 'Proveedor guardado')) { setEditar(null); recargar(); }
  };
  const agregar = async () => {
    if (!ver || !nuevo.id_recurso) return;
    const ok = await ejecutar(() => api.agregarRecursoProveedor({
      id_proveedor: ver.id_proveedor, id_recurso: Number(nuevo.id_recurso),
      precio_referencial: nuevo.precio ? Number(nuevo.precio) : null, tiempo_entrega_pactado: nuevo.tiempo ? Number(nuevo.tiempo) : null,
    }), 'Recurso vinculado');
    if (ok) { setNuevo({ id_recurso: '', precio: '', tiempo: '' }); recursosProv.recargar(); }
  };

  return (
    <>
      <Cabecera titulo="Proveedores" descripcion="Catálogo de proveedores y su confiabilidad (calificación de 0 a 5)."
        acciones={edita && <Boton icono={<Plus size={17} />} onClick={() => setEditar({ tipo_proveedor: TIPOS[0], tiempo_entrega_promedio: 24, calificacion: 0, estado: 'ACTIVO' })}>Nuevo proveedor</Boton>} />
      <div className="filtros">
        <div className="buscar"><Search size={16} /><input className="entrada" placeholder="Buscar por razón social o RUC" value={buscar} onChange={(e) => setBuscar(e.target.value)} /></div>
      </div>
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {lista.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Proveedor</th><th>RUC</th><th>Rubro</th><th className="num">Entrega promedio</th><th>Calificación</th><th>Estado</th>{edita && <th />}</tr></thead>
                <tbody>
                  {lista.map((p) => (
                    <tr key={p.id_proveedor} className="clic" onClick={() => setVer(p)}>
                      <td className="fuerte">{p.razon_social}</td>
                      <td className="sec">{p.ruc}</td>
                      <td>{p.tipo_proveedor}</td>
                      <td className="num">{p.tiempo_entrega_promedio} h</td>
                      <td><div className="puntaje"><Barra valor={(Number(p.calificacion) / 5) * 100} tono={p.calificacion >= 4 ? 'verde' : p.calificacion >= 3 ? 'azul' : 'ambar'} /><strong>{Number(p.calificacion).toFixed(1)}</strong></div></td>
                      <td><Etiqueta tono={tonoEstado(p.estado)}>{legible(p.estado)}</Etiqueta></td>
                      {edita && <td className="acciones" onClick={(e) => e.stopPropagation()}><Boton variante="fantasma" icono={<Pencil size={15} />} onClick={() => setEditar(p)}>Editar</Boton></td>}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay proveedores que coincidan." />}
        </Tarjeta>
      </Estado>

      <Modal abierto={!!editar} titulo={editar?.id_proveedor ? 'Editar proveedor' : 'Nuevo proveedor'} onCerrar={() => setEditar(null)}
        pie={<><Boton variante="secundario" onClick={() => setEditar(null)}>Cancelar</Boton><Boton cargando={ocupado} disabled={rucMal} onClick={guardar}>Guardar</Boton></>}>
        {editar && (
          <div className="formulario">
            <Campo etiqueta="Razón social" ancho="completo"><input className="entrada" maxLength={150} value={editar.razon_social ?? ''} onChange={(e) => setEditar({ ...editar, razon_social: e.target.value })} /></Campo>
            <Campo etiqueta="RUC" ayuda={rucMal ? 'Debe tener 11 dígitos y empezar con 10, 15, 17 o 20.' : undefined}>
              <input className="entrada" inputMode="numeric" maxLength={11} value={editar.ruc ?? ''} onChange={(e) => setEditar({ ...editar, ruc: e.target.value.replace(/\D/g, '') })} />
            </Campo>
            <Campo etiqueta="Rubro">
              <select className="entrada" value={editar.tipo_proveedor} onChange={(e) => setEditar({ ...editar, tipo_proveedor: e.target.value })}>
                {TIPOS.map((t) => <option key={t}>{t}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Tiempo de entrega promedio (horas)"><input className="entrada" type="number" min={0} value={editar.tiempo_entrega_promedio ?? 0} onChange={(e) => setEditar({ ...editar, tiempo_entrega_promedio: Number(e.target.value) })} /></Campo>
            <Campo etiqueta="Calificación (0 a 5)"><input className="entrada" type="number" min={0} max={5} step={0.1} value={editar.calificacion ?? 0} onChange={(e) => setEditar({ ...editar, calificacion: Number(e.target.value) })} /></Campo>
            <Campo etiqueta="Estado">
              <select className="entrada" value={editar.estado} onChange={(e) => setEditar({ ...editar, estado: e.target.value })}>
                <option value="ACTIVO">Activo</option><option value="INACTIVO">Inactivo</option>
              </select>
            </Campo>
          </div>
        )}
      </Modal>

      <Modal abierto={!!ver} titulo={ver?.razon_social ?? ''} onCerrar={() => setVer(null)} ancho={640}
        pie={<Boton variante="secundario" onClick={() => setVer(null)}>Cerrar</Boton>}>
        {ver && (
          <>
            <div className="datos">
              <div className="dato"><span>RUC</span><strong>{ver.ruc}</strong></div>
              <div className="dato"><span>Rubro</span><strong>{ver.tipo_proveedor}</strong></div>
              <div className="dato"><span>Calificación</span><strong>{Number(ver.calificacion).toFixed(2)} / 5</strong></div>
            </div>
            <h3 style={{ fontSize: 15, margin: '4px 0 8px' }}>Recursos que provee</h3>
            <Estado cargando={recursosProv.cargando} error={recursosProv.error}>
              {recursosProv.datos?.length ? (
                <table className="tabla">
                  <thead><tr><th>Recurso</th><th className="num">Precio ref.</th><th className="num">Entrega pactada</th><th>Estado</th></tr></thead>
                  <tbody>
                    {recursosProv.datos.map((r) => (
                      <tr key={r.id_recurso_proveedor}>
                        <td>{r.recurso_suministro.nombre}</td>
                        <td className="num">{r.precio_referencial != null ? `S/ ${numero(r.precio_referencial)}` : '—'}</td>
                        <td className="num">{r.tiempo_entrega_pactado != null ? `${r.tiempo_entrega_pactado} h` : '—'}</td>
                        <td><Etiqueta tono={tonoEstado(r.estado)}>{legible(r.estado)}</Etiqueta></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : <Aviso tono="azul">Este proveedor aún no tiene recursos vinculados.</Aviso>}
            </Estado>
            {edita && (
              <div className="formulario" style={{ gridTemplateColumns: 'minmax(0,2fr) minmax(0,1fr) minmax(0,1fr) auto', alignItems: 'end', marginTop: 16 }}>
                <Campo etiqueta="Vincular recurso">
                  <select className="entrada" value={nuevo.id_recurso} onChange={(e) => setNuevo({ ...nuevo, id_recurso: e.target.value })}>
                    <option value="">Seleccione…</option>
                    {datos?.[1].map((r) => <option key={r.id_recurso} value={r.id_recurso}>{r.nombre}</option>)}
                  </select>
                </Campo>
                <Campo etiqueta="Precio (S/)"><input className="entrada" type="number" min={0} step="0.01" value={nuevo.precio} onChange={(e) => setNuevo({ ...nuevo, precio: e.target.value })} /></Campo>
                <Campo etiqueta="Entrega (h)"><input className="entrada" type="number" min={1} value={nuevo.tiempo} onChange={(e) => setNuevo({ ...nuevo, tiempo: e.target.value })} /></Campo>
                <Boton cargando={ocupado} disabled={!nuevo.id_recurso} onClick={agregar}>Vincular</Boton>
              </div>
            )}
          </>
        )}
      </Modal>
    </>
  );
}
