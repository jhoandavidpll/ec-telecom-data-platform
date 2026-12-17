{{
    config(
        materialized='view',
        schema=var('bronze_arcotel_schema', 'bronze_arcotel'),
        tags=['layer:bronze', 'domain:sma', 'model:lineas_servicio']
    )
}}

/*
  Capa Bronze (primera limpieza técnica y despivoteo):
  Fuente: ec_telecom_<env>.psa_arcotel.sma_lineas_servicio (ARCOTEL 1.1.1)
  Grano de salida: (fecha_corte, operadora, servicio) -> 12 filas por período válido.

  Responsabilidades:
    - Parsear fecha_corte con parse_arcotel_date() y filtrar filas residuales de pie de página (CNT).
    - Castear columnas numéricas con TRY_CAST(... AS DOUBLE) (conecel_telefonia llega como STRING).
    - Despivotear de formato ancho a formato largo preservando nombres legales de operadoras
      (CONECEL, OTECEL, CNT EP) para el Raw Vault y metadatos de auditoría.
    - Las métricas nacionales (población, densidad, total nacional) se separan en
      raw_sma_metricas_nacionales para evitar duplicarlas por operadora/servicio.
*/

WITH source_raw AS (
    SELECT
        TRIM(CAST(mes_ano AS STRING)) AS periodo_raw,
        {{ parse_arcotel_date('mes_ano') }} AS fecha_corte,
        TRY_CAST(conecel_telefonia AS DOUBLE) AS conecel_telefonia,
        TRY_CAST(conecel_telefonia_e_internet AS DOUBLE) AS conecel_telefonia_e_internet,
        TRY_CAST(conecel_internet AS DOUBLE) AS conecel_internet,
        TRY_CAST(conecel_datos AS DOUBLE) AS conecel_datos,
        TRY_CAST(otecel_telefonia AS DOUBLE) AS otecel_telefonia,
        TRY_CAST(otecel_telefonia_e_internet AS DOUBLE) AS otecel_telefonia_e_internet,
        TRY_CAST(otecel_internet AS DOUBLE) AS otecel_internet,
        TRY_CAST(otecel_datos AS DOUBLE) AS otecel_datos,
        TRY_CAST(cnt_telefonia AS DOUBLE) AS cnt_telefonia,
        TRY_CAST(cnt_telefonia_e_internet AS DOUBLE) AS cnt_telefonia_e_internet,
        TRY_CAST(cnt_internet AS DOUBLE) AS cnt_internet,
        TRY_CAST(cnt_datos AS DOUBLE) AS cnt_datos,
        CAST(load_date AS TIMESTAMP) AS load_date,
        TRIM(CAST(record_source AS STRING)) AS record_source,
        TRIM(CAST(source_file AS STRING)) AS source_file
    FROM {{ source('arcotel_sma', 'sma_lineas_servicio') }}
    WHERE {{ parse_arcotel_date('mes_ano') }} IS NOT NULL
),

unpivoted AS (
    SELECT
        fecha_corte,
        periodo_raw,
        operadora,
        servicio,
        cantidad_lineas,
        load_date,
        record_source,
        source_file
    FROM source_raw
    LATERAL VIEW STACK(
        12,
        'CONECEL', 'TELEFONIA', conecel_telefonia,
        'CONECEL', 'TELEFONIA_E_INTERNET', conecel_telefonia_e_internet,
        'CONECEL', 'INTERNET', conecel_internet,
        'CONECEL', 'DATOS', conecel_datos,
        'OTECEL', 'TELEFONIA', otecel_telefonia,
        'OTECEL', 'TELEFONIA_E_INTERNET', otecel_telefonia_e_internet,
        'OTECEL', 'INTERNET', otecel_internet,
        'OTECEL', 'DATOS', otecel_datos,
        'CNT EP', 'TELEFONIA', cnt_telefonia,
        'CNT EP', 'TELEFONIA_E_INTERNET', cnt_telefonia_e_internet,
        'CNT EP', 'INTERNET', cnt_internet,
        'CNT EP', 'DATOS', cnt_datos
    ) AS operadora, servicio, cantidad_lineas
)

SELECT
    fecha_corte,
    periodo_raw,
    operadora,
    servicio,
    cantidad_lineas,
    load_date,
    record_source,
    source_file
FROM unpivoted
