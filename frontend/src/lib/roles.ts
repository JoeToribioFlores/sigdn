export type Rol =
  | 'app_comandante_coer'
  | 'app_coord_logistico'
  | 'app_enc_almacen'
  | 'app_oper_zona'
  | 'app_brigadista'
  | 'app_coord_rrhh';

export type Seccion =
  | 'panel'
  | 'emergencias'
  | 'solicitudes'
  | 'nueva-solicitud'
  | 'inventario'
  | 'proveedores'
  | 'distribuciones'
  | 'entregas'
  | 'panel-rrhh'
  | 'asignar'
  | 'intervenciones'
  | 'personal'
  | 'brigadas'
  | 'disponibilidad';

export const ROLES: Record<Rol, { nombre: string; modulo: string; secciones: Seccion[] }> = {
  app_comandante_coer: {
    nombre: 'Comandante COER',
    modulo: 'Centro de Operaciones de Emergencia',
    secciones: ['panel', 'emergencias', 'solicitudes', 'distribuciones', 'inventario'],
  },
  app_coord_logistico: {
    nombre: 'Coordinador logístico',
    modulo: 'Logística y Abastecimiento',
    secciones: ['panel', 'solicitudes', 'distribuciones', 'proveedores', 'inventario'],
  },
  app_enc_almacen: {
    nombre: 'Encargado de almacén',
    modulo: 'Logística y Abastecimiento',
    secciones: ['panel', 'inventario', 'proveedores'],
  },
  app_oper_zona: {
    nombre: 'Operador de zona',
    modulo: 'Logística y Abastecimiento',
    secciones: ['solicitudes', 'nueva-solicitud'],
  },
  app_brigadista: {
    nombre: 'Brigadista',
    modulo: 'Logística y Abastecimiento',
    secciones: ['entregas'],
  },
  app_coord_rrhh: {
    nombre: 'Coordinador de RR.HH.',
    modulo: 'Recursos Humanos para Emergencias',
    secciones: ['panel-rrhh', 'asignar', 'intervenciones', 'personal', 'brigadas', 'disponibilidad'],
  },
};

export const esRol = (v: unknown): v is Rol => typeof v === 'string' && v in ROLES;
