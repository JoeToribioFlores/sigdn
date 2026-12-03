import { CircleMarker, MapContainer, TileLayer, Tooltip } from 'react-leaflet';
import type { Zona } from '../lib/api';
import { legible } from '../lib/formato';

const COLOR: Record<string, string> = { CRITICO: '#b42318', ALTO: '#d38a12', MEDIO: '#1f5a94', BAJO: '#127a3f' };

export function coordenadas(z: { coordenadas: string | null }): [number, number] | null {
  const p = z.coordenadas?.split(',').map((v) => Number(v.trim()));
  return p && p.length === 2 && p.every((n) => Number.isFinite(n)) ? [p[0], p[1]] : null;
}

/** Zonas de La Libertad: color por nivel de riesgo, tamaño por solicitudes activas. */
export function MapaZonas({ zonas, activas }: { zonas: Zona[]; activas: Record<number, number> }) {
  return (
    <>
      <MapContainer center={[-7.95, -78.85]} zoom={8} scrollWheelZoom={false} className="mapa">
        <TileLayer attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
          url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png" />
        {zonas.map((z) => {
          const c = coordenadas(z);
          if (!c) return null;
          const n = activas[z.id_zona] ?? 0;
          return (
            <CircleMarker key={z.id_zona} center={c} radius={n ? 7 + Math.min(n, 12) * 1.4 : 5}
              pathOptions={{ color: COLOR[z.nivel_riesgo] ?? '#6a7889', fillOpacity: n ? 0.55 : 0.25, weight: n ? 2 : 1 }}>
              <Tooltip>
                <strong>{z.nombre}</strong><br />
                Riesgo {legible(z.nivel_riesgo).toLowerCase()} · {n} solicitud{n === 1 ? '' : 'es'} activa{n === 1 ? '' : 's'}
              </Tooltip>
            </CircleMarker>
          );
        })}
      </MapContainer>
    </>
  );
}

export function LeyendaRiesgo() {
  return (
    <div className="leyenda">
      {Object.entries(COLOR).map(([k, c]) => <span key={k}><i style={{ background: c }} />{legible(k)}</span>)}
    </div>
  );
}
