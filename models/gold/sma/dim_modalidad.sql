{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:dim_modalidad']
    )
}}

/*
  Dimensión Gold — Modalidad Comercial del SMA (ARCOTEL 1.1.2).
*/

SELECT
    hk_modalidad,
    modalidad,
    CASE modalidad
        WHEN 'PREPAGO' THEN 'Prepago'
        WHEN 'POSPAGO' THEN 'Pospago'
        WHEN 'TTUP' THEN 'TTUP (Terminales de Uso Público)'
        ELSE modalidad
    END AS nombre_modalidad,
    CASE modalidad
        WHEN 'PREPAGO' THEN 1
        WHEN 'POSPAGO' THEN 2
        WHEN 'TTUP' THEN 3
        ELSE 99
    END AS orden_modalidad,
    load_date
FROM {{ ref('hub_modalidad') }}
ORDER BY orden_modalidad
