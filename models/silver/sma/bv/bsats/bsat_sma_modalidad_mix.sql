{{
    config(
        materialized='table',
        schema=var('silver_sma_bv_schema', 'silver_sma_bv'),
        tags=['layer:silver_bv', 'domain:sma', 'model:bsat_sma_modalidad_mix']
    )
}}

/*
  Business Satellite SMA (Business Vault):
  Calcula el mix comercial mensual (Prepago vs Pospago vs TTUP) y el ratio Prepago/Pospago
  por operadora y período a partir del Raw Vault de modalidad.
*/

WITH sat_modalidad_vigente AS (
    SELECT
        hk_lineas_modalidad,
        cantidad_lineas,
        load_date
    FROM {{ ref('sat_lineas_modalidad') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_lineas_modalidad
        ORDER BY load_date DESC
    ) = 1
),

modalidades AS (
    SELECT
        lm.hk_operadora,
        lm.hk_periodo,
        ho.operadora,
        hp.fecha_corte,
        SUM(CASE WHEN hm.modalidad = 'PREPAGO' THEN COALESCE(sm.cantidad_lineas, 0) ELSE 0 END) AS lineas_prepago,
        SUM(CASE WHEN hm.modalidad = 'POSPAGO' THEN COALESCE(sm.cantidad_lineas, 0) ELSE 0 END) AS lineas_pospago,
        SUM(CASE WHEN hm.modalidad = 'TTUP' THEN COALESCE(sm.cantidad_lineas, 0) ELSE 0 END) AS lineas_ttup,
        SUM(COALESCE(sm.cantidad_lineas, 0)) AS total_lineas_modalidad,
        MAX(sm.load_date) AS load_date
    FROM {{ ref('link_lineas_modalidad') }} AS lm
    INNER JOIN sat_modalidad_vigente AS sm
        ON lm.hk_lineas_modalidad = sm.hk_lineas_modalidad
    INNER JOIN {{ ref('hub_operadora') }} AS ho
        ON lm.hk_operadora = ho.hk_operadora
    INNER JOIN {{ ref('hub_modalidad') }} AS hm
        ON lm.hk_modalidad = hm.hk_modalidad
    INNER JOIN {{ ref('hub_periodo') }} AS hp
        ON lm.hk_periodo = hp.hk_periodo
    GROUP BY
        lm.hk_operadora,
        lm.hk_periodo,
        ho.operadora,
        hp.fecha_corte
)

SELECT
    hk_operadora,
    hk_periodo,
    operadora,
    fecha_corte,
    lineas_prepago,
    lineas_pospago,
    lineas_ttup,
    total_lineas_modalidad,
    ROUND(CAST(lineas_prepago AS DOUBLE) / NULLIF(CAST(total_lineas_modalidad AS DOUBLE), 0.0), 6) AS pct_prepago,
    ROUND(CAST(lineas_pospago AS DOUBLE) / NULLIF(CAST(total_lineas_modalidad AS DOUBLE), 0.0), 6) AS pct_pospago,
    ROUND(CAST(lineas_ttup AS DOUBLE) / NULLIF(CAST(total_lineas_modalidad AS DOUBLE), 0.0), 6) AS pct_ttup,
    ROUND(CAST(lineas_prepago AS DOUBLE) / NULLIF(CAST(lineas_pospago AS DOUBLE), 0.0), 4) AS ratio_prepago_pospago,
    load_date
FROM modalidades
