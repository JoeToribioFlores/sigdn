import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Plus, Send, Trash2 } from 'lucide-react';
import * as api from '../../lib/api';
import { useAuth } from '../../lib/auth';
import { useDatos } from '../../lib/useDatos';
import { useAccion } from '../../components/avisos';
import { Aviso, Boton, Cabecera, Campo, Estado, Tarjeta } from '../../components/ui';

type Linea = { id_recurso: number | ''; cantidad: string };

export function NuevaSolicitud() {
  const { perfil } = useAuth();
  const navegar = useNavigate();
  const { datos, error, cargando } = useDatos(() => Promise.all([api.zonas(), api.emergencias(true), api.recursos()]));
  const [emergencia, setEmergencia] = useState<number | ''>('');
  const [obs, setObs] = useState('');
  const [lineas, setLineas] = useState<Linea[]>([{ id_recurso: '', cantidad: '' }]);
  const { ejecutar, ocupado } = useAccion();

  const zona = datos?.[0].find((z) => z.id_zona === perfil?.idZona);
  const recursos = (datos?.[2] ?? []).filter((r) => r.estado !== 'INACTIVO' && r.estado !== 'VENCIDO');
  const categorias = [...new Set(recursos.map((r) => r.categoria_recurso.nombre))];
  const validas = lineas.filter((l) => l.id_recurso !== '' && Number(l.cantidad) > 0);
  const repetidos = new Set(validas.map((l) => l.id_recurso)).size !== validas.length;

  const cambiar = (i: number, c: Partial<Linea>) => setLineas(lineas.map((l, j) => (j === i ? { ...l, ...c } : l)));

  const enviar = async () => {
    if (!zona || emergencia === '' || !validas.length || repetidos) return;
    const ok = await ejecutar(() => api.crearSolicitud({
      id_zona: zona.id_zona, id_emergencia: Number(emergencia), observaciones: obs.trim(),
      lineas: validas.map((l) => ({ id_recurso: Number(l.id_recurso), cantidad: Number(l.cantidad) })),
    }), 'Solicitud registrada. El Motor IA la priorizará.');
    if (ok) navegar('/solicitudes');
  };

  return (
    <>
      <Cabecera titulo="Nueva solicitud" descripcion="Registre los recursos que necesita su zona." />
      <Estado cargando={cargando} error={error}>
        {!zona ? (
          <Aviso tono="ambar">Su usuario no tiene una zona asignada. Solicite al administrador que registre su zona (app_metadata.id_zona).</Aviso>
        ) : (
          <Tarjeta>
            <div className="formulario">
              <Campo etiqueta="Zona"><input className="entrada" value={zona.nombre} disabled /></Campo>
              <Campo etiqueta="Emergencia">
                <select className="entrada" value={emergencia} onChange={(e) => setEmergencia(e.target.value === '' ? '' : Number(e.target.value))}>
                  <option value="">Seleccione…</option>
                  {datos?.[1].map((e) => <option key={e.id_emergencia} value={e.id_emergencia}>{e.tipo}</option>)}
                </select>
              </Campo>
            </div>

            <h3 style={{ fontSize: 15, margin: '22px 0 10px', color: 'var(--azul-900)' }}>Recursos</h3>
            {lineas.map((l, i) => {
              const rec = recursos.find((r) => r.id_recurso === l.id_recurso);
              return (
                <div key={i} className="formulario" style={{ gridTemplateColumns: 'minmax(0,2fr) minmax(0,1fr) auto', alignItems: 'end', marginBottom: 10 }}>
                  <Campo etiqueta={i === 0 ? 'Recurso' : ''}>
                    <select className="entrada" value={l.id_recurso} onChange={(e) => cambiar(i, { id_recurso: e.target.value === '' ? '' : Number(e.target.value) })}>
                      <option value="">Seleccione…</option>
                      {categorias.map((c) => (
                        <optgroup key={c} label={c}>
                          {recursos.filter((r) => r.categoria_recurso.nombre === c).map((r) => <option key={r.id_recurso} value={r.id_recurso}>{r.nombre}</option>)}
                        </optgroup>
                      ))}
                    </select>
                  </Campo>
                  <Campo etiqueta={i === 0 ? 'Cantidad' : ''}>
                    <input className="entrada" type="number" min={1} step="any" placeholder={rec?.unidad_medida ?? ''} value={l.cantidad}
                      onChange={(e) => cambiar(i, { cantidad: e.target.value })} />
                  </Campo>
                  <button className="icono-btn" style={{ marginBottom: 2 }} aria-label="Quitar" disabled={lineas.length === 1}
                    onClick={() => setLineas(lineas.filter((_, j) => j !== i))}><Trash2 size={17} /></button>
                </div>
              );
            })}
            <Boton variante="fantasma" icono={<Plus size={16} />} onClick={() => setLineas([...lineas, { id_recurso: '', cantidad: '' }])}>Agregar recurso</Boton>
            {repetidos && <div style={{ marginTop: 10 }}><Aviso tono="ambar">Hay recursos repetidos; combine las cantidades en una sola línea.</Aviso></div>}

            <div style={{ marginTop: 18 }}>
              <Campo etiqueta="Observaciones (opcional)" ancho="completo">
                <textarea className="entrada" maxLength={255} value={obs} onChange={(e) => setObs(e.target.value)}
                  placeholder="Ejemplo: acceso restringido por bloqueo de vía" />
              </Campo>
            </div>
            <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 18 }}>
              <Boton icono={<Send size={16} />} cargando={ocupado} disabled={emergencia === '' || !validas.length || repetidos} onClick={enviar}>Registrar solicitud</Boton>
            </div>
          </Tarjeta>
        )}
      </Estado>
    </>
  );
}
