{{
    config(
        materialized='view',
        schema=var('bronze_arcotel_schema', 'bronze_arcotel'),
        tags=['layer:bronze', 'domain:sma', 'model:lineas_tecnologia']
    )
}}

/*
  Capa Bronze (primera limpieza técnica y despivoteo):
  Fuente: ec_telecom_<env>.psa_arcotel.sma_lineas_tecnologia (ARCOTEL 1.1.3)
  Grano de salida: (fecha_corte, operadora, tecnologia) -> 18 filas por período válido.

  Hallazgo de calidad real corregido de forma explícita y auditable:
    - El Excel oficial 1.1.3 de ARCOTEL contiene el typo 'Ene 2107' (entre '2016' y 'Feb 2017').
    - Se corrige explícitamente 2107-01-01 -> 2017-01-01 preservando `periodo_raw` para trazabilidad.

  Mapeo posicional verificado contra cabeceras originales del Excel 1.1.3:
    - Bloque 0 (sin sufijo): CONECEL  (cdma, gsm, umts, hspa, lte, c_5g)
    - Bloque 1 (*_1):        OTECEL   (cdma_1 .. c_5g_1)
    - Bloque 2 (*_2):        CNT EP   (cdma_2 .. c_5g_2)
    - Bloque 3 (*_3):        Totales nacionales (excluidos del grano por operadora)
*/

WITH parsed AS (
    SELECT
        TRIM(CAST(mes_ano AS STRING)) AS periodo_raw,
        {{ parse_arcotel_date('mes_ano') }} AS fecha_corte_raw,
        TRY_CAST(cdma AS DOUBLE) AS conecel_cdma,
        TRY_CAST(gsm AS DOUBLE) AS conecel_gsm,
        TRY_CAST(umts AS DOUBLE) AS conecel_umts,
        TRY_CAST(hspa AS DOUBLE) AS conecel_hspa,
        TRY_CAST(lte AS DOUBLE) AS conecel_lte,
        TRY_CAST(c_5g AS DOUBLE) AS conecel_5g,
        TRY_CAST(cdma_1 AS DOUBLE) AS otecel_cdma,
        TRY_CAST(gsm_1 AS DOUBLE) AS otecel_gsm,
        TRY_CAST(umts_1 AS DOUBLE) AS otecel_umts,
        TRY_CAST(hspa_1 AS DOUBLE) AS otecel_hspa,
        TRY_CAST(lte_1 AS DOUBLE) AS otecel_lte,
        TRY_CAST(c_5g_1 AS DOUBLE) AS otecel_5g,
        TRY_CAST(cdma_2 AS DOUBLE) AS cnt_cdma,
        TRY_CAST(gsm_2 AS DOUBLE) AS cnt_gsm,
        TRY_CAST(umts_2 AS DOUBLE) AS cnt_umts,
        TRY_CAST(hspa_2 AS DOUBLE) AS cnt_hspa,
        TRY_CAST(lte_2 AS DOUBLE) AS cnt_lte,
        TRY_CAST(c_5g_2 AS DOUBLE) AS cnt_5g,
        CAST(load_date AS TIMESTAMP) AS load_date,
        TRIM(CAST(record_source AS STRING)) AS record_source,
        TRIM(CAST(source_file AS STRING)) AS source_file
    FROM {{ source('arcotel_sma', 'sma_lineas_tecnologia') }}
    WHERE {{ parse_arcotel_date('mes_ano') }} IS NOT NULL
),

cleaned AS (
    SELECT
        CASE
            WHEN fecha_corte_raw = DATE '2107-01-01' THEN DATE '2017-01-01'
            ELSE fecha_corte_raw
        END AS fecha_corte,
        periodo_raw,
        conecel_cdma,
        conecel_gsm,
        conecel_umts,
        conecel_hspa,
        conecel_lte,
        conecel_5g,
        otecel_cdma,
        otecel_gsm,
        otecel_umts,
        otecel_hspa,
        otecel_lte,
        otecel_5g,
        cnt_cdma,
        cnt_gsm,
        cnt_umts,
        cnt_hspa,
        cnt_lte,
        cnt_5g,
        load_date,
        record_source,
        source_file
    FROM parsed
),

unpivoted AS (
    SELECT
        fecha_corte,
        periodo_raw,
        operadora,
        tecnologia,
        cantidad_lineas,
        load_date,
        record_source,
        source_file
    FROM cleaned
    LATERAL VIEW STACK(
        18,
        'CONECEL', 'CDMA', conecel_cdma,
        'CONECEL', 'GSM', conecel_gsm,
        'CONECEL', 'UMTS', conecel_umts,
        'CONECEL', 'HSPA', conecel_hspa,
        'CONECEL', 'LTE', conecel_lte,
        'CONECEL', '5G', conecel_5g,
        'OTECEL', 'CDMA', otecel_cdma,
        'OTECEL', 'GSM', otecel_gsm,
        'OTECEL', 'UMTS', otecel_umts,
        'OTECEL', 'HSPA', otecel_hspa,
        'OTECEL', 'LTE', otecel_lte,
        'OTECEL', '5G', otecel_5g,
        'CNT EP', 'CDMA', cnt_cdma,
        'CNT EP', 'GSM', cnt_gsm,
        'CNT EP', 'UMTS', cnt_umts,
        'CNT EP', 'HSPA', cnt_hspa,
        'CNT EP', 'LTE', cnt_lte,
        'CNT EP', '5G', cnt_5g
    ) AS operadora, tecnologia, cantidad_lineas
)

SELECT
    fecha_corte,
    periodo_raw,
    operadora,
    tecnologia,
    cantidad_lineas,
    load_date,
    record_source,
    source_file
FROM unpivoted
