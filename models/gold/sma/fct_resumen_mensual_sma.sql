{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:fct_resumen_mensual_sma']
    )
}}

/*
  Tabla de Hechos Ejecutiva Gold — Resumen Mensual Consolidado SMA:
  Grano: (hk_periodo, hk_operadora).
  Consolida los 3 Business Satellites de silver_sma_bv para alimentar directamente
  tarjetas KPI, curvas de market share, MoM/YoY, adopción 4G/5G y mix Prepago/Pospago
  en Power BI sin lógica duplicada.
*/

SELECT
    o.hk_periodo,
    o.hk_operadora,
    o.fecha_corte,
    o.operadora,
    o.marca_comercial_vigente AS marca_comercial_en_corte,
    o.grupo_controlador_vigente AS grupo_controlador_en_corte,
    o.estado_marca_vigente AS estado_marca_en_corte,
    o.lineas_activas_operadora,
    o.total_nacional_lineas_activas,
    o.poblacion_nacional,
    o.densidad_nacional_lineas_activas,
    o.market_share_pct,
    o.densidad_operadora_pct,
    o.lineas_mes_anterior,
    o.var_mom_lineas,
    o.var_mom_pct,
    o.lineas_anio_anterior,
    o.var_yoy_lineas,
    o.var_yoy_pct,
    t.lineas_2g,
    t.lineas_3g,
    t.lineas_4g,
    t.lineas_5g,
    t.has_5g_reportado,
    t.total_lineas_tecnologia,
    t.pct_2g,
    t.pct_3g,
    t.pct_4g,
    t.pct_5g,
    t.pct_banda_ancha_movil,
    m.lineas_prepago,
    m.lineas_pospago,
    m.lineas_ttup,
    m.total_lineas_modalidad,
    m.pct_prepago,
    m.pct_pospago,
    m.pct_ttup,
    m.ratio_prepago_pospago,
    GREATEST(o.load_date, t.load_date, m.load_date) AS load_date
FROM {{ ref('bsat_sma_operadora_mensual') }} AS o
INNER JOIN {{ ref('bsat_sma_tecnologia_adopcion') }} AS t
    ON o.hk_operadora = t.hk_operadora
    AND o.hk_periodo = t.hk_periodo
INNER JOIN {{ ref('bsat_sma_modalidad_mix') }} AS m
    ON o.hk_operadora = m.hk_operadora
    AND o.hk_periodo = m.hk_periodo
