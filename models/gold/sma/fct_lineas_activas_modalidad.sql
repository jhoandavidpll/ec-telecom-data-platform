{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:fct_lineas_activas_modalidad']
    )
}}

/*
  Tabla de Hechos Gold — Líneas Activas SMA por Modalidad (ARCOTEL 1.1.2):
  Grano: (hk_periodo, hk_operadora, hk_modalidad).
  Lee estrictamente desde Silver Raw Vault y PIT global (marca_comercial_en_corte as-was).
*/

WITH sat_vigente AS (
    SELECT
        hk_lineas_modalidad,
        cantidad_lineas,
        load_date,
        source_file
    FROM {{ ref('sat_lineas_modalidad') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_lineas_modalidad
        ORDER BY load_date DESC
    ) = 1
),

base AS (
    SELECT
        lm.hk_lineas_modalidad,
        lm.hk_periodo,
        lm.hk_operadora,
        lm.hk_modalidad,
        hp.fecha_corte,
        sm.marca_comercial AS marca_comercial_en_corte,
        sm.grupo_controlador AS grupo_controlador_en_corte,
        sv.cantidad_lineas,
        sv.load_date,
        sv.source_file
    FROM {{ ref('link_lineas_modalidad') }} AS lm
    INNER JOIN sat_vigente AS sv
        ON lm.hk_lineas_modalidad = sv.hk_lineas_modalidad
    INNER JOIN {{ ref('hub_periodo') }} AS hp
        ON lm.hk_periodo = hp.hk_periodo
    LEFT JOIN {{ ref('pit_operadora_mensual') }} AS pit
        ON lm.hk_operadora = pit.hk_operadora
        AND CAST(hp.fecha_corte AS TIMESTAMP) = pit.as_of_date
    LEFT JOIN {{ ref('sat_operadora_marca') }} AS sm
        ON pit.sat_operadora_marca_pk = sm.hk_operadora
        AND pit.sat_operadora_marca_ldts = sm.load_date
)

SELECT
    hk_lineas_modalidad,
    hk_periodo,
    hk_operadora,
    hk_modalidad,
    fecha_corte,
    marca_comercial_en_corte,
    grupo_controlador_en_corte,
    cantidad_lineas,
    ROUND(
        CAST(COALESCE(cantidad_lineas, 0) AS DOUBLE)
        / NULLIF(
            CAST(SUM(COALESCE(cantidad_lineas, 0)) OVER (PARTITION BY hk_periodo, hk_operadora) AS DOUBLE),
            0.0
        ),
        6
    ) AS participacion_en_operadora_pct,
    load_date,
    source_file
FROM base
