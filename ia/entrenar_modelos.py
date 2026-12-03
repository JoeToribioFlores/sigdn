"""
SIGDN - Entrenamiento de los modelos del Motor IA (EXT-01).

Lee el historial desde las vistas ia.v_dataset_ranking e ia.v_dataset_prioridad,
entrena con scikit-learn y genera database/04_modelos_ia.sql con los
coeficientes. La predicción se ejecuta dentro de PostgreSQL (funciones ia.*),
por lo que no se necesita ningún servidor adicional.

Modelos:
  1. ranking_personal     Regresión logística binaria: probabilidad de que la
                          intervención de un candidato termine con éxito.
  2. prioridad_solicitud  Regresión logística multinomial: BAJA/MEDIA/ALTA/CRITICA.

Uso:
  pip install -r requirements.txt
  set DATABASE_URL=postgresql://postgres:CLAVE@db.xxxx.supabase.co:5432/postgres
  python entrenar_modelos.py            # genera el SQL
  python entrenar_modelos.py --aplicar  # además lo ejecuta en la BD
"""
import argparse
import json
import os
from pathlib import Path

import numpy as np
import psycopg
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, f1_score, roc_auc_score
from sklearn.preprocessing import StandardScaler

F_RANKING = ["f_especialidad", "f_competencia", "f_certificaciones", "f_experiencia",
             "f_experiencia_tipo", "f_historial", "f_carga"]
F_PRIORIDAD = ["f_riesgo", "f_poblacion", "f_severidad", "f_recursos_criticos", "f_volumen"]
CLASES = ["BAJA", "MEDIA", "ALTA", "CRITICA"]
SALIDA = Path(__file__).resolve().parent.parent / "database" / "04_modelos_ia.sql"


def leer(conn, vista, etiqueta):
    fecha = "fecha_asignacion" if "ranking" in vista else "fecha_solicitud"
    filas = conn.execute(f"SELECT x, {etiqueta} FROM {vista} ORDER BY {fecha}").fetchall()
    return [f[0] for f in filas], [f[1] for f in filas]


def matriz(xs, feats):
    return np.array([[float(x[f]) for f in feats] for x in xs])


def corte_temporal(n, prop=0.8):
    k = int(n * prop)
    return slice(0, k), slice(k, n)


def modelo_base(conn, nombre):
    return conn.execute("SELECT coeficientes FROM ia.modelo WHERE nombre = %s AND version = 0", (nombre,)).fetchone()[0]


def logit_base(coef, X, feats):
    return coef["intercepto"] + X @ np.array([coef["pesos"][f] for f in feats])


def entrenar_ranking(conn):
    xs, y = leer(conn, "ia.v_dataset_ranking", "exito")
    X, y = matriz(xs, F_RANKING), np.array(y, dtype=int)
    tr, te = corte_temporal(len(y))
    sc = StandardScaler().fit(X[tr])
    lr = LogisticRegression(C=1.0, max_iter=1000).fit(sc.transform(X[tr]), y[tr])
    p = lr.predict_proba(sc.transform(X[te]))[:, 1]
    base = logit_base(modelo_base(conn, "ranking_personal"), X[te], F_RANKING)
    metricas = {
        "registros_entrenamiento": int(tr.stop), "registros_prueba": int(len(y) - tr.stop),
        "auc": round(roc_auc_score(y[te], p), 3),
        "exactitud": round(accuracy_score(y[te], (p >= 0.5).astype(int)), 3),
        "auc_linea_base": round(roc_auc_score(y[te], base), 3),
        "validacion": "temporal 80/20 (se prueba con las intervenciones más recientes)",
    }
    # Modelo final con todo el historial.
    sc = StandardScaler().fit(X)
    lr = LogisticRegression(C=1.0, max_iter=1000).fit(sc.transform(X), y)
    coef = {
        "intercepto": round(float(lr.intercept_[0]), 6),
        "pesos": {f: round(float(w), 6) for f, w in zip(F_RANKING, lr.coef_[0])},
        "media": {f: round(float(m), 6) for f, m in zip(F_RANKING, sc.mean_)},
        "desv": {f: round(float(s), 6) for f, s in zip(F_RANKING, sc.scale_)},
    }
    return coef, metricas


def entrenar_prioridad(conn):
    xs, y = leer(conn, "ia.v_dataset_prioridad", "prioridad")
    X, y = matriz(xs, F_PRIORIDAD), np.array(y)
    tr, te = corte_temporal(len(y))
    sc = StandardScaler().fit(X[tr])
    lr = LogisticRegression(C=1.0, max_iter=2000).fit(sc.transform(X[tr]), y[tr])
    pred = lr.predict(sc.transform(X[te]))
    b = modelo_base(conn, "prioridad_solicitud")
    base = [max(CLASES, key=lambda c: b["intercepto"][c] + sum(b["pesos"][c][f] * x[i] for i, f in enumerate(F_PRIORIDAD)))
            for x in X[te]]
    metricas = {
        "registros_entrenamiento": int(tr.stop), "registros_prueba": int(len(y) - tr.stop),
        "exactitud": round(accuracy_score(y[te], pred), 3),
        "f1_macro": round(f1_score(y[te], pred, average="macro"), 3),
        "exactitud_linea_base": round(accuracy_score(y[te], base), 3),
        "validacion": "temporal 80/20 (se prueba con las solicitudes más recientes)",
    }
    sc = StandardScaler().fit(X)
    lr = LogisticRegression(C=1.0, max_iter=2000).fit(sc.transform(X), y)
    idx = {c: i for i, c in enumerate(lr.classes_)}
    coef = {
        "clases": CLASES,
        "intercepto": {c: round(float(lr.intercept_[idx[c]]), 6) for c in CLASES},
        "pesos": {c: {f: round(float(w), 6) for f, w in zip(F_PRIORIDAD, lr.coef_[idx[c]])} for c in CLASES},
        "media": {f: round(float(m), 6) for f, m in zip(F_PRIORIDAD, sc.mean_)},
        "desv": {f: round(float(s), 6) for f, s in zip(F_PRIORIDAD, sc.scale_)},
    }
    return coef, metricas


def sql_modelo(nombre, algoritmo, feats, coef, metricas):
    lit = lambda o: "'" + json.dumps(o, ensure_ascii=False).replace("'", "''") + "'"
    arr = "ARRAY[" + ", ".join(f"'{f}'" for f in feats) + "]"
    return (f"UPDATE ia.modelo SET activo = FALSE WHERE nombre = '{nombre}';\n"
            f"INSERT INTO ia.modelo (nombre, version, algoritmo, caracteristicas, coeficientes, metricas, activo)\n"
            f"SELECT '{nombre}', COALESCE(max(version), 0) + 1, '{algoritmo}', {arr},\n"
            f"       {lit(coef)}::jsonb,\n       {lit(metricas)}::jsonb, TRUE\n"
            f"  FROM ia.modelo WHERE nombre = '{nombre}';\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default=os.environ.get("DATABASE_URL"), help="cadena de conexión PostgreSQL")
    ap.add_argument("--aplicar", action="store_true", help="ejecutar el SQL generado en la BD")
    a = ap.parse_args()
    if not a.db:
        raise SystemExit("Defina DATABASE_URL o use --db")
    with psycopg.connect(a.db, autocommit=True) as conn:
        c_r, m_r = entrenar_ranking(conn)
        c_p, m_p = entrenar_prioridad(conn)
        sql = ("-- =============================================================================\n"
               "--  SIGDN – Modelos entrenados del Motor IA (generado por ia/entrenar_modelos.py)\n"
               "--  Ejecutar después de las 3 partes de 03_poblacion. Activa la nueva versión de cada modelo;\n"
               "--  las anteriores quedan guardadas en ia.modelo (trazabilidad, RNF-30).\n"
               "-- =============================================================================\n"
               "BEGIN;\n\n"
               + sql_modelo("ranking_personal", "Regresión logística (scikit-learn)", F_RANKING, c_r, m_r) + "\n"
               + sql_modelo("prioridad_solicitud", "Regresión logística multinomial (scikit-learn)", F_PRIORIDAD, c_p, m_p)
               + "\nCOMMIT;\n")
        SALIDA.write_text(sql, encoding="utf-8")
        print("ranking_personal   ", json.dumps(m_r, ensure_ascii=False))
        print("prioridad_solicitud", json.dumps(m_p, ensure_ascii=False))
        print("pesos ranking      ", c_r["pesos"])
        print(f"Generado {SALIDA}")
        if a.aplicar:
            conn.execute(sql)
            print("Modelos aplicados en la base de datos.")


if __name__ == "__main__":
    main()
