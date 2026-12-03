import { useMemo, useState } from 'react';
import { PackagePlus, Pencil, Plus, Search } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { fecha, legible, numero, sumarDiasISO, tonoEstado } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Tarjeta, Vacio } from '../../components/ui';

const ALMACENES = ['Almacén Central Trujillo', 'Depósito Ascope', 'Depósito Virú', 'Estación COER La Libertad'];

export function Inventario() {
  const { perfil } = useAuth();
  const edita = perfil?.rol === 'app_enc_almacen';
  const { datos, error, cargando, recargar } = useDatos(() => Promise.all([api.recursos(), api.pronosticoStock(), api.categorias()]));
  const [buscar, setBuscar] = useState('');
  const [cat, setCat] = useState('');
  const [soloAlertas, setSoloAlertas] = useState(false);
  const [editar, setEditar] = useState<Partial<api.Recurso> | null>(null);
  const [ingreso, setIngreso] = useState<{ r: api.Recurso; cantidad: string } | null>(null);
  const { ejecutar, ocupado } = useAccion();

  const pron = useMemo(() => new Map(datos?.[1].map((p) => [p.id_recurso, p])), [datos]);
  const limite = sumarDiasISO(30);
  const lista = (datos?.[0] ?? []).filter((r) => {
    if (buscar && !r.nombre.toLowerCase().includes(buscar.toLowerCase())) return false;
    if (cat && r.categoria_recurso.nombre !== cat) return false;
    if (soloAlertas) {
      const p = pron.get(r.id_recurso);
      const alerta = r.estado === 'BAJO STOCK' || r.estado === 'AGOTADO' || r.estado === 'VENCIDO'
        || p?.nivel === 'CRITICO' || p?.nivel === 'ALERTA' || (r.fecha_vencimiento && r.fecha_vencimiento <= limite);
      if (!alerta) return false;
    }
    return true;
  });

  const guardar = async () => {
    if (!editar?.nombre?.trim() || !editar.id_categoria || !editar.unidad_medida || !editar.almacen_ubicacion) return;
    if (await ejecutar(() => api.guardarRecurso(editar), 'Recurso guardado')) { setEditar(null); recargar(); }
  };
  const registrar = async () => {
    const n = Number(ingreso?.cantidad);
    if (!ingreso || !(n > 0)) return;
    if (await ejecutar(() => api.registrarIngreso(ingreso.r.id_recurso, n), 'Ingreso registrado')) { setIngreso(null); recargar(); }
  };

  return (
    <>
      <Cabecera titulo="Inventario" descripcion="Stock por almacén, alertas de stock mínimo y de vencimiento."
        acciones={edita && <Boton icono={<Plus size={17} />} onClick={() => setEditar({ unidad_medida: 'unidad', almacen_ubicacion: ALMACENES[0], stock_actual: 0, stock_minimo: 0 })}>Nuevo recurso</Boton>} />
      <div className="filtros">
        <div className="buscar"><Search size={16} /><input className="entrada" placeholder="Buscar recurso" value={buscar} onChange={(e) => setBuscar(e.target.value)} /></div>
        <select className="entrada" value={cat} onChange={(e) => setCat(e.target.value)}>
          <option value="">Todas las categorías</option>
          {datos?.[2].map((c) => <option key={c.id} value={c.nombre}>{c.nombre}</option>)}
        </select>
        <label className="chequeo"><input type="checkbox" checked={soloAlertas} onChange={(e) => setSoloAlertas(e.target.checked)} /> Solo con alerta</label>
      </div>
      <Estado cargando={cargando} error={error}>
        <Tarjeta sinPadding>
          {lista.length ? (
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Recurso</th><th>Almacén</th><th className="num">Stock</th><th className="num">Mínimo</th><th className="num">Días restantes</th><th>Vence</th><th>Estado</th>{edita && <th />}</tr></thead>
                <tbody>
                  {lista.map((r) => {
                    const p = pron.get(r.id_recurso);
                    const vence = r.fecha_vencimiento && r.fecha_vencimiento <= limite;
                    return (
                      <tr key={r.id_recurso}>
                        <td><div className="fuerte">{r.nombre}</div><div className="sec">{r.categoria_recurso.nombre}</div></td>
                        <td className="sec">{r.almacen_ubicacion}</td>
                        <td className="num fuerte">{numero(r.stock_actual)} <span className="sec">{r.unidad_medida}</span></td>
                        <td className="num sec">{numero(r.stock_minimo)}</td>
                        <td className="num">{p?.dias_para_agotar != null
                          ? <Etiqueta tono={tonoEstado(p.nivel)}>{numero(p.dias_para_agotar)}</Etiqueta> : <span className="sec">—</span>}</td>
                        <td>{r.fecha_vencimiento ? <span style={{ color: vence ? 'var(--rojo)' : undefined, fontWeight: vence ? 600 : undefined }}>{fecha(r.fecha_vencimiento)}</span> : <span className="sec">—</span>}</td>
                        <td><Etiqueta tono={tonoEstado(r.estado)}>{legible(r.estado)}</Etiqueta></td>
                        {edita && (
                          <td className="acciones">
                            <Boton variante="fantasma" className="btn--chico" icono={<PackagePlus size={15} />} onClick={() => setIngreso({ r, cantidad: '' })}>Ingreso</Boton>
                            <Boton variante="fantasma" className="btn--chico" icono={<Pencil size={15} />} onClick={() => setEditar(r)} aria-label="Editar" />
                          </td>
                        )}
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : <Vacio texto="No hay recursos que coincidan con el filtro." />}
        </Tarjeta>
        <p className="sec" style={{ marginTop: 10 }}>Días restantes: estimados por el Motor IA con el consumo de los últimos 30 días.</p>
      </Estado>

      <Modal abierto={!!editar} titulo={editar?.id_recurso ? 'Editar recurso' : 'Nuevo recurso'} onCerrar={() => setEditar(null)}
        pie={<><Boton variante="secundario" onClick={() => setEditar(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={guardar}>Guardar</Boton></>}>
        {editar && (
          <div className="formulario">
            <Campo etiqueta="Nombre" ancho="completo"><input className="entrada" maxLength={120} value={editar.nombre ?? ''} onChange={(e) => setEditar({ ...editar, nombre: e.target.value })} /></Campo>
            <Campo etiqueta="Categoría">
              <select className="entrada" value={editar.id_categoria ?? ''} onChange={(e) => setEditar({ ...editar, id_categoria: Number(e.target.value) })}>
                <option value="">Seleccione…</option>
                {datos?.[2].map((c) => <option key={c.id} value={c.id}>{c.nombre}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Unidad de medida"><input className="entrada" maxLength={20} value={editar.unidad_medida ?? ''} onChange={(e) => setEditar({ ...editar, unidad_medida: e.target.value })} /></Campo>
            <Campo etiqueta="Almacén">
              <select className="entrada" value={editar.almacen_ubicacion} onChange={(e) => setEditar({ ...editar, almacen_ubicacion: e.target.value })}>
                {[...new Set([...ALMACENES, editar.almacen_ubicacion ?? ''])].filter(Boolean).map((a) => <option key={a}>{a}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Stock mínimo"><input className="entrada" type="number" min={0} value={editar.stock_minimo ?? 0} onChange={(e) => setEditar({ ...editar, stock_minimo: Number(e.target.value) })} /></Campo>
            {!editar.id_recurso && <Campo etiqueta="Stock inicial"><input className="entrada" type="number" min={0} value={editar.stock_actual ?? 0} onChange={(e) => setEditar({ ...editar, stock_actual: Number(e.target.value) })} /></Campo>}
            <Campo etiqueta="Fecha de vencimiento"><input className="entrada" type="date" value={editar.fecha_vencimiento ?? ''} onChange={(e) => setEditar({ ...editar, fecha_vencimiento: e.target.value || null })} /></Campo>
          </div>
        )}
      </Modal>

      <Modal abierto={!!ingreso} titulo="Registrar ingreso" onCerrar={() => setIngreso(null)} ancho={420}
        pie={<><Boton variante="secundario" onClick={() => setIngreso(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={registrar}>Registrar</Boton></>}>
        {ingreso && (
          <>
            <p style={{ marginTop: 0 }}><strong>{ingreso.r.nombre}</strong><br /><span className="sec">Stock actual: {numero(ingreso.r.stock_actual)} {ingreso.r.unidad_medida}</span></p>
            <Campo etiqueta={`Cantidad recibida (${ingreso.r.unidad_medida})`}>
              <input className="entrada" type="number" min={1} step="any" autoFocus value={ingreso.cantidad} onChange={(e) => setIngreso({ ...ingreso, cantidad: e.target.value })} />
            </Campo>
          </>
        )}
      </Modal>
    </>
  );
}
