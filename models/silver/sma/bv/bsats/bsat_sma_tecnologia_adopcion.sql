{{
    config(
        materialized='table',
        schema=var('silver_sma_bv_schema', 'silver_sma_bv'),
        tags=['layer:silver_bv', 'domain:sma', 'model:bsat_sma_tecnologia_adopcion']
    )
}}

/*
  Business Satellite SMA (Business Vault):
  Agrega líneas activas por generación tecnológica (2G, 3G, 4G, 5G) y calcula su participación
  por operadora y período, incluyendo tasa de adopción de banda ancha móvil (4G + 5G).
    - 2G = CDMA + GSM
    - 3G = UMTS + HSPA
    - 4G = LTE
    - 5G = 5G
*/

WITH sat_tecnologia_vigente AS (
    SELECT
        hk_lineas_tecnologia,
        cantidad_lineas,
        load_date
    FROM {{ ref('sat_lineas_tecnologia') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_lineas_tecnologia
        ORDER BY load_date DESC
    ) = 1
),

generaciones AS (
    SELECT
        lt.hk_operadora,
        lt.hk_periodo,
        ho.operadora,
        hp.fecha_corte,
        SUM(CASE WHEN ht.tecnologia IN ('CDMA', 'GSM') THEN COALESCE(st.cantidad_lineas, 0) ELSE 0 END) AS lineas_2g,
        SUM(CASE WHEN ht.tecnologia IN ('UMTS', 'HSPA') THEN COALESCE(st.cantidad_lineas, 0) ELSE 0 END) AS lineas_3g,
        SUM(CASE WHEN ht.tecnologia = 'LTE' THEN COALESCE(st.cantidad_lineas, 0) ELSE 0 END) AS lineas_4g,
        SUM(CASE WHEN ht.tecnologia = '5G' THEN COALESCE(st.cantidad_lineas, 0) ELSE 0 END) AS lineas_5g,
        MAX(CASE WHEN ht.tecnologia = '5G' AND st.cantidad_lineas IS NOT NULL THEN TRUE ELSE FALSE END) AS has_5g_reportado,
        SUM(COALESCE(st.cantidad_lineas, 0)) AS total_lineas_tecnologia,
        MAX(st.load_date) AS load_date
    FROM {{ ref('link_lineas_tecnologia') }} AS lt
    INNER JOIN sat_tecnologia_vigente AS st
        ON lt.hk_lineas_tecnologia = st.hk_lineas_tecnologia
    INNER JOIN {{ ref('hub_operadora') }} AS ho
        ON lt.hk_operadora = ho.hk_operadora
    INNER JOIN {{ ref('hub_tecnologia') }} AS ht
        ON lt.hk_tecnologia = ht.hk_tecnologia
    INNER JOIN {{ ref('hub_periodo') }} AS hp
        ON lt.hk_periodo = hp.hk_periodo
    GROUP BY
        lt.hk_operadora,
        lt.hk_periodo,
        ho.operadora,
        hp.fecha_corte
)

SELECT
    hk_operadora,
    hk_periodo,
    operadora,
    fecha_corte,
    lineas_2g,
    lineas_3g,
    lineas_4g,
    lineas_5g,
    has_5g_reportado,
    total_lineas_tecnologia,
    ROUND(CAST(lineas_2g AS DOUBLE) / NULLIF(CAST(total_lineas_tecnologia AS DOUBLE), 0.0), 6) AS pct_2g,
    ROUND(CAST(lineas_3g AS DOUBLE) / NULLIF(CAST(total_lineas_tecnologia AS DOUBLE), 0.0), 6) AS pct_3g,
    ROUND(CAST(lineas_4g AS DOUBLE) / NULLIF(CAST(total_lineas_tecnologia AS DOUBLE), 0.0), 6) AS pct_4g,
    ROUND(CAST(lineas_5g AS DOUBLE) / NULLIF(CAST(total_lineas_tecnologia AS DOUBLE), 0.0), 6) AS pct_5g,
    ROUND(
        CAST(lineas_4g + lineas_5g AS DOUBLE)
        / NULLIF(CAST(total_lineas_tecnologia AS DOUBLE), 0.0),
        6
    ) AS pct_banda_ancha_movil,
    load_date
FROM generaciones
