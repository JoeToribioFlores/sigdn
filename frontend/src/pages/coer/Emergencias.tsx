import { useState } from 'react';
import { Pencil, Plus } from 'lucide-react';
import * as api from '../../lib/api';
import { useDatos } from '../../lib/useDatos';
import { fecha, legible, numero, tonoEstado, tonoRiesgo } from '../../lib/formato';
import { useAccion } from '../../components/avisos';
import { Boton, Cabecera, Campo, Estado, Etiqueta, Modal, Pestanas, Tarjeta } from '../../components/ui';

const SEVERIDADES = ['BAJO', 'MEDIO', 'ALTO', 'MUY ALTO', 'CRITICO'];
const ESTADOS = ['ACTIVA', 'EN ATENCION', 'CONTROLADA', 'CERRADA'];
const RIESGOS = ['BAJO', 'MEDIO', 'ALTO', 'CRITICO'];

export function Emergencias() {
  const [pestana, setPestana] = useState<'emergencias' | 'zonas'>('emergencias');
  const { datos, error, cargando, recargar } = useDatos(() => Promise.all([api.emergencias(), api.zonas()]));
  const [emg, setEmg] = useState<Partial<api.Emergencia> | null>(null);
  const [zona, setZona] = useState<Partial<api.Zona> | null>(null);
  const { ejecutar, ocupado } = useAccion();

  const guardarEmg = async () => {
    if (!emg?.tipo?.trim()) return;
    if (await ejecutar(() => api.guardarEmergencia(emg), 'Emergencia guardada')) { setEmg(null); recargar(); }
  };
  const guardarZona = async () => {
    if (!zona?.nombre?.trim()) return;
    if (await ejecutar(() => api.guardarZona(zona), 'Zona guardada')) { setZona(null); recargar(); }
  };

  return (
    <>
      <Cabecera titulo="Emergencias y zonas" descripcion="Declaración de emergencias y nivel de riesgo de cada zona."
        acciones={pestana === 'emergencias'
          ? <Boton icono={<Plus size={17} />} onClick={() => setEmg({ nivel_severidad: 'ALTO', estado: 'ACTIVA' })}>Declarar emergencia</Boton>
          : <Boton icono={<Plus size={17} />} onClick={() => setZona({ nivel_riesgo: 'MEDIO' })}>Nueva zona</Boton>} />
      <Pestanas valor={pestana} onCambio={setPestana}
        opciones={[{ valor: 'emergencias', texto: 'Emergencias' }, { valor: 'zonas', texto: 'Zonas' }]} />
      <Estado cargando={cargando} error={error}>
        {datos && pestana === 'emergencias' && (
          <Tarjeta sinPadding>
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Emergencia</th><th>Severidad</th><th>Estado</th><th>Registro</th><th /></tr></thead>
                <tbody>
                  {datos[0].map((e) => (
                    <tr key={e.id_emergencia}>
                      <td className="fuerte">{e.tipo}</td>
                      <td><Etiqueta tono={tonoRiesgo(e.nivel_severidad)}>{legible(e.nivel_severidad)}</Etiqueta></td>
                      <td><Etiqueta tono={tonoEstado(e.estado)}>{legible(e.estado)}</Etiqueta></td>
                      <td className="sec">{fecha(e.fecha_registro)}</td>
                      <td className="acciones"><Boton variante="fantasma" icono={<Pencil size={15} />} onClick={() => setEmg(e)}>Editar</Boton></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Tarjeta>
        )}
        {datos && pestana === 'zonas' && (
          <Tarjeta sinPadding>
            <div className="tabla-contenedor">
              <table className="tabla">
                <thead><tr><th>Zona</th><th>Riesgo</th><th className="num">Población afectada</th><th>Coordenadas</th><th /></tr></thead>
                <tbody>
                  {datos[1].map((z) => (
                    <tr key={z.id_zona}>
                      <td className="fuerte">{z.nombre}</td>
                      <td><Etiqueta tono={tonoRiesgo(z.nivel_riesgo)}>{legible(z.nivel_riesgo)}</Etiqueta></td>
                      <td className="num">{numero(z.poblacion_afectada)}</td>
                      <td className="sec">{z.coordenadas ?? '—'}</td>
                      <td className="acciones"><Boton variante="fantasma" icono={<Pencil size={15} />} onClick={() => setZona(z)}>Editar</Boton></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Tarjeta>
        )}
      </Estado>

      <Modal abierto={!!emg} titulo={emg?.id_emergencia ? 'Editar emergencia' : 'Declarar emergencia'} onCerrar={() => setEmg(null)}
        pie={<><Boton variante="secundario" onClick={() => setEmg(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={guardarEmg}>Guardar</Boton></>}>
        {emg && (
          <div className="formulario">
            <Campo etiqueta="Tipo y lugar" ancho="completo" ayuda="Ejemplo: Inundación – Río Chicama">
              <input className="entrada" value={emg.tipo ?? ''} maxLength={100} onChange={(e) => setEmg({ ...emg, tipo: e.target.value })} />
            </Campo>
            <Campo etiqueta="Severidad">
              <select className="entrada" value={emg.nivel_severidad} onChange={(e) => setEmg({ ...emg, nivel_severidad: e.target.value })}>
                {SEVERIDADES.map((s) => <option key={s} value={s}>{legible(s)}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Estado">
              <select className="entrada" value={emg.estado} onChange={(e) => setEmg({ ...emg, estado: e.target.value })}>
                {ESTADOS.map((s) => <option key={s} value={s}>{legible(s)}</option>)}
              </select>
            </Campo>
          </div>
        )}
      </Modal>

      <Modal abierto={!!zona} titulo={zona?.id_zona ? 'Editar zona' : 'Nueva zona'} onCerrar={() => setZona(null)}
        pie={<><Boton variante="secundario" onClick={() => setZona(null)}>Cancelar</Boton><Boton cargando={ocupado} onClick={guardarZona}>Guardar</Boton></>}>
        {zona && (
          <div className="formulario">
            <Campo etiqueta="Nombre" ancho="completo">
              <input className="entrada" value={zona.nombre ?? ''} maxLength={120} onChange={(e) => setZona({ ...zona, nombre: e.target.value })} />
            </Campo>
            <Campo etiqueta="Nivel de riesgo">
              <select className="entrada" value={zona.nivel_riesgo} onChange={(e) => setZona({ ...zona, nivel_riesgo: e.target.value })}>
                {RIESGOS.map((s) => <option key={s} value={s}>{legible(s)}</option>)}
              </select>
            </Campo>
            <Campo etiqueta="Población afectada">
              <input className="entrada" type="number" min={0} value={zona.poblacion_afectada ?? ''}
                onChange={(e) => setZona({ ...zona, poblacion_afectada: e.target.value === '' ? null : Number(e.target.value) })} />
            </Campo>
            <Campo etiqueta="Coordenadas" ancho="completo" ayuda="Latitud, longitud. Ejemplo: -8.1116, -79.0288">
              <input className="entrada" value={zona.coordenadas ?? ''} onChange={(e) => setZona({ ...zona, coordenadas: e.target.value })} />
            </Campo>
          </div>
        )}
      </Modal>
    </>
  );
}
