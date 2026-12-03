"""
SIGDN - Generador del script de población (03_poblacion.sql).

Genera datos SINTÉTICOS (no reales) de La Libertad, coherentes con las
reglas de negocio de la BD (RN-17, solapamiento de disponibilidad, CHECK).
Incluye historial de ~18 meses para entrenar los modelos del Motor IA.

Uso:  python generar_poblacion.py            -> escribe ../03_poblacion.sql
Las fechas se escriben relativas al momento de ejecutar el SQL (now()),
de modo que los datos siempre se ven actuales.
"""
import math
import random
from pathlib import Path

SEMILLA = 17
R = random.Random(SEMILLA)
DIR_SALIDA = Path(__file__).resolve().parent.parent
HORA_LOCAL_AHORA = 12  # supuesto para asignar turno Día/Noche

# ---------------------------------------------------------------- catálogos (ids de 01_esquema)
TIPO_PERSONAL = {"Médico": 1, "Rescatista": 2, "Técnico": 3, "Administrativo": 4}
ESTADO_PERSONAL = {"DISPONIBLE": 1, "ASIGNADO": 2, "DESCANSO": 3, "NO DISPONIBLE": 4}
ESTADO_ASIG = {"REGISTRADA": 1, "APROBADA": 2, "EN CURSO": 3, "FINALIZADA": 4, "CANCELADA": 5}
ESPECIALIDAD = {"BREC": 1, "Atención prehospitalaria": 2, "Rescate acuático": 3}
COMPETENCIA = {"Primeros auxilios": 1, "Manejo de cuerdas": 2, "Conducción 4x4": 3, "Radiocomunicación": 4}
CATEGORIA = {"Alimentos": 1, "Agua": 2, "Medicinas": 3, "Refugio": 4, "Herramientas": 5}
NIVELES = ["BASICO", "INTERMEDIO", "AVANZADO", "EXPERTO"]
NIVEL_NUM = {"BASICO": .25, "INTERMEDIO": .5, "AVANZADO": .75, "EXPERTO": 1}
RIESGO_NUM = {"BAJO": .25, "MEDIO": .5, "ALTO": .75, "CRITICO": 1}
SEV_NUM = {"BAJO": .2, "MEDIO": .4, "ALTO": .6, "MUY ALTO": .8, "CRITICO": 1}

PERFIL = {  # igual que ia.perfil_emergencia
    "SISMO": ("BREC", ["Manejo de cuerdas", "Primeros auxilios"]),
    "DESLIZAMIENTO": ("BREC", ["Manejo de cuerdas", "Conducción 4x4"]),
    "HUAICO": ("BREC", ["Manejo de cuerdas", "Conducción 4x4"]),
    "INUNDACION": ("Rescate acuático", ["Conducción 4x4", "Primeros auxilios"]),
    "LLUVIAS": ("Rescate acuático", ["Conducción 4x4", "Primeros auxilios"]),
    "INCENDIO": ("Atención prehospitalaria", ["Radiocomunicación", "Primeros auxilios"]),
}

# ---------------------------------------------------------------- zonas (La Libertad)
ZONAS = [
    ("Trujillo – Centro Histórico", -8.1116, -79.0288, "MEDIO", 45000),
    ("El Porvenir", -8.0786, -78.9922, "ALTO", 190000),
    ("Florencia de Mora", -8.0822, -79.0256, "ALTO", 42000),
    ("La Esperanza", -8.0773, -79.0444, "ALTO", 180000),
    ("Alto Trujillo", -8.0600, -78.9800, "CRITICO", 60000),
    ("Víctor Larco Herrera", -8.1350, -79.0480, "MEDIO", 70000),
    ("Huanchaco", -8.0790, -79.1200, "MEDIO", 68000),
    ("Moche", -8.1710, -79.0090, "ALTO", 38000),
    ("Laredo", -8.0890, -78.9570, "MEDIO", 36000),
    ("Ascope", -7.7140, -79.1080, "MEDIO", 7000),
    ("Chicama", -7.8440, -79.1460, "ALTO", 16000),
    ("Chocope", -7.7900, -79.2220, "ALTO", 9500),
    ("Paiján", -7.7330, -79.3020, "MEDIO", 26000),
    ("Virú", -8.4140, -78.7520, "ALTO", 80000),
    ("Chao", -8.5390, -78.6780, "MEDIO", 45000),
    ("Pacasmayo", -7.4000, -79.5710, "ALTO", 30000),
    ("San Pedro de Lloc", -7.4290, -79.5050, "MEDIO", 17000),
    ("Chepén", -7.2270, -79.4290, "MEDIO", 52000),
    ("Otuzco", -7.9020, -78.5650, "CRITICO", 27000),
    ("Huamachuco", -7.8130, -78.0480, "ALTO", 66000),
    ("Santiago de Chuco", -8.1450, -78.1730, "MEDIO", 21000),
    ("Julcán", -8.0430, -78.4870, "ALTO", 13000),
]
ZID = {z[0]: i + 1 for i, z in enumerate(ZONAS)}

# (tipo, clase, severidad, estado, inicio_días_atrás, duración_días | None=en curso, zonas)
EMERGENCIAS = [
    ("Lluvias intensas – Fenómeno El Niño costero", "LLUVIAS", "ALTO", "CERRADA", 520, 60,
     ["Trujillo – Centro Histórico", "El Porvenir", "Florencia de Mora", "La Esperanza", "Laredo"]),
    ("Huaico – Quebrada San Ildefonso", "HUAICO", "MUY ALTO", "CERRADA", 470, 20,
     ["El Porvenir", "Florencia de Mora", "Trujillo – Centro Histórico"]),
    ("Inundación – Río Moche", "INUNDACION", "ALTO", "CERRADA", 430, 30, ["Moche", "Laredo", "Víctor Larco Herrera"]),
    ("Deslizamiento – Carretera Otuzco", "DESLIZAMIENTO", "ALTO", "CERRADA", 360, 25, ["Otuzco", "Julcán"]),
    ("Incendio forestal – Santiago de Chuco", "INCENDIO", "MEDIO", "CERRADA", 300, 10, ["Santiago de Chuco", "Huamachuco"]),
    ("Sismo M5.8 – Litoral de La Libertad", "SISMO", "ALTO", "CERRADA", 220, 20,
     ["Trujillo – Centro Histórico", "Huanchaco", "Víctor Larco Herrera", "Moche", "Alto Trujillo"]),
    ("Huaico – Valle de Virú", "HUAICO", "ALTO", "CONTROLADA", 140, 25, ["Virú", "Chao"]),
    ("Inundación – Río Chicama", "INUNDACION", "MUY ALTO", "EN ATENCION", 45, None, ["Ascope", "Chicama", "Chocope", "Paiján"]),
    ("Lluvias intensas – Sierra liberteña", "LLUVIAS", "ALTO", "ACTIVA", 12, None,
     ["Otuzco", "Julcán", "Huamachuco", "Santiago de Chuco"]),
    ("Sismo M6.3 – Pacasmayo", "SISMO", "CRITICO", "ACTIVA", 2, None, ["Pacasmayo", "San Pedro de Lloc", "Chepén"]),
]

NOMBRES_H = ["José", "Luis", "Carlos", "Jorge", "Miguel", "Juan", "Pedro", "Víctor", "César", "Raúl", "Diego", "Andrés",
             "Renzo", "Marco", "Álvaro", "Hugo", "Iván", "Óscar", "Wilmer", "Edwin", "Franco", "Gustavo", "Manuel", "Elmer"]
NOMBRES_M = ["María", "Rosa", "Carmen", "Ana", "Lucía", "Sofía", "Patricia", "Gabriela", "Milagros", "Karina", "Jessica",
             "Diana", "Claudia", "Fiorella", "Roxana", "Yesenia", "Andrea", "Lorena", "Silvia", "Erika", "Paola", "Sandra"]
APELLIDOS = ["Rodríguez", "Sánchez", "Castillo", "Vásquez", "Alvarado", "Reyes", "Mendoza", "Cruz", "Gutiérrez", "Rojas",
             "Paredes", "Chávez", "Ruiz", "Flores", "Torres", "Díaz", "Romero", "Ramírez", "Salazar", "Velásquez", "Aguilar",
             "Ríos", "Benites", "Polo", "Moreno", "León", "Cabrera", "Luján", "Zavaleta", "Otiniano", "Valderrama", "Gamboa",
             "Arteaga", "Mostacero", "Lozano", "Cerna", "Pretell", "Horna", "Bocanegra", "Sifuentes", "Chunga", "Lavado",
             "Quispe", "Huamán", "Plasencia", "Urquiza", "Narváez", "Ávila", "Escobedo", "Jara"]

CAPACITACIONES = [
    ("Sistema de Comando de Incidentes (SCI)", "Curso", "INDECI"),
    ("Búsqueda y rescate en estructuras colapsadas – nivel liviano", "Certificación", "Cuerpo General de Bomberos"),
    ("Rescate en aguas rápidas", "Certificación", "Cuerpo General de Bomberos"),
    ("Soporte vital básico", "Certificación", "Cruz Roja Peruana"),
    ("Evaluación de daños y análisis de necesidades (EDAN)", "Curso", "INDECI"),
    ("Primeros auxilios psicológicos", "Taller", "MINSA"),
    ("Gestión de albergues temporales", "Curso", "CENEPRED"),
    ("Radiocomunicaciones de emergencia", "Taller", "MTC"),
]

BRIG_TIPOS = [("BREC", "BREC"), ("Rescate Acuático", "Rescate acuático"), ("Sanitaria", "Atención prehospitalaria"),
              ("Respuesta Rápida", None), ("Apoyo Logístico", None)]
BRIG_SEDES = ["Trujillo", "El Porvenir", "La Esperanza", "Virú", "Ascope", "Pacasmayo", "Otuzco", "Huamachuco"]

RECURSOS = [  # nombre, categoría, unidad, tamaño típico de pedido, vence (días aprox.) o None
    ("Arroz", "Alimentos", "kg", 200, 300), ("Azúcar", "Alimentos", "kg", 80, 400), ("Aceite vegetal", "Alimentos", "l", 60, 350),
    ("Conservas de atún", "Alimentos", "lata", 300, 700), ("Leche evaporada", "Alimentos", "lata", 300, 250),
    ("Menestras", "Alimentos", "kg", 120, 400), ("Avena", "Alimentos", "kg", 80, 200), ("Galletas fortificadas", "Alimentos", "paquete", 400, 150),
    ("Agua embotellada 2.5 l", "Agua", "botella", 500, 365), ("Bidón de agua 20 l", "Agua", "bidón", 120, 365),
    ("Pastillas potabilizadoras", "Agua", "tableta", 1000, 700), ("Tanque de agua 1100 l", "Agua", "unidad", 4, None),
    ("Paracetamol 500 mg", "Medicinas", "tableta", 600, 500), ("Amoxicilina 500 mg", "Medicinas", "cápsula", 400, 400),
    ("Sales de rehidratación oral", "Medicinas", "sobre", 500, 600), ("Botiquín de primeros auxilios", "Medicinas", "unidad", 20, None),
    ("Gasas estériles", "Medicinas", "paquete", 150, 900), ("Alcohol 70°", "Medicinas", "l", 40, 900),
    ("Repelente de insectos", "Medicinas", "frasco", 100, 500), ("Mascarillas N95", "Medicinas", "unidad", 300, None),
    ("Carpa familiar", "Refugio", "unidad", 25, None), ("Frazada", "Refugio", "unidad", 120, None),
    ("Colchón de espuma", "Refugio", "unidad", 60, None), ("Kit de higiene familiar", "Refugio", "kit", 80, 700),
    ("Toldo de polietileno", "Refugio", "rollo", 15, None), ("Calamina", "Refugio", "plancha", 50, None),
    ("Pala", "Herramientas", "unidad", 30, None), ("Pico", "Herramientas", "unidad", 20, None),
    ("Carretilla", "Herramientas", "unidad", 10, None), ("Motobomba", "Herramientas", "unidad", 2, None),
    ("Generador eléctrico", "Herramientas", "unidad", 2, None), ("Linterna recargable", "Herramientas", "unidad", 40, None),
    ("Cuerda de rescate 50 m", "Herramientas", "unidad", 8, None), ("Casco de seguridad", "Herramientas", "unidad", 30, None),
]
ALMACENES = ["Almacén Central Trujillo", "Depósito Ascope", "Depósito Virú", "Estación COER La Libertad"]
NECESIDAD = {  # peso de cada categoría según la clase de emergencia
    "INUNDACION": {"Agua": 4, "Medicinas": 3, "Refugio": 3, "Alimentos": 3, "Herramientas": 2},
    "LLUVIAS": {"Agua": 3, "Medicinas": 2, "Refugio": 4, "Alimentos": 3, "Herramientas": 2},
    "HUAICO": {"Agua": 3, "Medicinas": 2, "Refugio": 2, "Alimentos": 3, "Herramientas": 4},
    "DESLIZAMIENTO": {"Agua": 2, "Medicinas": 2, "Refugio": 2, "Alimentos": 3, "Herramientas": 4},
    "SISMO": {"Agua": 3, "Medicinas": 4, "Refugio": 4, "Alimentos": 3, "Herramientas": 3},
    "INCENDIO": {"Agua": 4, "Medicinas": 4, "Refugio": 1, "Alimentos": 2, "Herramientas": 2},
}
PROVEEDORES = [
    ("Distribuidora Andina S.A.C.", "Alimentos"), ("Comercializadora Moche E.I.R.L.", "Alimentos"),
    ("Agroindustrias del Valle Chicama S.A.C.", "Alimentos"), ("Víveres del Norte S.R.L.", "Alimentos"),
    ("HidroNorte Perú S.A.C.", "Agua"), ("Aguas Cristalinas Trujillo E.I.R.L.", "Agua"), ("PuraVida Envasados S.A.C.", "Agua"),
    ("MediSuministros del Norte S.A.C.", "Medicinas"), ("Droguería Santa Rosa S.R.L.", "Medicinas"),
    ("Farma Andes Distribuciones S.A.C.", "Medicinas"), ("BioSalud Insumos Médicos E.I.R.L.", "Medicinas"),
    ("Carpas y Toldos La Libertad S.A.C.", "Refugio"), ("Textiles Chimú S.R.L.", "Refugio"), ("Refugio Seguro Perú S.A.C.", "Refugio"),
    ("Ferretería Industrial Trujillo S.A.C.", "Herramientas"), ("Equipos de Rescate Andinos E.I.R.L.", "Herramientas"),
    ("Maquinarias del Pacífico S.A.C.", "Herramientas"), ("Transporte Logístico Chimú S.A.C.", "Herramientas"),
]


def sig(x):
    return 1 / (1 + math.exp(-x))


def q(v):
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, (int, float)):
        return repr(round(v, 2)) if isinstance(v, float) else str(v)
    return "'" + str(v).replace("'", "''") + "'"


def T(h):  # timestamptz relativo (h en horas, negativo = pasado)
    return f"pg_temp.t({h:.2f})"


def D(d):  # date relativa (d en días)
    return f"pg_temp.d({int(math.floor(d))})"


class Raw(str):
    pass


def val(v):
    return v if isinstance(v, Raw) else q(v)


PARTES = {1: [], 2: [], 3: []}
SQL = PARTES[1]


def insert(tabla, cols, filas, lote=400):
    if not filas:
        return
    SQL.append(f"\n-- {tabla}: {len(filas)} filas")
    for i in range(0, len(filas), lote):
        cuerpo = ",\n".join("(" + ", ".join(val(v) for v in f) + ")" for f in filas[i:i + lote])
        SQL.append(f"INSERT INTO {tabla} ({', '.join(cols)}) OVERRIDING SYSTEM VALUE VALUES\n{cuerpo};")


def turno_de(h):
    hora = (HORA_LOCAL_AHORA + h) % 24
    return 1 if 7 <= hora < 19 else 2


# ================================================================ personal
N_PERSONAL = 300
personas = []
dnis = set()
for pid in range(1, N_PERSONAL + 1):
    r = R.random()
    tipo = "Rescatista" if r < .45 else "Médico" if r < .65 else "Técnico" if r < .90 else "Administrativo"
    mujer = R.random() < (.55 if tipo == "Médico" else .3)
    nombre = R.choice(NOMBRES_M if mujer else NOMBRES_H)
    if R.random() < .25:
        nombre += " " + R.choice(NOMBRES_M if mujer else NOMBRES_H)
    ap1, ap2 = R.sample(APELLIDOS, 2)
    while True:
        dni = str(R.randint(40000000, 79999999))
        if dni not in dnis:
            dnis.add(dni)
            break
    base_mail = (nombre.split()[0] + "." + ap1).lower()
    for a, b in zip("áéíóúñü", "aeiounu"):
        base_mail = base_mail.replace(a, b)
    personas.append(dict(
        id=pid, tipo=tipo, nombres=nombre, apellidos=f"{ap1} {ap2}", dni=dni,
        nac=-R.randint(22 * 365, 58 * 365), tel="9" + str(R.randint(10000000, 99999999)),
        email=f"{base_mail}{pid}@sigdn.test", activo=R.random() > .04,
        calidad=R.gauss(0, .5), esp={}, comp={}, caps=[]))

for p in personas:
    t = p["tipo"]
    if t == "Rescatista":
        if R.random() < .6: p["esp"]["BREC"] = None
        if R.random() < .5: p["esp"]["Rescate acuático"] = None
        if not p["esp"]: p["esp"][R.choice(["BREC", "Rescate acuático"])] = None
    elif t == "Médico":
        p["esp"]["Atención prehospitalaria"] = None
    elif t == "Técnico":
        for e, pr in (("BREC", .25), ("Rescate acuático", .25), ("Atención prehospitalaria", .1)):
            if R.random() < pr: p["esp"][e] = None
    for e in p["esp"]:
        nivel = R.choices(NIVELES, [2, 4, 3, 1] if t != "Rescatista" else [1, 3, 4, 2])[0]
        vig = None if R.random() < .1 else R.randint(-200, 900)
        p["esp"][e] = (nivel, vig)
    if t != "Administrativo":
        for c in COMPETENCIA:
            prob = .9 if c == "Primeros auxilios" else .55
            if R.random() < prob:
                p["comp"][c] = R.choices(NIVELES, [3, 4, 3, 1] if t != "Rescatista" else [1, 3, 4, 2])[0]
    else:
        if R.random() < .5: p["comp"]["Radiocomunicación"] = R.choice(NIVELES[:3])
    for _ in range(R.randint(0, 5) if t != "Administrativo" else R.randint(0, 2)):
        cid = R.randint(1, len(CAPACITACIONES))
        obt = -R.randint(30, 1500)
        venc = None if R.random() < .2 else obt + 730
        p["caps"].append((cid, obt, venc))

# ================================================================ brigadas
brigadas = []
nombres_brig = set()
while len(brigadas) < 30:
    bt, besp = R.choice(BRIG_TIPOS)
    sede = R.choice(BRIG_SEDES)
    n = 1
    while f"Brigada {bt} {sede} {n:02d}" in nombres_brig:
        n += 1
    nom = f"Brigada {bt} {sede} {n:02d}"
    nombres_brig.add(nom)
    brigadas.append(dict(id=len(brigadas) + 1, nombre=nom, esp=besp, creacion=-R.randint(400, 1500),
                         inactiva=len(brigadas) >= 28, miembros=[]))
operativos = [p for p in personas if p["tipo"] != "Administrativo"]
for p in operativos:
    afines = [b for b in brigadas if b["esp"] and b["esp"] in p["esp"] and not b["inactiva"]]
    pool = afines if afines and R.random() < .8 else [b for b in brigadas if not b["inactiva"]]
    b = min(R.sample(pool, min(3, len(pool))), key=lambda x: len(x["miembros"]))
    b["miembros"].append(p["id"])
    p["brigada"] = b["id"]
for b in brigadas[28:]:
    b["miembros"] = []  # brigadas inactivas sin miembros
P = {p["id"]: p for p in personas}

# ================================================================ asignaciones (cronológico)
eventos = []
for ie, (tipo, clase, sev, est, ini, dur, zonas) in enumerate(EMERGENCIAS, 1):
    h_ini = -ini * 24
    h_fin = (-(ini - dur) * 24) if dur else -1
    for zn in zonas:
        n = max(1, round(.85 * (h_fin - h_ini) / 24))
        eventos.append((h_ini + R.uniform(2, 20), ie, zn))  # al menos una al inicio de cada par
        for _ in range(n - 1):
            eventos.append((R.uniform(h_ini + 6, h_fin), ie, zn))
eventos.sort()

ocupado = {p["id"]: -99999 for p in personas}
intervalos = {p["id"]: [] for p in personas}
historial = {p["id"]: [] for p in personas}  # (hora, clase)
asignaciones = []


def horas_asignado(pid, desde, hasta):
    tot = 0
    for a, b, est, _ in intervalos[pid]:
        if est == "ASIGNADO" and a < hasta and b > desde:
            tot += min(b, hasta) - max(a, desde)
    return tot


def score_latente(pid, h, clase):
    p = P[pid]
    esp_req, comp_req = PERFIL[clase]
    e = p["esp"].get(esp_req)
    tiene = 1 if e and (e[1] is None or e[1] >= h / 24) else 0
    comp = sum(NIVEL_NUM.get(p["comp"].get(c), 0) for c in comp_req) / len(comp_req)
    exp_c = min(sum(1 for hh, cc in historial[pid] if cc == clase and hh < h - 24), 10) / 10
    carga = min(horas_asignado(pid, h - 72, h), 72) / 72
    certs = min(sum(1 for c, o, v in p["caps"] if o <= h / 24 and (v is None or v >= h / 24)), 5) / 5
    return 1.6 * tiene + 1.3 * comp + .9 * exp_c - 2.6 * carga + .35 * certs + .7 * p["calidad"]


for h, ie, zn in eventos:
    tipo, clase, sev, est, ini, dur, zonas = EMERGENCIAS[ie - 1]
    esp_req = PERFIL[clase][0]
    activas = [b for b in brigadas if not b["inactiva"] and b["miembros"]]
    afines = [b for b in activas if b["esp"] == esp_req]
    elegidos = []
    for _ in range(6):
        b = R.choice(afines) if afines and R.random() < .55 else R.choice(activas)
        libres = [m for m in b["miembros"] if ocupado[m] <= h and P[m]["activo"]]
        if len(libres) >= 3:
            elegidos = R.sample(libres, min(len(libres), R.randint(3, 6)))
            break
    if not elegidos:
        continue
    dur_h = R.uniform(16, 20) if R.random() < .15 else R.uniform(6, 14)
    lat = [score_latente(m, h, clase) for m in elegidos]
    exito = R.random() < min(.95, max(.08, sig(2.2 * (sum(lat) / len(lat) - 1.25))))
    aid = len(asignaciones) + 1
    fin = h + dur_h
    if h > -3:
        estado = "APROBADA"
    elif fin > 0:
        estado = "EN CURSO"
    else:
        estado = "FINALIZADA" if exito else "CANCELADA"
    if estado == "CANCELADA":
        fin = h + dur_h * R.uniform(.3, .7)
    riesgo = RIESGO_NUM[ZONAS[ZID[zn] - 1][3]] + SEV_NUM[sev]
    prio = "CRITICA" if riesgo > 1.6 else "ALTA" if riesgo > 1.25 else "MEDIA" if riesgo > .9 else "BAJA"
    asignaciones.append(dict(id=aid, h=h, fin=fin, ie=ie, zona=ZID[zn], brigada=P[elegidos[0]]["brigada"],
                             estado=estado, prio=prio, miembros=elegidos))
    for m in elegidos:
        descanso = R.uniform(1, 4) if R.random() < .3 else R.uniform(10, 14)
        intervalos[m].append((h, fin, "ASIGNADO", aid))
        intervalos[m].append((fin, fin + descanso, "DESCANSO", aid))
        historial[m].append((h, clase))
        ocupado[m] = fin + descanso

# brigadas: corregir id_brigada al de los miembros (primer miembro) ya hecho; estado
for b in brigadas:
    b["estado"] = "INACTIVA" if b["inactiva"] else "ACTIVA"
for a in asignaciones:
    if a["estado"] in ("EN CURSO", "APROBADA"):
        brigadas[a["brigada"] - 1]["estado"] = "DESPLEGADA"

# ================================================================ disponibilidad actual
disp_rows = []
for p in personas:
    pid = p["id"]
    for a, b, est, _ in intervalos[pid]:
        disp_rows.append((pid, a, b, est))
    if not p["activo"]:
        continue
    inicio = max(ocupado[pid], -R.uniform(24, 24 * 30))
    if inicio >= 0:
        continue  # sigue asignado o en descanso
    if R.random() < .06:
        disp_rows.append((pid, inicio, R.uniform(48, 360), "NO DISPONIBLE"))
    else:
        disp_rows.append((pid, inicio, None, "DISPONIBLE"))

# ================================================================ logística
recursos = []
for i, (nom, cat, uni, tam, vence) in enumerate(RECURSOS, 1):
    recursos.append(dict(id=i, nombre=nom, cat=cat, uni=uni, tam=tam, vence=vence,
                         almacen=R.choices(ALMACENES, [5, 2, 2, 1])[0]))
por_cat = {}
for r in recursos:
    por_cat.setdefault(r["cat"], []).append(r)

proveedores = []
rucs = set()
for i, (razon, tipo) in enumerate(PROVEEDORES, 1):
    while True:
        ruc = "20" + str(R.randint(100000000, 999999999))
        if ruc not in rucs:
            rucs.add(ruc)
            break
    proveedores.append(dict(id=i, razon=razon, tipo=tipo, ruc=ruc, entrega=R.choice([12, 18, 24, 36, 48, 72]),
                            calif=round(R.uniform(2.6, 4.9), 2), estado="INACTIVO" if i in (4, 14) else "ACTIVO",
                            registro=-R.uniform(400, 900) * 24))
rec_prov = []
for r in recursos:
    provs = [p for p in proveedores if p["tipo"] == r["cat"]]
    for p in R.sample(provs, min(len(provs), R.randint(2, 3))):
        rec_prov.append((r["id"], p["id"], round(R.uniform(1.5, 60) if r["tam"] > 50 else R.uniform(40, 3500), 2),
                         max(1, p["entrega"] + R.choice([-6, 0, 0, 6, 12])), -R.randint(5, 200),
                         "INACTIVO" if p["estado"] == "INACTIVO" else "ACTIVO"))

solicitudes = []
for ie, (tipo, clase, sev, est, ini, dur, zonas) in enumerate(EMERGENCIAS, 1):
    h_ini = -ini * 24
    h_fin = (-(ini - dur) * 24) if dur else -.2
    for zn in zonas:
        n = max(2, round(1.25 * (h_fin - h_ini) / 24))
        for _ in range(n):
            h = R.uniform(h_ini + 3, h_fin)
            pesos = NECESIDAD[clase]
            cats = R.choices(list(pesos), list(pesos.values()), k=R.randint(1, 4))
            lineas = {}
            for c in cats:
                r = R.choice(por_cat[c])
                lineas[r["id"]] = max(1, round(r["tam"] * R.uniform(.3, 1.8)))
            solicitudes.append(dict(h=h, ie=ie, zona=ZID[zn], clase=clase, sev=sev, lineas=lineas))
# Solicitudes recientes (últimas 6 h) en emergencias en curso: quedan PENDIENTE
# para demostrar la priorización con IA.
en_curso = [(ie, e) for ie, e in enumerate(EMERGENCIAS, 1) if e[5] is None]
for _ in range(16):
    ie, (tipo, clase, sev, est, ini, dur, zonas) = R.choice(en_curso)
    pesos = NECESIDAD[clase]
    lineas = {}
    for c in R.choices(list(pesos), list(pesos.values()), k=R.randint(1, 4)):
        r = R.choice(por_cat[c])
        lineas[r["id"]] = max(1, round(r["tam"] * R.uniform(.3, 1.8)))
    solicitudes.append(dict(h=R.uniform(-5.5, -.3), ie=ie, zona=ZID[R.choice(zonas)], clase=clase, sev=sev, lineas=lineas))
solicitudes.sort(key=lambda s: s["h"])

for s in solicitudes:
    z = ZONAS[s["zona"] - 1]
    crit = sum(1 for rid in s["lineas"] if recursos[rid - 1]["cat"] in ("Medicinas", "Agua")) / len(s["lineas"])
    vol = min(math.log(1 + sum(s["lineas"].values())) / math.log(5001), 1)
    pob = min(math.log(1 + z[4]) / math.log(300001), 1)
    s["lat"] = (2.4 * RIESGO_NUM[z[3]] + 1.1 * pob + 1.6 * SEV_NUM[s["sev"]] + 1.1 * crit + .5 * vol
                + R.gauss(0, .3))
orden = sorted(x["lat"] for x in solicitudes)
cortes = [orden[int(len(orden) * f)] for f in (.2, .55, .85)]
for i, s in enumerate(solicitudes, 1):
    s["id"] = i
    s["label"] = "BAJA" if s["lat"] < cortes[0] else "MEDIA" if s["lat"] < cortes[1] else "ALTA" if s["lat"] < cortes[2] else "CRITICA"
    h = s["h"]
    if h < -48:
        s["estado"] = R.choices(["ATENDIDA", "ATENDIDA PARCIAL", "RECHAZADA"], [70, 18, 12])[0]
    elif h < -6:
        s["estado"] = R.choices(["APROBADA", "ATENDIDA", "ATENDIDA PARCIAL", "PRIORIZADA"], [45, 30, 10, 15])[0]
    else:
        s["estado"] = R.choices(["PENDIENTE", "PRIORIZADA"], [65, 35])[0]
    s["prio"] = "MEDIA" if s["estado"] == "PENDIENTE" else s["label"]

asig_por_par = {}
for a in asignaciones:
    asig_por_par.setdefault((a["ie"], a["zona"]), []).append(a)

distribuciones = []
det_sol = []
det_dist = []
consumo = {}
for s in solicitudes:
    est = s["estado"]
    asignado = {}
    for rid, cant in s["lineas"].items():
        if est == "ATENDIDA" or est == "APROBADA":
            ca = cant
        elif est == "ATENDIDA PARCIAL":
            ca = round(cant * R.uniform(.4, .8), 2)
        elif est == "RECHAZADA":
            ca = 0
        else:
            ca = None
        asignado[rid] = ca
        det_sol.append((s["id"], rid, cant, ca))
    if est not in ("ATENDIDA", "ATENDIDA PARCIAL", "APROBADA"):
        continue
    prog = s["h"] + R.uniform(2, 10)
    cands = asig_por_par.get((s["ie"], s["zona"]), [])
    previas = [a for a in cands if a["h"] <= prog]
    asig = (max(previas, key=lambda a: a["h"]) if previas else min(cands, key=lambda a: a["h"])) if cands else None
    zona = ZONAS[s["zona"] - 1]
    if est == "APROBADA":
        if asig and R.random() < .5:
            estado_d = "INCIDENCIA" if R.random() < .1 else "EN TRANSITO"
        else:
            estado_d, asig = "PROGRAMADA", None
        entrega = None
    else:
        entrega = prog + R.uniform(3, 30)
        estado_d = "ENTREGADA"
        if entrega > -0.1 or asig is None:
            entrega, estado_d = None, ("EN TRANSITO" if asig else "PROGRAMADA")
    did = len(distribuciones) + 1
    origen = recursos[next(iter(s["lineas"])) - 1]["almacen"]
    distribuciones.append(dict(id=did, sol=s["id"], asig=asig["id"] if asig else None, prog=prog, entrega=entrega,
                               ruta=f"{origen} → {zona[0]}", riesgo=zona[3] in ("ALTO", "CRITICO"), estado=estado_d))
    for rid, ca in asignado.items():
        if ca:
            det_dist.append((did, rid, ca))
            if entrega is not None and entrega > -30 * 24:
                consumo[rid] = consumo.get(rid, 0) + ca * math.exp(entrega / 24 / 10)

norm = sum(math.exp(-g / 10) for g in range(30))
for r in recursos:
    diario = consumo.get(r["id"], 0) / norm
    if diario > 0:
        u = R.random()
        dias = R.uniform(.6, 2.6) if u < .15 else R.uniform(3, 7) if u < .35 else R.uniform(9, 45)
        r["stock"] = round(diario * dias, 0)
        r["min"] = round(diario * 5, 0)
    else:
        r["stock"] = round(r["tam"] * R.uniform(2, 12), 0)
        r["min"] = round(r["tam"] * R.uniform(.8, 2), 0)
    r["venc"] = None
    r["estado"] = "DISPONIBLE"
    if r["vence"]:
        r["venc"] = R.randint(20, r["vence"] + 200)
for nom, dias in (("Leche evaporada", 9), ("Amoxicilina 500 mg", 21), ("Avena", 27)):
    next(r for r in recursos if r["nombre"] == nom)["venc"] = dias
vencido = next(r for r in recursos if r["nombre"] == "Galletas fortificadas")
vencido["venc"], vencido["estado"] = -4, "VENCIDO"

# ================================================================ SQL
CABECERA = """-- =============================================================================
--  SIGDN – Script de población de la BD, parte %d de 3: %s
--  Datos SINTÉTICOS (no reales), generados por database/herramientas/generar_poblacion.py
--  (semilla %d). Ejecutar las partes en orden, después de 01 y 02, sobre una base
--  recién creada. Las fechas son relativas al momento de ejecución.
--  DNI, teléfonos, RUC y correos (@sigdn.test) son ficticios.
-- =============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION pg_temp.t(h NUMERIC) RETURNS TIMESTAMPTZ LANGUAGE sql STABLE AS
  $$ SELECT date_trunc('minute', now()) + make_interval(secs => h * 3600) $$;
CREATE OR REPLACE FUNCTION pg_temp.d(n INTEGER) RETURNS DATE LANGUAGE sql STABLE AS
  $$ SELECT current_date + n $$;
"""
GUARDA = {
    1: """
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM personal) OR EXISTS (SELECT 1 FROM emergencia) THEN
    RAISE EXCEPTION 'La base ya tiene datos: este script es para una base recién creada';
  END IF;
  IF (SELECT string_agg(nombre, ',' ORDER BY id_tipo_personal) FROM tipo_personal) <> 'Médico,Rescatista,Técnico,Administrativo'
  OR (SELECT string_agg(nombre, ',' ORDER BY id_estado_personal) FROM estado_personal) <> 'DISPONIBLE,ASIGNADO,DESCANSO,NO DISPONIBLE'
  OR (SELECT string_agg(nombre, ',' ORDER BY id_estado_asignacion) FROM estado_asignacion) <> 'REGISTRADA,APROBADA,EN CURSO,FINALIZADA,CANCELADA'
  OR (SELECT string_agg(nombre, ',' ORDER BY id_especialidad) FROM especialidad) <> 'BREC,Atención prehospitalaria,Rescate acuático'
  OR (SELECT string_agg(nombre, ',' ORDER BY id_categoria) FROM categoria_recurso) <> 'Alimentos,Agua,Medicinas,Refugio,Herramientas' THEN
    RAISE EXCEPTION 'Los catálogos no coinciden con los datos semilla de 01_esquema_v1.1.sql';
  END IF;
END $$;""",
    2: """
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM personal) THEN RAISE EXCEPTION 'Ejecute primero la parte 1'; END IF;
  IF EXISTS (SELECT 1 FROM disponibilidad_personal) THEN RAISE EXCEPTION 'La parte 2 ya fue ejecutada'; END IF;
END $$;""",
    3: """
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM disponibilidad_personal) THEN RAISE EXCEPTION 'Ejecute primero las partes 1 y 2'; END IF;
  IF EXISTS (SELECT 1 FROM solicitud) THEN RAISE EXCEPTION 'La parte 3 ya fue ejecutada'; END IF;
END $$;"""}
TITULO = {1: "emergencias, zonas, personal, brigadas y asignaciones", 2: "disponibilidad del personal",
          3: "logística (proveedores, inventario, solicitudes y distribuciones)"}
for n in PARTES:
    PARTES[n].append(CABECERA % (n, TITULO[n], SEMILLA) + GUARDA[n])

insert("emergencia", ["id_emergencia", "tipo", "nivel_severidad", "estado", "fecha_registro"],
       [(i, e[0], e[2], e[3], Raw(T(-e[4] * 24))) for i, e in enumerate(EMERGENCIAS, 1)])
insert("zona", ["id_zona", "nombre", "coordenadas", "nivel_riesgo", "poblacion_afectada"],
       [(i, z[0], f"{z[1]:.4f}, {z[2]:.4f}", z[3], z[4]) for i, z in enumerate(ZONAS, 1)])
insert("capacitacion", ["id_capacitacion", "nombre", "tipo", "organizador"],
       [(i, *c) for i, c in enumerate(CAPACITACIONES, 1)])
insert("personal", ["id_personal", "id_tipo_personal", "dni", "nombres", "apellidos", "fecha_nacimiento", "telefono", "email", "estado"],
       [(p["id"], TIPO_PERSONAL[p["tipo"]], p["dni"], p["nombres"], p["apellidos"], Raw(D(p["nac"])), p["tel"], p["email"], p["activo"])
        for p in personas])
filas, k = [], 0
for p in personas:
    for c, n in p["comp"].items():
        k += 1
        filas.append((k, p["id"], COMPETENCIA[c], n))
insert("personal_competencia", ["id_personal_competencia", "id_personal", "id_competencia", "nivel"], filas)
filas, k = [], 0
for p in personas:
    for e, (n, v) in p["esp"].items():
        k += 1
        filas.append((k, p["id"], ESPECIALIDAD[e], n, Raw(D(v)) if v is not None else None))
insert("personal_especialidad", ["id_personal_especialidad", "id_personal", "id_especialidad", "nivel", "vigencia"], filas)
filas, k = [], 0
for p in personas:
    for c, o, v in p["caps"]:
        k += 1
        filas.append((k, p["id"], c, Raw(D(o)), Raw(D(v)) if v is not None else None))
insert("personal_capacitacion", ["id_personal_capacitacion", "id_personal", "id_capacitacion", "fecha_obtencion", "vencimiento"], filas)
insert("brigada", ["id_brigada", "nombre", "fecha_creacion", "estado"],
       [(b["id"], b["nombre"], Raw(D(b["creacion"])), b["estado"]) for b in brigadas])
filas, k = [], 0
for b in brigadas:
    for j, m in enumerate(b["miembros"]):
        k += 1
        rol = "Jefe de brigada" if j == 0 else "Subjefe" if j == 1 else {
            "Médico": "Paramédico", "Rescatista": "Rescatista", "Técnico": R.choice(["Conductor", "Radio operador", "Técnico de campo"])
        }[P[m]["tipo"]]
        filas.append((k, b["id"], m, rol))
insert("brigada_miembro", ["id_brigada_miembro", "id_brigada", "id_personal", "rol_brigada"], filas)
disp_rows.sort(key=lambda x: (x[0], x[1]))
SQL = PARTES[2]
insert("disponibilidad_personal", ["id_disponibilidad", "id_personal", "id_turno", "id_estado_personal", "fecha_inicio", "fecha_fin"],
       [(i, pid, turno_de(a), ESTADO_PERSONAL[est], Raw(T(a)), Raw(T(b)) if b is not None else None)
        for i, (pid, a, b, est) in enumerate(disp_rows, 1)])
SQL = PARTES[1]
insert("asignacion", ["id_asignacion", "id_emergencia", "id_zona", "id_brigada", "id_estado_asignacion", "fecha_asignacion", "prioridad"],
       [(a["id"], a["ie"], a["zona"], a["brigada"], ESTADO_ASIG[a["estado"]], Raw(T(a["h"])), a["prio"]) for a in asignaciones])
filas, k = [], 0
for a in asignaciones:
    for j, m in enumerate(a["miembros"]):
        k += 1
        rol = "Jefe de grupo" if j == 0 else {"Médico": "Atención médica", "Rescatista": "Rescate", "Técnico": "Apoyo técnico",
                                              "Administrativo": "Apoyo logístico"}[P[m]["tipo"]]
        filas.append((k, a["id"], m, rol))
insert("asignacion_personal", ["id_asignacion_personal", "id_asignacion", "id_personal", "rol_intervencion"], filas)
filas, k = [], 0
for a in asignaciones:
    pasos = [(a["h"] - .5, "REGISTRADA"), (a["h"] - .2, "APROBADA")]
    if a["estado"] != "APROBADA":
        pasos.append((a["h"], "EN CURSO"))
    if a["estado"] in ("FINALIZADA", "CANCELADA"):
        pasos.append((a["fin"], a["estado"]))
    for h, e in pasos:
        k += 1
        filas.append((k, a["id"], Raw(T(h)), e))
insert("seguimiento_asignacion", ["id_seguimiento", "id_asignacion", "fecha_registro", "estado_actual"], filas)

SQL = PARTES[3]
insert("proveedor", ["id_proveedor", "razon_social", "ruc", "tipo_proveedor", "tiempo_entrega_promedio", "calificacion", "estado", "fecha_registro"],
       [(p["id"], p["razon"], p["ruc"], p["tipo"], p["entrega"], p["calif"], p["estado"], Raw(T(p["registro"]))) for p in proveedores])
insert("recurso_suministro", ["id_recurso", "id_categoria", "nombre", "unidad_medida", "stock_actual", "stock_minimo", "fecha_vencimiento",
                              "almacen_ubicacion", "estado"],
       [(r["id"], CATEGORIA[r["cat"]], r["nombre"], r["uni"], float(r["stock"]), float(r["min"]),
         Raw(D(r["venc"])) if r["venc"] is not None else None, r["almacen"], r["estado"]) for r in recursos])
insert("recurso_proveedor", ["id_recurso_proveedor", "id_recurso", "id_proveedor", "precio_referencial", "tiempo_entrega_pactado",
                             "fecha_ultimo_suministro", "estado"],
       [(i, r, p, pr, t, Raw(D(f)), e) for i, (r, p, pr, t, f, e) in enumerate(rec_prov, 1)])
OBS = [None, None, None, "Acceso restringido por bloqueo de vía", "Familias damnificadas en albergue temporal",
       "Coordinar entrega con el alcalde distrital", "Requiere vehículo 4x4", None]
insert("solicitud", ["id_solicitud", "id_zona", "id_emergencia", "fecha_solicitud", "nivel_prioridad", "estado", "observaciones"],
       [(s["id"], s["zona"], s["ie"], Raw(T(s["h"])), s["prio"], s["estado"], R.choice(OBS)) for s in solicitudes])
insert("detalle_solicitud", ["id_detalle_solicitud", "id_solicitud", "id_recurso", "cantidad_solicitada", "cantidad_asignada"],
       [(i, s, r, float(c), float(a) if a is not None else None) for i, (s, r, c, a) in enumerate(det_sol, 1)])
insert("distribucion", ["id_distribucion", "id_solicitud", "id_asignacion", "fecha_programada", "fecha_entrega_real", "ruta_asignada",
                        "aprobacion_riesgo", "estado"],
       [(d["id"], d["sol"], d["asig"], Raw(T(d["prog"])), Raw(T(d["entrega"])) if d["entrega"] is not None else None,
         d["ruta"], d["riesgo"], d["estado"]) for d in distribuciones])
insert("detalle_distribucion", ["id_detalle_distribucion", "id_distribucion", "id_recurso", "cantidad_entregada"],
       [(i, d, r, float(c)) for i, (d, r, c) in enumerate(det_dist, 1)])

SECUENCIAS = {
    1: [("emergencia", "id_emergencia"), ("zona", "id_zona"), ("capacitacion", "id_capacitacion"), ("personal", "id_personal"),
        ("personal_competencia", "id_personal_competencia"), ("personal_especialidad", "id_personal_especialidad"),
        ("personal_capacitacion", "id_personal_capacitacion"), ("brigada", "id_brigada"), ("brigada_miembro", "id_brigada_miembro"),
        ("asignacion", "id_asignacion"), ("asignacion_personal", "id_asignacion_personal"),
        ("seguimiento_asignacion", "id_seguimiento")],
    2: [("disponibilidad_personal", "id_disponibilidad")],
    3: [("proveedor", "id_proveedor"), ("recurso_suministro", "id_recurso"), ("recurso_proveedor", "id_recurso_proveedor"),
        ("solicitud", "id_solicitud"), ("detalle_solicitud", "id_detalle_solicitud"), ("distribucion", "id_distribucion"),
        ("detalle_distribucion", "id_detalle_distribucion")]}
for n, parte in PARTES.items():
    parte.append("\n-- Sincronizar las secuencias de identidad")
    for t, c in SECUENCIAS[n]:
        parte.append(f"SELECT setval(pg_get_serial_sequence('{t}', '{c}'), (SELECT max({c}) FROM {t}));")
    parte.append("\nCOMMIT;\n")
    archivo = DIR_SALIDA / f"03_poblacion_parte{n}.sql"
    archivo.write_text("\n".join(parte), encoding="utf-8")
    print(f"{archivo.name}: {archivo.stat().st_size / 1024:.0f} KB")
print(f"personal={len(personas)} asignaciones={len(asignaciones)} disponibilidad={len(disp_rows)} "
      f"solicitudes={len(solicitudes)} distribuciones={len(distribuciones)}")
