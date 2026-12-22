{{
    config(
        materialized='table',
        schema=var('gold_sma_schema', 'gold_sma'),
        tags=['layer:gold', 'domain:sma', 'model:dim_fecha']
    )
}}

/*
  Dimensión Gold — Calendario Mensual ARCOTEL:
  Construida estrictamente desde hub_periodo (Silver Raw Vault Global).
  Incluye columnas de ordenamiento y etiquetas en español listas para Power BI.
*/

SELECT
    hk_periodo,
    fecha_corte,
    YEAR(fecha_corte) AS anio,
    MONTH(fecha_corte) AS mes,
    QUARTER(fecha_corte) AS trimestre,
    CASE WHEN MONTH(fecha_corte) <= 6 THEN 1 ELSE 2 END AS semestre,
    DATE_FORMAT(fecha_corte, 'yyyy-MM') AS anio_mes,
    CONCAT(CAST(YEAR(fecha_corte) AS STRING), '-T', CAST(QUARTER(fecha_corte) AS STRING)) AS anio_trimestre,
    CASE MONTH(fecha_corte)
        WHEN 1 THEN 'Enero'
        WHEN 2 THEN 'Febrero'
        WHEN 3 THEN 'Marzo'
        WHEN 4 THEN 'Abril'
        WHEN 5 THEN 'Mayo'
        WHEN 6 THEN 'Junio'
        WHEN 7 THEN 'Julio'
        WHEN 8 THEN 'Agosto'
        WHEN 9 THEN 'Septiembre'
        WHEN 10 THEN 'Octubre'
        WHEN 11 THEN 'Noviembre'
        WHEN 12 THEN 'Diciembre'
    END AS nombre_mes_es,
    CASE MONTH(fecha_corte)
        WHEN 1 THEN 'Ene'
        WHEN 2 THEN 'Feb'
        WHEN 3 THEN 'Mar'
        WHEN 4 THEN 'Abr'
        WHEN 5 THEN 'May'
        WHEN 6 THEN 'Jun'
        WHEN 7 THEN 'Jul'
        WHEN 8 THEN 'Ago'
        WHEN 9 THEN 'Sep'
        WHEN 10 THEN 'Oct'
        WHEN 11 THEN 'Nov'
        WHEN 12 THEN 'Dic'
    END AS nombre_mes_corto_es,
    CONCAT(
        CASE MONTH(fecha_corte)
            WHEN 1 THEN 'Ene'
            WHEN 2 THEN 'Feb'
            WHEN 3 THEN 'Mar'
            WHEN 4 THEN 'Abr'
            WHEN 5 THEN 'May'
            WHEN 6 THEN 'Jun'
            WHEN 7 THEN 'Jul'
            WHEN 8 THEN 'Ago'
            WHEN 9 THEN 'Sep'
            WHEN 10 THEN 'Oct'
            WHEN 11 THEN 'Nov'
            WHEN 12 THEN 'Dic'
        END,
        ' ',
        CAST(YEAR(fecha_corte) AS STRING)
    ) AS etiqueta_periodo,
    (MONTH(fecha_corte) = 12) AS es_cierre_anual
FROM {{ ref('hub_periodo') }}
ORDER BY fecha_corte
