{{
    config(
        materialized='view',
        schema=var('dq_schema', 'dq'),
        tags=['layer:dq', 'domain:sma', 'model:dq_sma_continuidad_temporal']
    )
}}

/*
  Data Quality — Continuidad Temporal de la Serie Mensual ARCOTEL:
  Detecta saltos o meses faltantes en hub_periodo verificando que la distancia entre
  cortes consecutivos sea exactamente 1 mes desde 2008-12-01 hasta el último período cargado.
*/

WITH periodos_ordenados AS (
    SELECT
        fecha_corte,
        LAG(fecha_corte) OVER (ORDER BY fecha_corte) AS fecha_corte_anterior
    FROM {{ ref('hub_periodo') }}
)

SELECT
    fecha_corte,
    fecha_corte_anterior,
    CAST(ROUND(MONTHS_BETWEEN(fecha_corte, fecha_corte_anterior), 0) AS INT) AS meses_desde_anterior,
    CASE
        WHEN fecha_corte_anterior IS NULL THEN 'OK'
        WHEN CAST(ROUND(MONTHS_BETWEEN(fecha_corte, fecha_corte_anterior), 0) AS INT) = 1 THEN 'OK'
        ELSE 'HUECO_TEMPORAL'
    END AS estado_continuidad
FROM periodos_ordenados
