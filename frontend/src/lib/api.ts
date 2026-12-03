/* Acceso a datos del SIGDN. Todas las consultas pasan por aquí; la seguridad
   real la aplican la BD (GRANT + RLS) según el rol del usuario. */
import { db } from './db';

/* eslint-disable @typescript-eslint/no-explicit-any */
type Fila = Record<string, any>;

function traducir(e: { message?: string; code?: string; details?: string | null }): string {
  const m = e.message ?? 'Error desconocido';
  if (e.code === '42501' || /permission denied/i.test(m)) return 'No tiene permiso para realizar esta acción.';
  if (e.code === '23505') return 'Ya existe un registro con esos datos.';
  if (e.code === '23514') return /RN-17/.test(m) ? m : 'Algún dato no cumple las reglas de validación.';
  if (e.code === '23P01') return 'Las fechas se superponen con otro registro de disponibilidad.';
  if (/row-level security/i.test(m)) return 'No tiene permiso sobre este registro.';
  return m;
}

async function q<T = Fila[]>(p: PromiseLike<{ data: unknown; error: any }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw new Error(traducir(error));
  return data as T;
}

/* ------------------------------------------------------------------ tipos */
export interface Emergencia { id_emergencia: number; tipo: string; nivel_severidad: string; estado: string; fecha_registro: string }
export interface Zona { id_zona: number; nombre: string; coordenadas: string | null; nivel_riesgo: string; poblacion_afectada: number | null }
export interface Catalogo { id: number; nombre: string }
export interface LineaSolicitud {
  id_detalle_solicitud: number; cantidad_solicitada: number; cantidad_asignada: number | null;
  recurso_suministro: { id_recurso: number; nombre: string; unidad_medida: string };
}
export interface Solicitud {
  id_solicitud: number; fecha_solicitud: string; nivel_prioridad: string; estado: string; observaciones: string | null;
  id_zona: number; id_emergencia: number;
  zona: { nombre: string; nivel_riesgo: string }; emergencia: { tipo: string };
  detalle_solicitud: LineaSolicitud[];
}
export interface Recurso {
  id_recurso: number; id_categoria: number; nombre: string; unidad_medida: string; stock_actual: number; stock_minimo: number;
  fecha_vencimiento: string | null; almacen_ubicacion: string; estado: string; categoria_recurso: { nombre: string };
}
export interface Pronostico {
  id_recurso: number; recurso: string; categoria: string; unidad_medida: string; almacen: string; stock_actual: number;
  stock_minimo: number; consumo_diario: number; dias_para_agotar: number | null; fecha_agotamiento: string | null; nivel: string;
}
export interface Proveedor {
  id_proveedor: number; razon_social: string; ruc: string; tipo_proveedor: string; tiempo_entrega_promedio: number;
  calificacion: number; estado: string; fecha_registro: string;
}
export interface Distribucion {
  id_distribucion: number; id_solicitud: number; id_asignacion: number | null; fecha_programada: string;
  fecha_entrega_real: string | null; ruta_asignada: string | null; aprobacion_riesgo: boolean; estado: string;
  solicitud: { id_solicitud: number; zona: { nombre: string; nivel_riesgo: string }; emergencia: { tipo: string } };
}
export interface Entrega extends Omit<Distribucion, 'solicitud'> {
  solicitud: {
    id_solicitud: number; observaciones: string | null; zona: { nombre: string; coordenadas: string | null };
    detalle_solicitud: { id_recurso: number; cantidad_solicitada: number; cantidad_asignada: number | null; recurso_suministro: { nombre: string; unidad_medida: string } }[];
  };
  detalle_distribucion: { id_detalle_distribucion: number; id_recurso: number; cantidad_entregada: number }[];
}
export interface Candidato {
  posicion: number; id_personal: number; nombre_completo: string; tipo_personal: string; brigadas: string[];
  puntaje: number; razones: string[]; contribuciones: Record<string, number>; modelo: string;
}
export interface PersonaDisponible {
  id_personal: number; nombres: string; tipo_personal: string; estado: string; fecha_inicio: string; fecha_fin: string | null;
  especialidades: string[]; competencias: string[]; brigadas: number[];
}
export interface Asignacion {
  id_asignacion: number; fecha_asignacion: string; prioridad: string;
  emergencia: { tipo: string }; zona: { nombre: string }; brigada: { nombre: string };
  estado_asignacion: { nombre: string }; asignacion_personal: { count: number }[];
}

/* ------------------------------------------------------------------ catálogos */
export const emergencias = (soloActivas = false) => {
  let c = db().from('emergencia').select('*').order('fecha_registro', { ascending: false });
  if (soloActivas) c = c.neq('estado', 'CERRADA');
  return q<Emergencia[]>(c);
};
export const zonas = () => q<Zona[]>(db().from('zona').select('*').order('nombre'));
const catalogo = (tabla: string, id: string) =>
  q<Fila[]>(db().from(tabla).select(`${id}, nombre`).order(id)).then((f) => f.map((r) => ({ id: r[id] as number, nombre: r.nombre as string })));
export const categorias = () => catalogo('categoria_recurso', 'id_categoria');
export const especialidades = () => catalogo('especialidad', 'id_especialidad');
export const competencias = () => catalogo('competencia', 'id_competencia');
export const turnos = () => catalogo('turno', 'id_turno');
export const tiposPersonal = () => catalogo('tipo_personal', 'id_tipo_personal');
export const capacitaciones = () => catalogo('capacitacion', 'id_capacitacion');

/* ------------------------------------------------------------------ COER */
export const guardarEmergencia = (e: Partial<Emergencia>) =>
  e.id_emergencia
    ? q(db().from('emergencia').update({ tipo: e.tipo, nivel_severidad: e.nivel_severidad, estado: e.estado }).eq('id_emergencia', e.id_emergencia))
    : q(db().from('emergencia').insert({ tipo: e.tipo, nivel_severidad: e.nivel_severidad, estado: e.estado ?? 'ACTIVA' }));
export const guardarZona = (z: Partial<Zona>) => {
  const datos = { nombre: z.nombre, coordenadas: z.coordenadas || null, nivel_riesgo: z.nivel_riesgo, poblacion_afectada: z.poblacion_afectada ?? null };
  return z.id_zona ? q(db().from('zona').update(datos).eq('id_zona', z.id_zona)) : q(db().from('zona').insert(datos));
};

/* ------------------------------------------------------------------ solicitudes */
const SEL_SOLICITUD =
  'id_solicitud, fecha_solicitud, nivel_prioridad, estado, observaciones, id_zona, id_emergencia, ' +
  'zona(nombre, nivel_riesgo), emergencia(tipo), ' +
  'detalle_solicitud(id_detalle_solicitud, cantidad_solicitada, cantidad_asignada, recurso_suministro(id_recurso, nombre, unidad_medida))';

export const solicitudes = (estados?: string[]) => {
  let c = db().from('solicitud').select(SEL_SOLICITUD).order('fecha_solicitud', { ascending: false }).limit(300);
  if (estados?.length) c = c.in('estado', estados);
  return q<Solicitud[]>(c);
};
export const solicitudesActivasPorZona = () =>
  q<{ id_zona: number; nivel_prioridad: string }[]>(
    db().from('solicitud').select('id_zona, nivel_prioridad').in('estado', ['PENDIENTE', 'PRIORIZADA', 'APROBADA']),
  );
export const solicitudesCriticas = () =>
  q<{ id_solicitud: number; zona: string; fecha_solicitud: string; estado: string }[]>(
    db().from('v_solicitudes_criticas').select('id_solicitud, zona, fecha_solicitud, estado').order('fecha_solicitud'),
  );
export const priorizarConIA = () =>
  q<{ id_solicitud: number; zona: string; prioridad_nueva: string; confianza: number; regla: string }[]>(db().rpc('ia_priorizar_solicitudes'));
export const resolverSolicitud = (id: number, aprobar: boolean, prioridad?: string) =>
  q<string>(db().rpc('logistica_resolver_solicitud', { p_id_solicitud: id, p_aprobar: aprobar, p_prioridad: prioridad ?? null }));

export async function crearSolicitud(s: { id_zona: number; id_emergencia: number; observaciones: string; lineas: { id_recurso: number; cantidad: number }[] }) {
  const [cab] = await q<{ id_solicitud: number }[]>(
    db().from('solicitud').insert({ id_zona: s.id_zona, id_emergencia: s.id_emergencia, observaciones: s.observaciones || null }).select('id_solicitud'),
  );
  await q(db().from('detalle_solicitud').insert(
    s.lineas.map((l) => ({ id_solicitud: cab.id_solicitud, id_recurso: l.id_recurso, cantidad_solicitada: l.cantidad })),
  ));
  return cab.id_solicitud;
}

/* ------------------------------------------------------------------ inventario */
export const recursos = () => q<Recurso[]>(db().from('recurso_suministro').select('*, categoria_recurso(nombre)').order('nombre'));
export const pronosticoStock = () => q<Pronostico[]>(db().rpc('ia_pronostico_stock'));
export const guardarRecurso = (r: Partial<Recurso>) => {
  const datos = {
    id_categoria: r.id_categoria, nombre: r.nombre, unidad_medida: r.unidad_medida, stock_minimo: r.stock_minimo,
    fecha_vencimiento: r.fecha_vencimiento || null, almacen_ubicacion: r.almacen_ubicacion,
  };
  return r.id_recurso
    ? q(db().from('recurso_suministro').update(datos).eq('id_recurso', r.id_recurso))
    : q(db().from('recurso_suministro').insert({ ...datos, stock_actual: r.stock_actual ?? 0 }));
};
export async function registrarIngreso(id: number, cantidad: number) {
  const [r] = await q<{ stock_actual: number }[]>(db().from('recurso_suministro').select('stock_actual').eq('id_recurso', id));
  return q(db().from('recurso_suministro').update({ stock_actual: Number(r.stock_actual) + cantidad }).eq('id_recurso', id));
}
export const cambiarEstadoRecurso = (id: number, estado: string) =>
  q(db().from('recurso_suministro').update({ estado }).eq('id_recurso', id));

/* ------------------------------------------------------------------ proveedores */
export const proveedores = () => q<Proveedor[]>(db().from('proveedor').select('*').order('razon_social'));
export const guardarProveedor = (p: Partial<Proveedor>) => {
  const datos = {
    razon_social: p.razon_social, ruc: p.ruc, tipo_proveedor: p.tipo_proveedor,
    tiempo_entrega_promedio: p.tiempo_entrega_promedio, calificacion: p.calificacion, estado: p.estado,
  };
  return p.id_proveedor ? q(db().from('proveedor').update(datos).eq('id_proveedor', p.id_proveedor)) : q(db().from('proveedor').insert(datos));
};
export const recursosDeProveedor = (id: number) =>
  q<{ id_recurso_proveedor: number; precio_referencial: number | null; tiempo_entrega_pactado: number | null; estado: string; recurso_suministro: { nombre: string; unidad_medida: string } }[]>(
    db().from('recurso_proveedor').select('id_recurso_proveedor, precio_referencial, tiempo_entrega_pactado, estado, recurso_suministro(nombre, unidad_medida)').eq('id_proveedor', id),
  );
export const agregarRecursoProveedor = (v: { id_proveedor: number; id_recurso: number; precio_referencial: number | null; tiempo_entrega_pactado: number | null }) =>
  q(db().from('recurso_proveedor').insert(v));

/* ------------------------------------------------------------------ distribución */
export const distribuciones = () =>
  q<Distribucion[]>(
    db().from('distribucion').select('*, solicitud(id_solicitud, zona(nombre, nivel_riesgo), emergencia(tipo))')
      .order('fecha_programada', { ascending: false }).limit(300),
  );
export const brigadasDeDistribucion = (ids: number[]) =>
  ids.length
    ? q<{ id_distribucion: number; brigada: string | null }[]>(db().from('v_distribucion_brigada').select('id_distribucion, brigada').in('id_distribucion', ids))
    : Promise.resolve([]);
export const asignacionesParaSolicitud = (id: number) =>
  q<{ id_asignacion: number; brigada: string; estado: string; integrantes: number; fecha_asignacion: string }[]>(
    db().rpc('logistica_asignaciones_para_solicitud', { p_id_solicitud: id }),
  );
export const crearDistribucion = (d: { id_solicitud: number; id_asignacion: number | null; fecha_programada: string; ruta_asignada: string; aprobacion_riesgo: boolean; estado: string }) =>
  q(db().from('distribucion').insert(d));
export const actualizarDistribucion = (id: number, cambios: Partial<Distribucion>) =>
  q(db().from('distribucion').update(cambios).eq('id_distribucion', id));

export const misEntregas = () =>
  q<Entrega[]>(
    db().from('distribucion').select(
      '*, solicitud(id_solicitud, observaciones, zona(nombre, coordenadas), ' +
      'detalle_solicitud(id_recurso, cantidad_solicitada, cantidad_asignada, recurso_suministro(nombre, unidad_medida))), ' +
      'detalle_distribucion(id_detalle_distribucion, id_recurso, cantidad_entregada)',
    ).order('fecha_programada', { ascending: false }).limit(100),
  );

export async function confirmarEntrega(e: Entrega, cantidades: Record<number, number>) {
  for (const [rid, cant] of Object.entries(cantidades)) {
    const idRecurso = Number(rid);
    const existente = e.detalle_distribucion.find((d) => d.id_recurso === idRecurso);
    if (existente) {
      await q(db().from('detalle_distribucion').update({ cantidad_entregada: cant }).eq('id_detalle_distribucion', existente.id_detalle_distribucion));
    } else if (cant > 0) {
      await q(db().from('detalle_distribucion').insert({ id_distribucion: e.id_distribucion, id_recurso: idRecurso, cantidad_entregada: cant }));
    }
  }
  return q(db().from('distribucion').update({ estado: 'ENTREGADA', fecha_entrega_real: new Date().toISOString() }).eq('id_distribucion', e.id_distribucion));
}

/* ------------------------------------------------------------------ RR.HH. */
export const personalListado = () =>
  q<{ id_personal: number; dni_enmascarado: string; nombres: string; apellidos: string; tipo_personal: string; estado: boolean }[]>(
    db().from('v_personal_listado').select('*').order('apellidos'),
  );
export const disponibilidadActual = () => q<PersonaDisponible[]>(db().from('personal_disponible').select('*').order('nombres'));
export const personaDetalle = (id: number) =>
  q<Fila>(
    db().from('personal').select(
      '*, tipo_personal(nombre), ' +
      'personal_especialidad(id_personal_especialidad, nivel, vigencia, especialidad(nombre)), ' +
      'personal_competencia(id_personal_competencia, nivel, competencia(nombre)), ' +
      'personal_capacitacion(id_personal_capacitacion, fecha_obtencion, vencimiento, capacitacion(nombre))',
    ).eq('id_personal', id).single(),
  );
export const guardarPersona = (p: Fila) => {
  const datos = {
    id_tipo_personal: p.id_tipo_personal, dni: p.dni, nombres: p.nombres, apellidos: p.apellidos,
    fecha_nacimiento: p.fecha_nacimiento || null, telefono: p.telefono || null, email: p.email || null, estado: p.estado ?? true,
  };
  return p.id_personal ? q(db().from('personal').update(datos).eq('id_personal', p.id_personal)) : q(db().from('personal').insert(datos));
};
export const activarPersona = (id: number, estado: boolean) => q(db().from('personal').update({ estado }).eq('id_personal', id));
export const agregarEspecialidad = (v: { id_personal: number; id_especialidad: number; nivel: string; vigencia: string | null }) =>
  q(db().from('personal_especialidad').insert(v));
export const agregarCompetencia = (v: { id_personal: number; id_competencia: number; nivel: string }) =>
  q(db().from('personal_competencia').insert(v));
export const agregarCapacitacion = (v: { id_personal: number; id_capacitacion: number; fecha_obtencion: string; vencimiento: string | null }) =>
  q(db().from('personal_capacitacion').insert(v));

export const brigadas = () =>
  q<{ id_brigada: number; nombre: string; fecha_creacion: string; estado: string; brigada_miembro: { count: number }[] }[]>(
    db().from('brigada').select('id_brigada, nombre, fecha_creacion, estado, brigada_miembro(count)').order('nombre'),
  );
export const miembrosBrigada = (id: number) =>
  q<{ id_brigada_miembro: number; rol_brigada: string; personal: { id_personal: number; nombres: string; apellidos: string; tipo_personal: { nombre: string } } }[]>(
    db().from('brigada_miembro').select('id_brigada_miembro, rol_brigada, personal(id_personal, nombres, apellidos, tipo_personal(nombre))').eq('id_brigada', id),
  );
export const guardarBrigada = (b: { id_brigada?: number; nombre: string; estado: string }) =>
  b.id_brigada
    ? q(db().from('brigada').update({ nombre: b.nombre, estado: b.estado }).eq('id_brigada', b.id_brigada))
    : q(db().from('brigada').insert({ nombre: b.nombre, estado: b.estado }));
export const agregarMiembro = (v: { id_brigada: number; id_personal: number; rol_brigada: string }) => q(db().from('brigada_miembro').insert(v));

export const cambiarEstadoPersonal = (id: number, estado: string, idTurno: number | null, hasta: string | null) =>
  q<number>(db().rpc('rrhh_cambiar_estado', { p_id_personal: id, p_estado: estado, p_id_turno: idTurno, p_hasta: hasta }));

export const perfilEmergencia = (id: number) =>
  q<{ especialidades: number[] | null; competencias: number[] | null }[]>(db().rpc('ia_perfil_emergencia', { p_id_emergencia: id })).then((r) => r[0]);
export const rankingCandidatos = (p: { emergencia: number; zona: number; especialidades: number[]; competencias: number[]; turno: number | null; limite: number }) =>
  q<Candidato[]>(db().rpc('ia_ranking_candidatos', {
    p_id_emergencia: p.emergencia, p_id_zona: p.zona, p_especialidades: p.especialidades, p_competencias: p.competencias,
    p_id_turno: p.turno, p_limite: p.limite,
  }));
export const elegibilidad = (p: { emergencia: number; especialidades: number[]; turno: number | null }) =>
  q<{ motivo: string; cantidad: number }[]>(db().rpc('ia_elegibilidad', { p_id_emergencia: p.emergencia, p_especialidades: p.especialidades, p_id_turno: p.turno }));
export const crearAsignacion = (p: { emergencia: number; zona: number; brigada: number; prioridad: string; personal: number[] }) =>
  q<number>(db().rpc('rrhh_crear_asignacion', {
    p_id_emergencia: p.emergencia, p_id_zona: p.zona, p_id_brigada: p.brigada, p_prioridad: p.prioridad, p_personal: p.personal,
  }));

const SEL_ASIGNACION =
  'id_asignacion, fecha_asignacion, prioridad, emergencia(tipo), zona(nombre), brigada(nombre), estado_asignacion!inner(nombre), asignacion_personal(count)';
export const asignaciones = (estados: string[]) =>
  q<Asignacion[]>(
    db().from('asignacion').select(SEL_ASIGNACION).in('estado_asignacion.nombre', estados)
      .order('fecha_asignacion', { ascending: false }).limit(60),
  );
export const integrantesAsignacion = (id: number) =>
  q<{ rol_intervencion: string; personal: { nombres: string; apellidos: string; tipo_personal: { nombre: string } } }[]>(
    db().from('asignacion_personal').select('rol_intervencion, personal(nombres, apellidos, tipo_personal(nombre))').eq('id_asignacion', id),
  );
export const seguimientoAsignacion = (id: number) =>
  q<{ fecha_registro: string; estado_actual: string }[]>(
    db().from('seguimiento_asignacion').select('fecha_registro, estado_actual').eq('id_asignacion', id).order('fecha_registro'),
  );
export const actualizarAsignacion = (id: number, estado: string) =>
  q<string>(db().rpc('rrhh_actualizar_asignacion', { p_id_asignacion: id, p_estado: estado }));

export const certificacionesPorVencer = (desde: string, hasta: string) =>
  q<{ vencimiento: string; personal: { nombres: string; apellidos: string }; capacitacion: { nombre: string } }[]>(
    db().from('personal_capacitacion').select('vencimiento, personal(nombres, apellidos), capacitacion(nombre)')
      .gte('vencimiento', desde).lte('vencimiento', hasta).order('vencimiento').limit(50),
  );
export const modelosIA = () =>
  q<{ nombre: string; version: number; algoritmo: string; metricas: Fila | null; fecha: string }[]>(db().rpc('ia_modelos'));
