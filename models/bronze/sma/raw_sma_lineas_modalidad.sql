{{
    config(
        materialized='view',
        schema=var('bronze_arcotel_schema', 'bronze_arcotel'),
        tags=['layer:bronze', 'domain:sma', 'model:lineas_modalidad']
    )
}}

/*
  Capa Bronze (primera limpieza técnica y despivoteo):
  Fuente: ec_telecom_<env>.psa_arcotel.sma_lineas_modalidad (ARCOTEL 1.1.2)
  Grano de salida: (fecha_corte, operadora, modalidad) -> 9 filas por período válido.

  Mapeo posicional verificado contra cabeceras originales del Excel 1.1.2:
    - Bloque 0 (sin sufijo): CONECEL  (prepago, pospago, ttup)
    - Bloque 1 (*_1):        OTECEL   (prepago_1, pospago_1, ttup_1)
    - Bloque 2 (*_2):        CNT EP   (prepago_2, pospago_2, ttup_2)
    - Bloque 3 (*_3):        Totales nacionales (excluidos del grano por operadora)
*/

WITH source_raw AS (
    SELECT
        TRIM(CAST(unnamed AS STRING)) AS periodo_raw,
        {{ parse_arcotel_date('unnamed') }} AS fecha_corte,
        {{ clean_arcotel_bigint('prepago') }} AS conecel_prepago,
        {{ clean_arcotel_bigint('pospago') }} AS conecel_pospago,
        {{ clean_arcotel_bigint('ttup') }} AS conecel_ttup,
        {{ clean_arcotel_bigint('prepago_1') }} AS otecel_prepago,
        {{ clean_arcotel_bigint('pospago_1') }} AS otecel_pospago,
        {{ clean_arcotel_bigint('ttup_1') }} AS otecel_ttup,
        {{ clean_arcotel_bigint('prepago_2') }} AS cnt_prepago,
        {{ clean_arcotel_bigint('pospago_2') }} AS cnt_pospago,
        {{ clean_arcotel_bigint('ttup_2') }} AS cnt_ttup,
        CAST(load_date AS TIMESTAMP) AS load_date,
        TRIM(CAST(record_source AS STRING)) AS record_source,
        TRIM(CAST(source_file AS STRING)) AS source_file
    FROM {{ source('arcotel_sma', 'sma_lineas_modalidad') }}
    WHERE {{ parse_arcotel_date('unnamed') }} IS NOT NULL
),

unpivoted AS (
    SELECT
        fecha_corte,
        periodo_raw,
        operadora,
        modalidad,
        cantidad_lineas,
        load_date,
        record_source,
        source_file
    FROM source_raw
    LATERAL VIEW STACK(
        9,
        'CONECEL', 'PREPAGO', conecel_prepago,
        'CONECEL', 'POSPAGO', conecel_pospago,
        'CONECEL', 'TTUP', conecel_ttup,
        'OTECEL', 'PREPAGO', otecel_prepago,
        'OTECEL', 'POSPAGO', otecel_pospago,
        'OTECEL', 'TTUP', otecel_ttup,
        'CNT EP', 'PREPAGO', cnt_prepago,
        'CNT EP', 'POSPAGO', cnt_pospago,
        'CNT EP', 'TTUP', cnt_ttup
    ) AS operadora, modalidad, cantidad_lineas
)

SELECT
    fecha_corte,
    periodo_raw,
    operadora,
    modalidad,
    cantidad_lineas,
    load_date,
    record_source,
    source_file
FROM unpivoted
