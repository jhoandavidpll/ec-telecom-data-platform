{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:dim_operadora_historia']
    )
}}

/*
  Dimensión Gold — Historial de Operadoras y Marcas (Auditoría SCD2 As-Was):
  Expone todas las versiones históricas de sat_operadora_marca con rango [effective_from, effective_to]
  para auditar en Power BI los rebrandings y cambios de control societario en Ecuador:
    - CONECEL: Porta -> Claro (feb 2011)
    - OTECEL:  Movistar / Tuenti (Telefónica) -> Transición Millicom (oct 2025) -> Tigo (oct 2026)
    - CNT EP:  CNT (Estado Ecuatoriano)
*/

WITH versiones AS (
    SELECT
        ho.hk_operadora,
        ho.operadora,
        sm.marca_comercial,
        sm.grupo_controlador,
        sm.estado_marca,
        sm.hito_auditoria,
        sm.effective_from,
        DATE_SUB(
            LEAD(sm.effective_from) OVER (
                PARTITION BY ho.hk_operadora
                ORDER BY sm.effective_from ASC
            ),
            1
        ) AS effective_to,
        ROW_NUMBER() OVER (
            PARTITION BY ho.hk_operadora
            ORDER BY sm.effective_from ASC
        ) AS version_numero,
        sm.load_date,
        sm.record_source
    FROM {{ ref('hub_operadora') }} AS ho
    INNER JOIN {{ ref('sat_operadora_marca') }} AS sm
        ON ho.hk_operadora = sm.hk_operadora
)

SELECT
    hk_operadora,
    operadora,
    version_numero,
    marca_comercial,
    grupo_controlador,
    estado_marca,
    hito_auditoria,
    effective_from,
    effective_to,
    (effective_to IS NULL) AS es_vigente_actual,
    load_date,
    record_source
FROM versiones
ORDER BY operadora, version_numero
