{{
    config(
        materialized='view',
        schema=var('dq_schema', 'dq'),
        tags=['layer:dq', 'domain:sma', 'model:dq_sma_participacion_mercado']
    )
}}

/*
  Data Quality — Consistencia de Participación de Mercado y Total Nacional SMA:
  Valida para cada fecha_corte que:
    1. La suma de market_share_pct de las 3 operadoras sea ~ 1.00 (tolerancia +- 0.001).
    2. La suma de líneas de las 3 operadoras cuadre con total_nacional_lineas_activas (<= 2 líneas).
*/

WITH agregado_mensual AS (
    SELECT
        fecha_corte,
        COUNT(*) AS cantidad_operadoras,
        SUM(lineas_activas_operadora) AS suma_lineas_operadoras,
        MAX(total_nacional_lineas_activas) AS total_nacional_reportado,
        ROUND(SUM(market_share_pct), 6) AS suma_market_share_pct
    FROM {{ ref('bsat_sma_operadora_mensual') }}
    GROUP BY fecha_corte
)

SELECT
    fecha_corte,
    cantidad_operadoras,
    suma_lineas_operadoras,
    total_nacional_reportado,
    ABS(suma_lineas_operadoras - total_nacional_reportado) AS diff_total_nacional,
    suma_market_share_pct,
    ROUND(ABS(suma_market_share_pct - 1.0), 6) AS diff_market_share,
    CASE
        WHEN cantidad_operadoras = 3
            AND ABS(suma_market_share_pct - 1.0) <= 0.001
            AND ABS(suma_lineas_operadoras - total_nacional_reportado) <= 2
            THEN 'OK'
        ELSE 'ALERTA'
    END AS estado_calidad
FROM agregado_mensual
