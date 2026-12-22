{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:dim_tecnologia']
    )
}}

/*
  Dimensión Gold — Tecnología de Acceso Móvil del SMA (ARCOTEL 1.1.3).
  Incluye clasificación generacional estándar (2G, 3G, 4G, 5G) y bandera de banda ancha móvil.
*/

SELECT
    hk_tecnologia,
    tecnologia,
    CASE tecnologia
        WHEN 'CDMA' THEN 'CDMA (2G)'
        WHEN 'GSM' THEN 'GSM (2G)'
        WHEN 'UMTS' THEN 'UMTS (3G)'
        WHEN 'HSPA' THEN 'HSPA+ (3G)'
        WHEN 'LTE' THEN 'LTE (4G)'
        WHEN '5G' THEN '5G'
        ELSE tecnologia
    END AS nombre_tecnologia,
    CASE
        WHEN tecnologia IN ('CDMA', 'GSM') THEN '2G'
        WHEN tecnologia IN ('UMTS', 'HSPA') THEN '3G'
        WHEN tecnologia = 'LTE' THEN '4G'
        WHEN tecnologia = '5G' THEN '5G'
        ELSE 'OTRA'
    END AS generacion_tecnologica,
    CASE
        WHEN tecnologia IN ('CDMA', 'GSM') THEN 1
        WHEN tecnologia IN ('UMTS', 'HSPA') THEN 2
        WHEN tecnologia = 'LTE' THEN 3
        WHEN tecnologia = '5G' THEN 4
        ELSE 99
    END AS orden_generacion,
    CASE tecnologia
        WHEN 'CDMA' THEN 1
        WHEN 'GSM' THEN 2
        WHEN 'UMTS' THEN 3
        WHEN 'HSPA' THEN 4
        WHEN 'LTE' THEN 5
        WHEN '5G' THEN 6
        ELSE 99
    END AS orden_tecnologia,
    (tecnologia IN ('LTE', '5G')) AS es_banda_ancha_movil,
    load_date
FROM {{ ref('hub_tecnologia') }}
ORDER BY orden_tecnologia
