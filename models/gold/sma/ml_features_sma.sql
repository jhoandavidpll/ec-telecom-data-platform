{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:ml_features_sma']
    )
}}

/*
  Feature Table Gold — ML Features para Series Temporales SMA (Fase 5 MLOps):
  Grano: (fecha_corte, hk_operadora).
  Prepara variables objetivo, lags (1m/3m/6m/12m), medias móviles estrictamente pasadas
  (ROWS BETWEEN N PRECEDING AND 1 PRECEDING para cero data leakage), estacionalidad
  trigonométrica (sin/cos), mix tecnológico/comercial e indicadores macro.
*/

WITH serie AS (
    SELECT
        r.hk_periodo,
        r.hk_operadora,
        r.fecha_corte,
        r.operadora,
        d_op.marca_actual,
        r.marca_comercial_en_corte,
        d_f.anio,
        d_f.mes,
        d_f.trimestre,
        d_f.es_cierre_anual,
        ROW_NUMBER() OVER (
            PARTITION BY r.hk_operadora
            ORDER BY r.fecha_corte ASC
        ) AS indice_tiempo_meses,
        -- Variables objetivo principales
        r.lineas_activas_operadora,
        r.market_share_pct,
        r.lineas_4g,
        r.lineas_5g,
        r.pct_banda_ancha_movil,
        -- Variables explicativas contemporáneas (mix y macro)
        r.pct_2g,
        r.pct_3g,
        r.pct_4g,
        r.pct_5g,
        r.pct_prepago,
        r.pct_pospago,
        r.ratio_prepago_pospago,
        r.total_nacional_lineas_activas,
        r.poblacion_nacional,
        r.densidad_nacional_lineas_activas,
        r.var_mom_pct,
        r.var_yoy_pct,
        r.load_date
    FROM {{ ref('fct_resumen_mensual_sma') }} AS r
    INNER JOIN {{ ref('dim_fecha') }} AS d_f
        ON r.hk_periodo = d_f.hk_periodo
    INNER JOIN {{ ref('dim_operadora') }} AS d_op
        ON r.hk_operadora = d_op.hk_operadora
)

SELECT
    hk_periodo,
    hk_operadora,
    fecha_corte,
    operadora,
    marca_actual,
    marca_comercial_en_corte,
    anio,
    mes,
    trimestre,
    es_cierre_anual,
    indice_tiempo_meses,
    ROUND(SIN(2.0 * PI() * CAST(mes AS DOUBLE) / 12.0), 6) AS sin_mes,
    ROUND(COS(2.0 * PI() * CAST(mes AS DOUBLE) / 12.0), 6) AS cos_mes,
    -- Targets
    lineas_activas_operadora,
    market_share_pct,
    lineas_4g,
    lineas_5g,
    pct_banda_ancha_movil,
    -- Lags (sin fuga de futuro)
    LAG(lineas_activas_operadora, 1) OVER (PARTITION BY hk_operadora ORDER BY fecha_corte) AS lag_1m_lineas,
    LAG(lineas_activas_operadora, 3) OVER (PARTITION BY hk_operadora ORDER BY fecha_corte) AS lag_3m_lineas,
    LAG(lineas_activas_operadora, 6) OVER (PARTITION BY hk_operadora ORDER BY fecha_corte) AS lag_6m_lineas,
    LAG(lineas_activas_operadora, 12) OVER (PARTITION BY hk_operadora ORDER BY fecha_corte) AS lag_12m_lineas,
    LAG(pct_banda_ancha_movil, 1) OVER (PARTITION BY hk_operadora ORDER BY fecha_corte) AS lag_1m_pct_4g_5g,
    LAG(pct_banda_ancha_movil, 12) OVER (PARTITION BY hk_operadora ORDER BY fecha_corte) AS lag_12m_pct_4g_5g,
    -- Medias móviles estrictamente históricas (excluyen el mes actual para evitar data leakage)
    ROUND(
        AVG(CAST(lineas_activas_operadora AS DOUBLE)) OVER (
            PARTITION BY hk_operadora
            ORDER BY fecha_corte
            ROWS BETWEEN 3 PRECEDING AND 1 PRECEDING
        ),
        2
    ) AS ma_3m_lineas,
    ROUND(
        AVG(CAST(lineas_activas_operadora AS DOUBLE)) OVER (
            PARTITION BY hk_operadora
            ORDER BY fecha_corte
            ROWS BETWEEN 6 PRECEDING AND 1 PRECEDING
        ),
        2
    ) AS ma_6m_lineas,
    ROUND(
        AVG(CAST(lineas_activas_operadora AS DOUBLE)) OVER (
            PARTITION BY hk_operadora
            ORDER BY fecha_corte
            ROWS BETWEEN 12 PRECEDING AND 1 PRECEDING
        ),
        2
    ) AS ma_12m_lineas,
    -- Mix tecnológico, comercial y macro
    pct_2g,
    pct_3g,
    pct_4g,
    pct_5g,
    pct_prepago,
    pct_pospago,
    ratio_prepago_pospago,
    total_nacional_lineas_activas,
    poblacion_nacional,
    densidad_nacional_lineas_activas,
    var_mom_pct,
    var_yoy_pct,
    load_date
FROM serie
