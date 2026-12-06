# Colombians-abroad — Migración internacional de colombianos

Proyecto **data lakehouse en Databricks** que analiza la migración internacional de personas colombianas combinando dos fuentes:

* **Migración** — portal de Datos Abiertos de Colombia (datos.gov.co, dataset Socrata `y399-rzwf`): personas, países destino, fechas, edad, nivel académico y ubicación.
* **Indicadores macroeconómicos** — World Bank API v2: PIB per cápita, población y desempleo de los países destino.

El proyecto implementa la **arquitectura medallón** (Bronze → Silver → Gold) con reglas de calidad de datos (DQL), modelo estrella en Gold, dashboard y un reto de Machine Learning.

## Estructura del repositorio

```text
Colombians-abroad/
├── databricks.yml                                  # Declarative Automation Bundle (job de ingesta Bronze)
├── README.md
└── notebooks/
    ├── 00_Initial_configuration.ipynb               # Creación del catálogo y esquemas (una sola vez)
    ├── 00_Config.ipynb                              # Configuración compartida Silver/Gold
    ├── 01_Bronze_ingestion.ipynb                    # Ingesta histórica Bronze (Socrata + World Bank)
    ├── 01b_Ingesta_Incremental_Bronze (task).ipynb  # Ingesta incremental por watermark mensual
    ├── 02_Silver_transformation_DQL.ipynb           # Transformación, tipado y reglas DQL (rechazados)
    ├── 03_Gold_modelling.ipynb                      # Modelo estrella: dims, fact y tablas de análisis
    ├── 04_MachineLearning_Gold.ipynb                # K-Means + regresión del volumen migratorio
    ├── colombianos_exterior_gold.lvdash.json        # AI/BI dashboard (Gold)
    ├── dashboard_gold_colombianos_exterior.sql     # Consultas SQL del dashboard
    └── image_1789514869482.png                      # Evidencia de muestra de la fuente
```

## Requisitos

* Workspace de **Databricks** con Unity Catalog habilitado.
* Compute **serverless** (los notebooks están probados en serverless; no usan `.cache()`, que no está soportado ahí).
* Permisos `CREATE CATALOG / SCHEMA / TABLE` en el metastore.
* Las fuentes son APIs públicas: no se requiere ninguna API key (el token de Socrata es opcional y se deja en `None`; en producción cargarlo desde Databricks Secrets).

## Ejecución (orden)

1. `00_Initial_configuration` — crea el catálogo `colombianos_exterior` y los esquemas `bronze`, `silver`, `dql`, `gold`.
2. `01_Bronze_ingestion` — carga histórica inicial a Bronze (~1.83M registros de migración + indicadores del Banco Mundial).
3. `01b_Ingesta_Incremental_Bronze (task)` — ejecuciones siguientes, incrementales por watermark de `fecha_de_registro` (YYYY-MM).
4. `02_Silver_transformation_DQL` — limpia, tipa y valida; los rechazados van a `dql.registros_rechazados` con su motivo; Silver se reconstruye de forma idempotente.
5. `03_Gold_modelling` — construye el modelo estrella (`dim_pais`, `dim_tiempo`, `fact_migracion_mensual`) y las tablas de análisis (`top_paises_destino`, `perfil_demografico`, `migracion_vs_indicadores`, `resumen_kpis`).
6. `04_MachineLearning_Gold` — clustering K-Means por país y regresión del volumen anual de migración con features lag (Spark MLlib).
7. Dashboard `colombianos_exterior_gold` — importar el `.lvdash.json` desde el workspace de Databricks.

## Despliegue con bundle (opcional)

Con la CLI de Databricks y autenticación configurada:

```bash
databricks bundle deploy   # publica el job 'pipeline-medallion' (tarea de ingesta Bronze)
databricks bundle run       # ejecuta el job
```

## Resultados del ML

* **Clustering** (K-Means, k=5, silueta 0.32): tipología de 167 países destino según indicadores.
* **Regresión** del volumen anual país-año: gana la Regresión Lineal (R² 0.945, MAE ≈ 404 registros) sobre Random Forest / Árbol / GBT; la señal dominante es la inercia migratoria (lag t-1).

## Notas de calidad de datos

* Bronze es **append-only**: conserva versiones y registros que la fuente luego reclasifica.
* Las reglas DQL rechazan fechas/edades inválidas y coordenadas/ISO3 incorrectos cuando vienen informados; los valores ausentes pasan como nulos identificados.
* La validación del incremental falla solo si faltan en Bronze filas que existen en la API (`diferencia > 0`).

## Licencia

Uso académico (proyecto de clase). Fuentes: Datos Abiertos Colombia (datos.gov.co) y World Bank API.
