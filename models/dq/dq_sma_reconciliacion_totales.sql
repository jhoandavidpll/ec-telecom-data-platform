{{
    config(
        materialized='view',
        schema=var('dq_schema', 'dq'),
        tags=['layer:dq', 'domain:sma', 'model:dq_sma_reconciliacion_totales']
    )
}}

/*
  Data Quality — Reconciliación Cruzada de Totales SMA:
  Valida que para cada (fecha_corte, operadora), el total de líneas activas reportado
  en los 3 archivos independientes de ARCOTEL (1.1.1 Servicio, 1.1.2 Modalidad, 1.1.3 Tecnología)
  coincida:
    - OK:                         diferencia máxima <= 2 líneas (redondeo entero)
    - DISCREPANCIA_FUENTE_MENOR:  > 2 líneas y <= 2% (inconsistencias históricas publicadas por
                                  ARCOTEL entre sus propios Excels, ej. CNT Ene 2021: 1.52%)
    - ALERTA_CRITICA:             > 2% (posible fallo de parseo o desplazamiento de columnas)
*/

WITH comparacion AS (
    SELECT
        o.fecha_corte,
        o.operadora,
        o.marca_comercial_vigente,
        o.lineas_activas_operadora AS total_servicio,
        m.total_lineas_modalidad AS total_modalidad,
        t.total_lineas_tecnologia AS total_tecnologia,
        ABS(o.lineas_activas_operadora - m.total_lineas_modalidad) AS diff_servicio_modalidad,
        ABS(o.lineas_activas_operadora - t.total_lineas_tecnologia) AS diff_servicio_tecnologia,
        ABS(m.total_lineas_modalidad - t.total_lineas_tecnologia) AS diff_modalidad_tecnologia
    FROM {{ ref('bsat_sma_operadora_mensual') }} AS o
    INNER JOIN {{ ref('bsat_sma_modalidad_mix') }} AS m
        ON o.hk_operadora = m.hk_operadora
        AND o.hk_periodo = m.hk_periodo
    INNER JOIN {{ ref('bsat_sma_tecnologia_adopcion') }} AS t
        ON o.hk_operadora = t.hk_operadora
        AND o.hk_periodo = t.hk_periodo
),

metricas AS (
    SELECT
        fecha_corte,
        operadora,
        marca_comercial_vigente,
        total_servicio,
        total_modalidad,
        total_tecnologia,
        diff_servicio_modalidad,
        diff_servicio_tecnologia,
        diff_modalidad_tecnologia,
        GREATEST(
            diff_servicio_modalidad,
            diff_servicio_tecnologia,
            diff_modalidad_tecnologia
        ) AS max_diff_entre_fuentes,
        ROUND(
            CAST(
                GREATEST(
                    diff_servicio_modalidad,
                    diff_servicio_tecnologia,
                    diff_modalidad_tecnologia
                ) AS DOUBLE
            ) / NULLIF(CAST(total_servicio AS DOUBLE), 0.0),
            6
        ) AS pct_diff_entre_fuentes
    FROM comparacion
)

SELECT
    fecha_corte,
    operadora,
    marca_comercial_vigente,
    total_servicio,
    total_modalidad,
    total_tecnologia,
    diff_servicio_modalidad,
    diff_servicio_tecnologia,
    diff_modalidad_tecnologia,
    max_diff_entre_fuentes,
    pct_diff_entre_fuentes,
    CASE
        WHEN max_diff_entre_fuentes <= 2 THEN 'OK'
        WHEN pct_diff_entre_fuentes <= 0.02 THEN 'DISCREPANCIA_FUENTE_MENOR'
        ELSE 'ALERTA_CRITICA'
    END AS estado_reconciliacion
FROM metricas
