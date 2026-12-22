{{
    config(
        materialized='view',
        schema=var('bronze_arcotel_schema', 'bronze_arcotel'),
        tags=['layer:bronze', 'domain:sma', 'model:metricas_nacionales']
    )
}}

/*
  Capa Bronze (indicadores agregados a nivel país):
  Fuente: ec_telecom_<env>.psa_arcotel.sma_lineas_servicio (ARCOTEL 1.1.1)
  Grano de salida: (fecha_corte) -> 1 fila por período válido.

  Separado de raw_sma_lineas_servicio para evitar duplicar población y densidad
  nacional en cada combinación (operadora, servicio).
*/

SELECT
    {{ parse_arcotel_date('mes_ano') }} AS fecha_corte,
    TRIM(CAST(mes_ano AS STRING)) AS periodo_raw,
    {{ clean_arcotel_bigint('total_nacional_de_lineas_activas') }} AS total_nacional_lineas_activas,
    {{ clean_arcotel_bigint('poblacion_nacional') }} AS poblacion_nacional,
    TRY_CAST({{ clean_null_or_empty('densidad_nacional_de_lineas_activas') }} AS DOUBLE) AS densidad_nacional_lineas_activas,
    CAST(load_date AS TIMESTAMP) AS load_date,
    TRIM(CAST(record_source AS STRING)) AS record_source,
    TRIM(CAST(source_file AS STRING)) AS source_file
FROM {{ source('arcotel_sma', 'sma_lineas_servicio') }}
WHERE {{ parse_arcotel_date('mes_ano') }} IS NOT NULL
