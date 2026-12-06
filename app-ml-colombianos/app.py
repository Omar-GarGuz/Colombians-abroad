import os

import pandas as pd
import plotly.express as px
import streamlit as st
from databricks import sql
from databricks.sdk.core import Config

st.set_page_config(page_title="Colombianos en el exterior — Resultados ML", page_icon="🌎", layout="wide")

CATALOG = "colombianos_exterior"
GOLD = f"{CATALOG}.gold"
HTTP_PATH = os.environ["DATABRICKS_HTTP_PATH"]
cfg = Config()


_FALLBACK_SP = {"activo": False}


@st.cache_resource
def get_connection():
    """Conexión al SQL warehouse. Intenta primero el token del usuario (user
    authorization); si ese camino falla, autentica como service principal de la
    app (camino verificado con permisos sobre gold)."""
    host = cfg.host.replace("https://", "").replace("http://", "")
    user_token = st.context.headers.get("x-forwarded-access-token")
    if user_token:
        try:
            return sql.connect(
                server_hostname=host,
                http_path=HTTP_PATH,
                access_token=user_token,
                _use_arrow_native_complex_types=False,
            )
        except Exception:
            _FALLBACK_SP["activo"] = True  # sin st.* dentro de funciones cacheadas
    return sql.connect(
        server_hostname=host,
        http_path=HTTP_PATH,
        credentials_provider=lambda: cfg.authenticate,
        _use_arrow_native_complex_types=False,
    )


@st.cache_data(ttl=600)
def query(sql_text: str) -> pd.DataFrame:
    # La conexión es un recurso cacheado: nunca se cierra aquí; solo se cierra el cursor.
    conn = get_connection()
    with conn.cursor() as cur:
        cur.execute(sql_text)
        return cur.fetchall_arrow().to_pandas()


# ------------------------------------------------------------------ Encabezado
st.title("🌎 Colombianos en el exterior — Resultados del estudio de ML")
st.caption(
    "Migración internacional de personas colombianas (datos.gov.co) enriquecida con indicadores "
    "del Banco Mundial. Modelo estrella Gold, clustering K-Means y regresión del volumen migratorio."
)

# ------------------------------------------------------------------ 1. KPIs del estudio
metricas = query(f"SELECT modelo, tipo, rmse_log, mae_log, r2, mae_registros FROM {GOLD}.ml_metricas_modelo")
kpis = query(f"SELECT total_registros, numero_paises, pais_principal, edad_media, anio_con_mas_registros FROM {GOLD}.resumen_kpis").iloc[0]

mejor = metricas[metricas["modelo"] == "RegresionLineal"].iloc[0]
silueta = metricas[metricas["tipo"] == "clustering"].iloc[0]["r2"]

if _FALLBACK_SP["activo"]:
    st.caption("ℹ️ Conectado con la identidad de la app: el token de tu sesión no pudo abrir la sesión SQL.")

c1, c2, c3, c4 = st.columns(4)
c1.metric("R² del modelo (Regresión Lineal)", f"{mejor['r2']:.4f}", "mejor modelo del estudio")
c2.metric("MAE en registros", f"{mejor['mae_registros']:,.0f}", f"RMSE log {mejor['rmse_log']:.4f}")
c3.metric("Silueta K-Means (k=5)", f"{silueta:.4f}", "167 países tipificados")
c4.metric("Registros históricos representados", f"{kpis['total_registros']:,.0f}", f"principal destino: {kpis['pais_principal']}")

st.subheader("Comparativa de modelos (test 2024–2025, split temporal)")
st.dataframe(metricas.sort_values("rmse_log"), use_container_width=True, hide_index=True)
st.info(
    "La Regresión Lineal gana sobre Árbol, Random Forest y GBT: la señal dominante es la inercia "
    "migratoria (volumen del año anterior). Reentrenar diario no aporta: los resultados se leen de estas tablas."
)

# ------------------------------------------------------------------ 2. Predicción vs real
st.header("1. Predicción del volumen migratorio (test 2024–2025)")
pred = query(f"SELECT pais_iso3, anio, registros_real, registros_pred, residual FROM {GOLD}.ml_predicciones")

tab1, tab2 = st.tabs(["Real vs predicho", "Destinos grandes"])
with tab1:
    fig = px.scatter(
        pred, x="registros_real", y="registros_pred", color="anio",
        hover_data=["pais_iso3", "anio", "residual"], log_x=True, log_y=True,
        labels={"registros_real": "Registros reales", "registros_pred": "Registros predichos"},
        title="Real vs predicho en escala log (la diagonal es la predicción perfecta)",
    )
    fig.add_shape(type="line", x0=pred.registros_real.min(), y0=pred.registros_real.min(),
                  x1=pred.registros_real.max(), y1=pred.registros_real.max(), line=dict(dash="dash", color="red"))
    st.plotly_chart(fig, use_container_width=True)
with tab2:
    top = pred.sort_values("registros_real", ascending=False).head(15)
    fig = px.bar(top, x="pais_iso3", y=["registros_real", "registros_pred"], barmode="group",
                 color_discrete_sequence=["#1f77b4", "#ff7f0e"], labels={"value": "registros", "variable": "serie"},
                 title="Destinos con mayor volumen: real vs predicho")
    st.plotly_chart(fig, use_container_width=True)

pais_sel = st.selectbox("Ver un país en detalle:", sorted(pred["pais_iso3"].unique()))
st.dataframe(pred[pred["pais_iso3"] == pais_sel].sort_values("anio"), use_container_width=True, hide_index=True)

# ------------------------------------------------------------------ 3. Clusters
st.header("2. Tipología de destinos — K-Means (k=5)")
clusters = query(
    f"SELECT c.pais_iso3, p.nombre_pais, c.cluster_id, c.total_reg, c.pct_fem, "
    f"c.pib_pc_medio, c.desempleo_medio, c.log_volumen "
    f"FROM {GOLD}.ml_clusteres_pais c JOIN {GOLD}.dim_pais p ON c.pais_iso3 = p.pais_iso3"
)
clusters["cluster"] = "C" + clusters["cluster_id"].astype(str)

col1, col2 = st.columns([3, 2])
with col1:
    fig = px.scatter(
        clusters, x="pib_pc_medio", y="log_volumen", color="cluster", log_x=True,
        hover_data=["pais_iso3", "nombre_pais", "desempleo_medio", "pct_fem"],
        labels={"pib_pc_medio": "PIB per cápita medio (USD, log)", "log_volumen": "log10(registros)"},
        title="Arquetipos: volumen migratorio vs renta del destino",
    )
    st.plotly_chart(fig, use_container_width=True)
with col2:
    sizes = clusters.groupby("cluster").size().reset_index(name="n_paises")
    fig = px.bar(sizes, x="cluster", y="n_paises", color="cluster", title="Países por arquetipo")
    st.plotly_chart(fig, use_container_width=True)

cluster_sel = st.multiselect("Explorar arquetipo(s):", sorted(clusters["cluster"].unique()),
                             default=sorted(clusters["cluster"].unique()))
if cluster_sel:
    st.dataframe(
        clusters[clusters["cluster"].isin(cluster_sel)]
        .sort_values("total_reg", ascending=False)[["pais_iso3", "nombre_pais", "cluster", "total_reg", "pct_fem", "pib_pc_medio", "desempleo_medio"]],
        use_container_width=True, hide_index=True,
    )

# ------------------------------------------------------------------ 4. Feature importance
st.header("3. Importancia de las variables del modelo")
imp = query(f"SELECT feature, coef_lr, importancia_rf FROM {GOLD}.ml_importancia_features")

colA, colB = st.columns(2)
with colA:
    fig = px.bar(imp.sort_values("coef_lr"), x="coef_lr", y="feature", orientation="h",
                 color="coef_lr", color_continuous_scale="RdBu",
                 labels={"coef_lr": "coeficiente Regresión Lineal"},
                 title="Coeficientes (target = log1p registros): dominan los lags de migración")
    st.plotly_chart(fig, use_container_width=True)
with colB:
    fig = px.bar(imp.sort_values("importancia_rf"), x="importancia_rf", y="feature", orientation="h",
                 color="importancia_rf", color_continuous_scale="Blues",
                 labels={"importancia_rf": "importancia Random Forest"},
                 title="Importancias del Random Forest (coincide: f_mig_t1 es la clave)")
    st.plotly_chart(fig, use_container_width=True)

# ------------------------------------------------------------------ 5. Contexto migratorio
st.header("4. Contexto migratorio (capa Gold)")
serie = query(
    f"SELECT fecha_mes, SUM(cantidad_registros) AS registros FROM {GOLD}.fact_migracion_mensual "
    f"WHERE pais_iso3 <> 'UNK' AND fecha_mes <> DATE '1900-01-01' GROUP BY fecha_mes ORDER BY fecha_mes"
)
fig = px.line(serie, x="fecha_mes", y="registros", title="Registros mensuales de colombianos en el exterior")
st.plotly_chart(fig, use_container_width=True)

colX, colY = st.columns(2)
with colX:
    top_paises = query(
        f"SELECT pais_iso3, anio, cantidad_registros, participacion_porcentaje, ranking "
        f"FROM {GOLD}.top_paises_destino WHERE ranking <= 10 ORDER BY anio, ranking"
    )
    ultimo = top_paises["anio"].max()
    fig = px.bar(top_paises[top_paises["anio"] == ultimo].sort_values("ranking"),
                 x="pais_iso3", y="cantidad_registros", color="participacion_porcentaje",
                 title=f"Top 10 destinos ({ultimo})")
    st.plotly_chart(fig, use_container_width=True)
with colY:
    perfil = query(
        f"SELECT rango_edad, genero, cantidad_registros, participacion_porcentaje "
        f"FROM {GOLD}.perfil_demografico"
    )
    fig = px.bar(perfil.groupby(["rango_edad", "genero"], as_index=False)["cantidad_registros"].sum(),
                 x="rango_edad", y="cantidad_registros", color="genero", barmode="group",
                 title="Composición demográfica del fenómeno")
    st.plotly_chart(fig, use_container_width=True)

st.caption(
    "Fuentes: Datos Abiertos Colombia (Socrata y399-rzwf) y World Bank API v2 · Pipeline Bronze→Silver→Gold "
    "(colombianos_exterior) · Resultados ML materializados por 05_ML_results_materialize."
)