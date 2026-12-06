# 🇨🇴Colombians abroad — Migración internacional de colombianos

<a id="spanish"></a>
<details>
<summary><b>🇪🇸 Español</b> — haz clic para desplegar</summary>
Proyecto data lakehouse en Databricks que analiza la migración internacional de personas colombianas combinando dos fuentes:

* **Migración** — portal de Datos Abiertos de Colombia (datos.gov.co, dataset Socrata `y399-rzwf`): personas, países destino, fechas, edad, nivel académico y ubicación.
* **Indicadores macroeconómicos** — World Bank API v2: PIB per cápita, población y desempleo de los países destino.

El proyecto implementa la **arquitectura medallón** (Bronze → Silver → Gold) con reglas de calidad de datos (DQL), modelo estrella en Gold, dashboard, un reto de Machine Learning y una app de resultados en Streamlit.

![Arquitectura del pipeline medallón](docs/img/arquitecture.png)

### Estructura del repositorio

```text
Colombians-abroad/
├── databricks.yml                                  # Declarative Automation Bundle (job incremental_medallion_flow)
├── README.md
├── app-ml-colombianos/                             # App Streamlit de resultados (desplegada en Databricks Apps)
│   ├── app.py                                      # Dashboard: KPIs, modelos, clusters, importancia, contexto
│   ├── app.yaml                                    # Configuración de la app (command, variables de entorno)
│   └── requirements.txt
├── docs/
│   ├── img/                                        # Figuras del README
│   └── pdf/app_overview.pdf                        # Documentación de la app
└── notebooks/
    ├── 00_Initial_configuration.ipynb               # Creación del catálogo y esquemas (una sola vez)
    ├── 00_Config.ipynb                              # Configuración compartida (catálogo, tablas, fuentes)
    ├── 01_Bronze_ingestion.ipynb                    # Ingesta histórica Bronze (Socrata + World Bank)
    ├── 01b_Ingesta_Incremental_Bronze (task).ipynb  # Ingesta incremental por watermark mensual
    ├── 02_Silver_transformation_DQL.ipynb           # Transformación, tipado y reglas DQL (rechazados)
    ├── 03_Gold_modelling.ipynb                      # Modelo estrella: dims, fact y tablas de análisis
    ├── 04_MachineLearning_Gold.ipynb                # K-Means + regresión del volumen migratorio
    ├── 05_ML_results_materialize.ipynb              # Materializa los resultados del estudio en tablas gold.ml_*
    ├── colombianos_exterior_gold.lvdash.json        # AI/BI dashboard (Gold)
    ├── dashboard_gold_colombianos_exterior.sql     # Consultas SQL del dashboard
    └── image_1789514869482.png                      # Evidencia de muestra de la fuente
```

### Requisitos

* Workspace de **Databricks** con Unity Catalog habilitado.
* Compute **serverless** (los notebooks están probados en serverless; no usan `.cache()`, que no está soportado ahí).
* Permisos `CREATE CATALOG / SCHEMA / TABLE` en el metastore.
* Las fuentes son APIs públicas: no se requiere ninguna API key (el token de Socrata es opcional y se deja en `None`; en producción cargarlo desde Databricks Secrets).

### Ejecución (orden)

1. `00_Initial_configuration` — crea el catálogo `colombianos_exterior` y los esquemas `bronze`, `silver`, `dql`, `gold`.
2. `01_Bronze_ingestion` — carga histórica inicial a Bronze (~1.83M registros de migración + indicadores del Banco Mundial).
3. `01b_Ingesta_Incremental_Bronze (task)` — ejecuciones siguientes, incrementales por watermark de `fecha_de_registro` (YYYY-MM).
4. `02_Silver_transformation_DQL` — limpia, tipa y valida; los rechazados van a `dql.registros_rechazados` con su motivo; Silver se reconstruye de forma idempotente.
5. `03_Gold_modelling` — construye el modelo estrella (`dim_pais`, `dim_tiempo`, `fact_migracion_mensual`) y las tablas de análisis (`top_paises_destino`, `perfil_demografico`, `migracion_vs_indicadores`, `resumen_kpis`).
6. `04_MachineLearning_Gold` — clustering K-Means por país y regresión del volumen anual de migración con features lag (Spark MLlib).
7. `05_ML_results_materialize` — persiste los resultados del estudio en `gold.ml_clusteres_pais`, `gold.ml_metricas_modelo`, `gold.ml_importancia_features` y `gold.ml_predicciones`.
8. Dashboard `colombianos_exterior_gold` — importar el `.lvdash.json` desde el workspace de Databricks.

### Despliegue con bundle (opcional)

Con la CLI de Databricks y autenticación configurada:

```bash
databricks bundle deploy   # publica el job 'incremental_medallion_flow' (ingesta incremental → Silver → Gold)
databricks bundle run      # ejecuta el job
```

### Resultados del ML

* **Clustering** (K-Means, k=5, silueta 0.32): tipología de 167 países destino según indicadores.
* **Regresión** del volumen anual país-año: gana la Regresión Lineal (R² 0.945, MAE ≈ 404 registros) sobre Random Forest / Árbol / GBT; la señal dominante es la inercia migratoria (lag t-1).

| Clustering | Comparativa de modelos |
| --- | --- |
| ![Resultados del clustering K-Means](docs/img/clusters_overview.png) | ![Regresión Lineal vs Random Forest](docs/img/linealReg_vs_RandomForest.png) |

| Importancia de variables | Perfil de clústeres |
| --- | --- |
| ![Importancia de las variables](docs/img/variable_relevance.png) | ![Perfil de los 5 clústeres](docs/img/perfil_clusters.png) |

### App de resultados

Los resultados del estudio también se exploran en una **app Streamlit desplegada en Databricks Apps**:

* **App**: [colombians-ml-results](https://colombians-ml-results-7474655500673381.aws.databricksapps.com)
* **Stack**: Streamlit + `databricks-sql-connector` + SDK de Databricks; lee las tablas `gold.resumen_kpis` y `gold.ml_*` mediante un service principal con permisos de solo lectura.
* **Secciones**: KPIs del estudio, comparativa de modelos, predicción vs real, clusters de países, importancia de variables y contexto migratorio.
* **Documentación**: [Ver PDF de la app (app_overview.pdf)](docs/pdf/app_overview.pdf)

### Notas de calidad de datos

* Bronze es **append-only**: conserva versiones y registros que la fuente luego reclasifica.
* Las reglas DQL rechazan fechas/edades inválidas y coordenadas/ISO3 incorrectos cuando vienen informados; los valores ausentes pasan como nulos identificados.
* La validación del incremental falla solo si faltan en Bronze filas que existen en la API (`diferencia > 0`).

### Licencia

Uso académico (proyecto de clase). Fuentes: Datos Abiertos Colombia (datos.gov.co) y World Bank API.
</details>

<a id="english"></a>
<details>
<summary><b>🇬🇧 English</b> — click to expand</summary>

Data **lakehouse project on Databricks** analyzing international migration of Colombian people by combining two sources:

* **Migration** — Colombia's Open Data portal (datos.gov.co, Socrata dataset `y399-rzwf`): people, destination countries, dates, age, academic level and location.
* **Macroeconomic indicators** — World Bank API v2: GDP per capita, population and unemployment of destination countries.

The project implements the **medallion architecture** (Bronze → Silver → Gold) with data quality rules (DQL), a Gold star schema, a dashboard, a Machine Learning study and a Streamlit results app.

![Medallion pipeline architecture](docs/img/arquitecture.png)

### Repository structure

```text
Colombians-abroad/
├── databricks.yml                                  # Declarative Automation Bundle (incremental_medallion_flow job)
├── README.md
├── app-ml-colombianos/                             # Streamlit results app (deployed on Databricks Apps)
│   ├── app.py                                      # Dashboard: KPIs, models, clusters, feature importance, context
│   ├── app.yaml                                    # App configuration (command, environment variables)
│   └── requirements.txt
├── docs/
│   ├── img/                                        # README figures
│   └── pdf/app_overview.pdf                        # App documentation
└── notebooks/
    ├── 00_Initial_configuration.ipynb               # Catalog and schema creation (one-time)
    ├── 00_Config.ipynb                              # Shared configuration (catalog, tables, sources)
    ├── 01_Bronze_ingestion.ipynb                    # Historical Bronze ingestion (Socrata + World Bank)
    ├── 01b_Ingesta_Incremental_Bronze (task).ipynb  # Incremental ingestion by monthly watermark
    ├── 02_Silver_transformation_DQL.ipynb           # Transformation, typing and DQL rules (rejected rows)
    ├── 03_Gold_modelling.ipynb                      # Star schema: dims, fact and analysis tables
    ├── 04_MachineLearning_Gold.ipynb                # K-Means + migration volume regression
    ├── 05_ML_results_materialize.ipynb              # Persists study results into gold.ml_* tables
    ├── colombianos_exterior_gold.lvdash.json        # AI/BI dashboard (Gold)
    ├── dashboard_gold_colombianos_exterior.sql     # Dashboard SQL queries
    └── image_1789514869482.png                      # Sample evidence of the source
```

### Requirements

* **Databricks** workspace with Unity Catalog enabled.
* **Serverless** compute (the notebooks were tested on serverless; they avoid `.cache()`, which is unsupported there).
* `CREATE CATALOG / SCHEMA / TABLE` permissions on the metastore.
* Both sources are public APIs: no API key required (the Socrata token is optional and left as `None`; in production, load it from Databricks Secrets).

### Execution (order)

1. `00_Initial_configuration` — creates the `colombianos_exterior` catalog and the `bronze`, `silver`, `dql`, `gold` schemas.
2. `01_Bronze_ingestion` — initial historical load into Bronze (~1.83M migration records + World Bank indicators).
3. `01b_Ingesta_Incremental_Bronze (task)` — subsequent runs, incremental by `fecha_de_registro` (YYYY-MM) watermark.
4. `02_Silver_transformation_DQL` — cleans, types and validates; rejected rows go to `dql.registros_rechazados` with a reason; Silver is rebuilt idempotently.
5. `03_Gold_modelling` — builds the star schema (`dim_pais`, `dim_tiempo`, `fact_migracion_mensual`) and analysis tables (`top_paises_destino`, `perfil_demografico`, `migracion_vs_indicadores`, `resumen_kpis`).
6. `04_MachineLearning_Gold` — K-Means clustering by country and regression of annual migration volume with lag features (Spark MLlib).
7. `05_ML_results_materialize` — persists the study results into `gold.ml_clusteres_pais`, `gold.ml_metricas_modelo`, `gold.ml_importancia_features` and `gold.ml_predicciones`.
8. `colombianos_exterior_gold` dashboard — import the `.lvdash.json` from the Databricks workspace.

### Bundle deployment (optional)

With the Databricks CLI and authentication configured:

```bash
databricks bundle deploy   # publishes the 'incremental_medallion_flow' job (incremental ingestion → Silver → Gold)
databricks bundle run      # runs the job
```

### ML results

* **Clustering** (K-Means, k=5, silhouette 0.32): typology of 167 destination countries by indicators.
* **Regression** of annual country-year volume: Linear Regression wins (R² 0.945, MAE ≈ 404 records) over Random Forest / Decision Tree / GBT; the dominant signal is migration inertia (lag t-1).

| Clustering | Model comparison |
| --- | --- |
| ![K-Means clustering results](docs/img/clusters_overview.png) | ![Linear Regression vs Random Forest](docs/img/linealReg_vs_RandomForest.png) |

| Feature importance | Cluster profile |
| --- | --- |
| ![Feature importance](docs/img/variable_relevance.png) | ![Profile of the 5 clusters](docs/img/perfil_clusters.png) |

### Results app

The study results can also be explored in a **Streamlit app deployed on Databricks Apps**:

* **App**: [colombians-ml-results](https://colombians-ml-results-7474655500673381.aws.databricksapps.com)
* **Stack**: Streamlit + `databricks-sql-connector` + Databricks SDK; reads the `gold.resumen_kpis` and `gold.ml_*` tables through a read-only service principal.
* **Sections**: study KPIs, model comparison, prediction vs actual, country clusters, feature importance and migration context.
* **Documentation**: [App overview PDF (app_overview.pdf)](docs/pdf/app_overview.pdf)

### Data quality notes

* Bronze is **append-only**: it keeps versions and records that the source later reclassifies.
* DQL rules reject invalid dates/ages and incorrect coordinates/ISO3 when provided; missing values pass through as identified nulls.
* Incremental validation only fails if Bronze is missing rows that exist in the API (`diferencia > 0`).

### License

Academic use (class project). Sources: Datos Abiertos Colombia (datos.gov.co) and World Bank API.

</details>
