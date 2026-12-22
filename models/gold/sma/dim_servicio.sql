{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:dim_servicio']
    )
}}

/*
  Dimensión Gold — Categoría de Servicio del SMA (ARCOTEL 1.1.1).
*/

SELECT
    hk_servicio,
    servicio,
    CASE servicio
        WHEN 'TELEFONIA' THEN 'Telefonía'
        WHEN 'TELEFONIA_E_INTERNET' THEN 'Telefonía e Internet'
        WHEN 'INTERNET' THEN 'Internet Móvil'
        WHEN 'DATOS' THEN 'Datos'
        ELSE servicio
    END AS nombre_servicio,
    CASE servicio
        WHEN 'TELEFONIA' THEN 1
        WHEN 'TELEFONIA_E_INTERNET' THEN 2
        WHEN 'INTERNET' THEN 3
        WHEN 'DATOS' THEN 4
        ELSE 99
    END AS orden_servicio,
    load_date
FROM {{ ref('hub_servicio') }}
ORDER BY orden_servicio
