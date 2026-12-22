{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:fct_lineas_activas_servicio']
    )
}}

/*
  Tabla de Hechos Gold — Líneas Activas SMA por Servicio (ARCOTEL 1.1.1):
  Grano: (hk_periodo, hk_operadora, hk_servicio).
  Lee estrictamente desde Silver Raw Vault y PIT global (marca_comercial_en_corte as-was).
*/

WITH sat_vigente AS (
    SELECT
        hk_lineas_servicio,
        cantidad_lineas,
        load_date,
        source_file
    FROM {{ ref('sat_lineas_servicio') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_lineas_servicio
        ORDER BY load_date DESC
    ) = 1
),

base AS (
    SELECT
        ls.hk_lineas_servicio,
        ls.hk_periodo,
        ls.hk_operadora,
        ls.hk_servicio,
        hp.fecha_corte,
        sm.marca_comercial AS marca_comercial_en_corte,
        sm.grupo_controlador AS grupo_controlador_en_corte,
        sv.cantidad_lineas,
        sv.load_date,
        sv.source_file
    FROM {{ ref('link_lineas_servicio') }} AS ls
    INNER JOIN sat_vigente AS sv
        ON ls.hk_lineas_servicio = sv.hk_lineas_servicio
    INNER JOIN {{ ref('hub_periodo') }} AS hp
        ON ls.hk_periodo = hp.hk_periodo
    LEFT JOIN {{ ref('pit_operadora_mensual') }} AS pit
        ON ls.hk_operadora = pit.hk_operadora
        AND CAST(hp.fecha_corte AS TIMESTAMP) = pit.as_of_date
    LEFT JOIN {{ ref('sat_operadora_marca') }} AS sm
        ON pit.sat_operadora_marca_pk = sm.hk_operadora
        AND pit.sat_operadora_marca_ldts = sm.load_date
)

SELECT
    hk_lineas_servicio,
    hk_periodo,
    hk_operadora,
    hk_servicio,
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
