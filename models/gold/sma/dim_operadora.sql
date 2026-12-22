{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:dim_operadora']
    )
}}

/*
  Dimensión Gold — Operadora Móvil (Vista Ejecutiva As-Is):
  1 fila por operadora legal (hub_operadora) enriquecida con la marca comercial y
  grupo controlador más recientes de sat_operadora_marca (Claro, Tigo, CNT).
  Ideal para segmentadores consolidados en Power BI sobre toda la serie 2008-presente.
*/

WITH marca_actual AS (
    SELECT
        hk_operadora,
        marca_comercial,
        grupo_controlador,
        estado_marca,
        effective_from,
        hito_auditoria,
        load_date
    FROM {{ ref('sat_operadora_marca') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_operadora
        ORDER BY load_date DESC
    ) = 1
)

SELECT
    ho.hk_operadora,
    ho.operadora,
    ma.marca_comercial AS marca_actual,
    ma.grupo_controlador AS grupo_controlador_actual,
    ma.estado_marca AS estado_marca_actual,
    ma.effective_from AS fecha_vigencia_marca_actual,
    ma.hito_auditoria AS hito_ultimo_cambio,
    CASE ho.operadora
        WHEN 'CONECEL' THEN 1
        WHEN 'OTECEL' THEN 2
        WHEN 'CNT EP' THEN 3
        ELSE 99
    END AS orden_operadora,
    ma.load_date
FROM {{ ref('hub_operadora') }} AS ho
INNER JOIN marca_actual AS ma
    ON ho.hk_operadora = ma.hk_operadora
ORDER BY orden_operadora
