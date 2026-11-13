-- =====================================================================
--  DASHBOARD GOLD · COLOMBIANOS EN EL EXTERIOR  (Databricks AI/BI)
--  Fuente única: colombianos_exterior.gold.*  (esquema real, según 03_Gold_modelado)
--  Cada bloque DSxx = 1 dataset en la pestaña Data del dashboard.
--  Los bloques Vxx son validaciones: ejecútalos en el SQL Editor.
-- =====================================================================


-- ---------------------------------------------------------------------
-- DS01 · ds_hechos — 01 · Hechos mensuales (base)
-- Base de KPIs, distribución por edad y género y comparación por país. Excluye solo el miembro de fecha desconocida (1900-01-01).
-- ---------------------------------------------------------------------
WITH top_historico AS (
  SELECT pais_iso3
  FROM colombianos_exterior.gold.fact_migracion_mensual
  WHERE pais_iso3 <> 'UNK'
  GROUP BY pais_iso3
  ORDER BY SUM(cantidad_registros) DESC
  LIMIT 12
)
SELECT
  f.pais_iso3,
  p.nombre_pais,
  CASE WHEN th.pais_iso3 IS NOT NULL THEN p.nombre_pais ELSE 'OTROS PAÍSES' END AS pais_grupo,
  t.fecha                                     AS fecha_mes,
  t.anio,
  t.mes,
  t.trimestre,
  f.rango_edad,
  CASE f.genero
    WHEN 'FEMENINO'   THEN 'Femenino'
    WHEN 'MASCULINO'  THEN 'Masculino'
    WHEN 'NO_BINARIO' THEN 'No binario'
    ELSE 'Desconocido'
  END                                         AS genero,
  f.cantidad_registros,
  CASE WHEN f.genero = 'FEMENINO' THEN f.cantidad_registros ELSE 0 END AS registros_mujeres,
  f.edad_promedio * f.cantidad_registros      AS edad_x_registros
FROM colombianos_exterior.gold.fact_migracion_mensual f
JOIN colombianos_exterior.gold.dim_pais   p ON f.pais_iso3 = p.pais_iso3
JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha
LEFT JOIN top_historico th ON f.pais_iso3 = th.pais_iso3
WHERE t.anio > 0;

-- ---------------------------------------------------------------------
-- DS02 · ds_tendencia — 02 · Tendencia mensual (solo meses cerrados)
-- Serie temporal sin el último mes cargado, que la ingesta incremental trata como incompleto.
-- ---------------------------------------------------------------------
WITH mes_en_curso AS (
  SELECT MAX(fecha) AS fecha FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0
)
SELECT
  t.fecha                                     AS fecha_mes,
  t.anio,
  f.pais_iso3,
  p.nombre_pais,
  CASE f.genero
    WHEN 'FEMENINO'   THEN 'Femenino'
    WHEN 'MASCULINO'  THEN 'Masculino'
    WHEN 'NO_BINARIO' THEN 'No binario'
    ELSE 'Desconocido'
  END                                         AS genero,
  f.rango_edad,
  f.cantidad_registros
FROM colombianos_exterior.gold.fact_migracion_mensual f
JOIN colombianos_exterior.gold.dim_pais   p ON f.pais_iso3 = p.pais_iso3
JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha
CROSS JOIN mes_en_curso m
WHERE t.anio > 0
  AND t.fecha < m.fecha;

-- ---------------------------------------------------------------------
-- DS03 · ds_comparativo — 03 · Comparativo interanual (mismos meses)
-- Compara cada año con el anterior usando solo los meses cerrados presentes en ambos años, para que los años parciales (2013, año en curso) no distorsionen la variación.
-- ---------------------------------------------------------------------
WITH mes_en_curso AS (
  SELECT MAX(fecha) AS fecha FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0
),
mensual AS (
  SELECT t.anio, t.mes, f.pais_iso3, SUM(f.cantidad_registros) AS registros
  FROM colombianos_exterior.gold.fact_migracion_mensual f
  JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha
  CROSS JOIN mes_en_curso m
  WHERE t.anio > 0 AND t.fecha < m.fecha
  GROUP BY t.anio, t.mes, f.pais_iso3
),
meses AS (SELECT DISTINCT anio, mes FROM mensual),
meses_comparables AS (
  SELECT a.anio, a.mes
  FROM meses a
  JOIN meses b ON b.anio = a.anio - 1 AND b.mes = a.mes
),
resumen_periodo AS (
  SELECT anio, COUNT(*) AS meses_comparados, MIN(mes) AS mes_inicio, MAX(mes) AS mes_fin
  FROM meses_comparables
  GROUP BY anio
)
SELECT
  mc.anio,
  rp.meses_comparados,
  rp.mes_inicio,
  rp.mes_fin,
  m.pais_iso3,
  p.nombre_pais,
  SUM(CASE WHEN m.anio = mc.anio     THEN m.registros ELSE 0 END) AS registros_periodo,
  SUM(CASE WHEN m.anio = mc.anio - 1 THEN m.registros ELSE 0 END) AS registros_periodo_anterior
FROM meses_comparables mc
JOIN mensual m          ON m.mes = mc.mes AND m.anio IN (mc.anio, mc.anio - 1)
JOIN resumen_periodo rp ON rp.anio = mc.anio
JOIN colombianos_exterior.gold.dim_pais p     ON p.pais_iso3 = m.pais_iso3
GROUP BY mc.anio, rp.meses_comparados, rp.mes_inicio, rp.mes_fin, m.pais_iso3, p.nombre_pais;

-- ---------------------------------------------------------------------
-- DS04 · ds_ultimo_periodo — 04 · KPI último periodo comparable
-- Mismo cálculo que ds_comparativo restringido al año más reciente (año en curso, meses cerrados).
-- ---------------------------------------------------------------------
WITH mes_en_curso AS (
  SELECT MAX(fecha) AS fecha FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0
),
corte AS (   -- último mes cerrado
  SELECT YEAR(ADD_MONTHS(fecha, -1)) AS anio, MONTH(ADD_MONTHS(fecha, -1)) AS mes_fin
  FROM mes_en_curso
)
SELECT
  c.anio,
  c.mes_fin,
  f.pais_iso3,
  p.nombre_pais,
  SUM(CASE WHEN t.anio = c.anio     THEN f.cantidad_registros ELSE 0 END) AS registros_periodo,
  SUM(CASE WHEN t.anio = c.anio - 1 THEN f.cantidad_registros ELSE 0 END) AS registros_periodo_anterior
FROM colombianos_exterior.gold.fact_migracion_mensual f
JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha
JOIN colombianos_exterior.gold.dim_pais   p ON f.pais_iso3 = p.pais_iso3
CROSS JOIN corte c
WHERE t.anio IN (c.anio, c.anio - 1)
  AND t.mes BETWEEN 1 AND c.mes_fin
GROUP BY c.anio, c.mes_fin, f.pais_iso3, p.nombre_pais;

-- ---------------------------------------------------------------------
-- DS05 · ds_ranking — 05 · Ranking anual de destinos (top 15)
-- Lee la tabla Gold top_paises_destino. Anula la variación interanual del año en curso porque Gold la calcula contra un año completo.
-- ---------------------------------------------------------------------
WITH anio_en_curso AS (
  SELECT MAX(anio) AS anio FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0
)
SELECT
  r.anio,
  r.ranking,
  r.pais_iso3,
  p.nombre_pais,
  r.cantidad_registros,
  r.participacion_porcentaje,
  CASE WHEN r.anio = a.anio THEN NULL
       ELSE r.variacion_interanual_porcentaje END AS variacion_interanual_porcentaje,
  r.anio = a.anio                              AS anio_parcial
FROM colombianos_exterior.gold.top_paises_destino r
JOIN colombianos_exterior.gold.dim_pais p ON r.pais_iso3 = p.pais_iso3
CROSS JOIN anio_en_curso a
WHERE r.ranking <= 15;

-- ---------------------------------------------------------------------
-- DS06 · ds_indicadores — 06 · Registros vs indicadores Banco Mundial
-- Año de referencia = año más reciente con PIB per cápita publicado. Una fila por país con indicadores completos.
-- ---------------------------------------------------------------------
WITH anio_ref AS (
  SELECT MAX(anio) AS anio
  FROM colombianos_exterior.gold.migracion_vs_indicadores
  WHERE ind_ny_gdp_pcap_cd IS NOT NULL
)
SELECT
  i.anio                                         AS anio_referencia,
  i.pais_iso3,
  p.nombre_pais,
  i.cantidad_registros,
  ROUND(i.ind_ny_gdp_pcap_cd, 0)                 AS pib_per_capita_usd,
  ROUND(i.ind_sl_uem_totl_zs, 1)                 AS tasa_desempleo_pct,
  CAST(i.ind_sp_pop_totl AS BIGINT)              AS poblacion,
  ROUND(i.cantidad_registros * 100000.0 / i.ind_sp_pop_totl, 2) AS registros_por_100k_hab
FROM colombianos_exterior.gold.migracion_vs_indicadores i
JOIN anio_ref a ON i.anio = a.anio
JOIN colombianos_exterior.gold.dim_pais p ON i.pais_iso3 = p.pais_iso3
WHERE i.ind_ny_gdp_pcap_cd IS NOT NULL
  AND i.ind_sp_pop_totl > 0;

-- ---------------------------------------------------------------------
-- DS07 · ds_densidad — 07 · Top 15 densidad relativa (por 100.000 hab.)
-- Corrige el sesgo de tamaño. Exige al menos 100 registros en el año para no destacar países con muestras mínimas.
-- ---------------------------------------------------------------------
WITH anio_ref AS (
  SELECT MAX(anio) AS anio
  FROM colombianos_exterior.gold.migracion_vs_indicadores
  WHERE ind_ny_gdp_pcap_cd IS NOT NULL
)
SELECT
  i.anio                                         AS anio_referencia,
  p.nombre_pais,
  i.cantidad_registros,
  CAST(i.ind_sp_pop_totl AS BIGINT)              AS poblacion,
  ROUND(i.cantidad_registros * 100000.0 / i.ind_sp_pop_totl, 2) AS registros_por_100k_hab
FROM colombianos_exterior.gold.migracion_vs_indicadores i
JOIN anio_ref a ON i.anio = a.anio
JOIN colombianos_exterior.gold.dim_pais p ON i.pais_iso3 = p.pais_iso3
WHERE i.ind_sp_pop_totl > 0
  AND i.cantidad_registros >= 100
ORDER BY registros_por_100k_hab DESC
LIMIT 15;

-- ---------------------------------------------------------------------
-- DS08 · ds_trazabilidad — 08 · Calidad y trazabilidad Gold
-- Una fila con controles de reconciliación, cobertura temporal y fecha de última modificación de la tabla de hechos.
-- ---------------------------------------------------------------------
SELECT
  k.total_registros                                         AS total_resumen_kpis,
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.fact_migracion_mensual)                                   AS total_hecho,
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.perfil_demografico)                                       AS total_perfil,
  (SELECT COALESCE(SUM(cantidad_registros), 0) FROM colombianos_exterior.gold.fact_migracion_mensual
     WHERE fecha_mes = DATE'1900-01-01')                                                            AS registros_sin_fecha,
  (SELECT COALESCE(SUM(cantidad_registros), 0) FROM colombianos_exterior.gold.fact_migracion_mensual
     WHERE pais_iso3 = 'UNK')                                                                       AS registros_sin_pais,
  (SELECT MIN(fecha) FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0)                                             AS primer_mes,
  (SELECT MAX(fecha) FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0)                                             AS mes_en_curso_excluido,
  (SELECT COUNT(*) FROM colombianos_exterior.gold.dim_tiempo WHERE anio > 0)                                               AS meses_cubiertos,
  (SELECT COUNT(*) FROM colombianos_exterior.gold.dim_pais WHERE pais_iso3 <> 'UNK')                                       AS paises_en_dimension,
  k.numero_paises,
  k.pais_principal,
  k.anio_con_mas_registros,
  ROUND(k.edad_media, 1)                                    AS edad_media,
  (SELECT MAX(last_altered) FROM colombianos_exterior.information_schema.tables
     WHERE table_schema = 'gold' AND table_name = 'fact_migracion_mensual')                          AS ultima_actualizacion_hecho
FROM colombianos_exterior.gold.resumen_kpis k;


-- =====================================================================
--  VALIDACIONES (ejecutar antes de presentar el dashboard)
-- =====================================================================

-- V01 · Reconciliación de totales entre tablas Gold (todas las columnas deben ser iguales)
SELECT
  (SELECT total_registros FROM colombianos_exterior.gold.resumen_kpis)                       AS resumen_kpis,
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.fact_migracion_mensual)     AS fact_total,
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.perfil_demografico)         AS perfil_total,
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.top_paises_destino)
    + (SELECT COALESCE(SUM(cantidad_registros), 0) FROM colombianos_exterior.gold.fact_migracion_mensual
       WHERE fecha_mes = DATE'1900-01-01')                             AS top_paises_mas_sin_fecha,
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.migracion_vs_indicadores)
    + (SELECT COALESCE(SUM(cantidad_registros), 0) FROM colombianos_exterior.gold.fact_migracion_mensual
       WHERE fecha_mes = DATE'1900-01-01')                             AS indicadores_mas_sin_fecha;

-- V02 · El dataset base del dashboard + registros sin fecha = total del hecho (diferencia debe ser 0)
SELECT
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.fact_migracion_mensual)
  - (SELECT SUM(f.cantidad_registros)
     FROM colombianos_exterior.gold.fact_migracion_mensual f
     JOIN colombianos_exterior.gold.dim_pais p   ON f.pais_iso3 = p.pais_iso3
     JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha
     WHERE t.anio > 0)
  - (SELECT COALESCE(SUM(cantidad_registros), 0) FROM colombianos_exterior.gold.fact_migracion_mensual
     WHERE fecha_mes = DATE'1900-01-01')                               AS diferencia;

-- V03 · Integridad referencial hecho → dimensiones (ambos deben ser 0)
SELECT
  (SELECT COUNT(*) FROM colombianos_exterior.gold.fact_migracion_mensual f
     LEFT ANTI JOIN colombianos_exterior.gold.dim_pais p ON f.pais_iso3 = p.pais_iso3)       AS filas_sin_pais,
  (SELECT COUNT(*) FROM colombianos_exterior.gold.fact_migracion_mensual f
     LEFT ANTI JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha)         AS filas_sin_fecha;

-- V04 · Unicidad del grano del hecho (debe devolver 0 filas)
SELECT pais_iso3, fecha_mes, rango_edad, genero, COUNT(*) AS repeticiones
FROM colombianos_exterior.gold.fact_migracion_mensual
GROUP BY pais_iso3, fecha_mes, rango_edad, genero
HAVING COUNT(*) > 1;

-- V05 · La participación anual de top_paises_destino suma 100 % (tolerancia por redondeo)
SELECT anio, ROUND(SUM(participacion_porcentaje), 2) AS suma_participacion
FROM colombianos_exterior.gold.top_paises_destino
GROUP BY anio
HAVING ABS(SUM(participacion_porcentaje) - 100) > 0.5
ORDER BY anio;

-- V06 · Edad promedio ponderada del dashboard vs resumen_kpis.edad_media (diferencia < 0,01 años)
SELECT
  ROUND(SUM(edad_promedio * cantidad_registros) / SUM(cantidad_registros), 4) AS edad_ponderada_hecho,
  ROUND((SELECT edad_media FROM colombianos_exterior.gold.resumen_kpis), 4)                         AS edad_resumen_kpis
FROM colombianos_exterior.gold.fact_migracion_mensual;

-- V07 · Cobertura de indicadores del Banco Mundial por año (explica qué año usa la página socioeconómica)
SELECT
  anio,
  COUNT(*)                                                       AS paises_con_registros,
  COUNT(ind_ny_gdp_pcap_cd)                                      AS con_pib,
  COUNT(ind_sl_uem_totl_zs)                                      AS con_desempleo,
  COUNT(ind_sp_pop_totl)                                         AS con_poblacion,
  ROUND(100 * SUM(CASE WHEN ind_ny_gdp_pcap_cd IS NOT NULL THEN cantidad_registros END)
            / SUM(cantidad_registros), 1)                        AS pct_registros_con_pib
FROM colombianos_exterior.gold.migracion_vs_indicadores
GROUP BY anio
ORDER BY anio;

-- V08 · Meses por año y detección del mes en curso (el último mes debe verse anómalamente bajo)
SELECT t.anio, t.mes, SUM(f.cantidad_registros) AS registros
FROM colombianos_exterior.gold.fact_migracion_mensual f
JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha
WHERE t.anio >= YEAR(current_date()) - 1
GROUP BY t.anio, t.mes
ORDER BY t.anio, t.mes;

-- V09 · Comparativo: el año completo más reciente debe cuadrar con top_paises_destino
-- Para un año con 12 meses comparables, registros_periodo debe ser igual al total Gold del año
SELECT
  (SELECT SUM(cantidad_registros) FROM colombianos_exterior.gold.top_paises_destino WHERE anio = 2025) AS gold_2025,
  (SELECT SUM(f.cantidad_registros) FROM colombianos_exterior.gold.fact_migracion_mensual f
     JOIN colombianos_exterior.gold.dim_tiempo t ON f.fecha_mes = t.fecha WHERE t.anio = 2025)        AS hecho_2025;

-- V10 · TRAZABILIDAD (Silver, solo diagnóstico): ¿de dónde salen los registros con fecha 1900-01-01?
SELECT fecha_de_registro, fecha_de_registro_mes, COUNT(*) AS filas
FROM colombianos_exterior.silver.migracion_colombianos
WHERE fecha_de_registro_mes IS NULL OR YEAR(fecha_de_registro_mes) < 2000
GROUP BY fecha_de_registro, fecha_de_registro_mes
ORDER BY filas DESC;

-- V11 · TRAZABILIDAD (Bronze, solo diagnóstico): diciembre 2025 tiene 845 filas más en Bronze que en la API
SELECT date_trunc('MINUTE', _ingested_at) AS lote, COUNT(*) AS filas
FROM colombianos_exterior.bronze.migracion_colombianos
WHERE fecha_de_registro = '2025-12'
GROUP BY 1
ORDER BY 1;
