{{
    config(
        materialized='table',
        schema=var('silver_sma_bv_schema', 'silver_sma_bv'),
        tags=['layer:silver_bv', 'domain:sma', 'model:bsat_sma_operadora_mensual']
    )
}}

/*
  Business Satellite SMA (Business Vault):
  Consolida métricas mensuales por (operadora, período) a partir del Raw Vault y el PIT global:
    - Total de líneas activas por operadora (desde sat_lineas_servicio)
    - Participación de mercado nacional (market_share_pct) y densidad por operadora
    - Variación mensual (MoM) e interanual (YoY) usando calendario exacto ADD_MONTHS
      (inmune a eventuales meses faltantes)
    - Marca comercial y grupo controlador vigentes en esa fecha de corte (vía pit_operadora_mensual)
*/

WITH sat_servicio_vigente AS (
    SELECT
        hk_lineas_servicio,
        cantidad_lineas,
        load_date
    FROM {{ ref('sat_lineas_servicio') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_lineas_servicio
        ORDER BY load_date DESC
    ) = 1
),

sat_nacionales_vigente AS (
    SELECT
        hk_periodo,
        total_nacional_lineas_activas,
        poblacion_nacional,
        densidad_nacional_lineas_activas
    FROM {{ ref('sat_metricas_nacionales') }}
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY hk_periodo
        ORDER BY load_date DESC
    ) = 1
),

operadora_mensual AS (
    SELECT
        ls.hk_operadora,
        ls.hk_periodo,
        ho.operadora,
        hp.fecha_corte,
        SUM(COALESCE(ss.cantidad_lineas, 0)) AS lineas_activas_operadora,
        MAX(ss.load_date) AS max_load_date
    FROM {{ ref('link_lineas_servicio') }} AS ls
    INNER JOIN sat_servicio_vigente AS ss
        ON ls.hk_lineas_servicio = ss.hk_lineas_servicio
    INNER JOIN {{ ref('hub_operadora') }} AS ho
        ON ls.hk_operadora = ho.hk_operadora
    INNER JOIN {{ ref('hub_periodo') }} AS hp
        ON ls.hk_periodo = hp.hk_periodo
    GROUP BY
        ls.hk_operadora,
        ls.hk_periodo,
        ho.operadora,
        hp.fecha_corte
),

con_auditoria_marca AS (
    SELECT
        om.hk_operadora,
        om.hk_periodo,
        om.operadora,
        om.fecha_corte,
        sm.marca_comercial AS marca_comercial_vigente,
        sm.grupo_controlador AS grupo_controlador_vigente,
        sm.estado_marca AS estado_marca_vigente,
        om.lineas_activas_operadora,
        sn.total_nacional_lineas_activas,
        sn.poblacion_nacional,
        sn.densidad_nacional_lineas_activas,
        om.max_load_date
    FROM operadora_mensual AS om
    INNER JOIN sat_nacionales_vigente AS sn
        ON om.hk_periodo = sn.hk_periodo
    LEFT JOIN {{ ref('pit_operadora_mensual') }} AS pit
        ON om.hk_operadora = pit.hk_operadora
        AND CAST(om.fecha_corte AS TIMESTAMP) = pit.as_of_date
    LEFT JOIN {{ ref('sat_operadora_marca') }} AS sm
        ON pit.sat_operadora_marca_pk = sm.hk_operadora
        AND pit.sat_operadora_marca_ldts = sm.load_date
)

SELECT
    curr.hk_operadora,
    curr.hk_periodo,
    curr.operadora,
    curr.fecha_corte,
    curr.marca_comercial_vigente,
    curr.grupo_controlador_vigente,
    curr.estado_marca_vigente,
    curr.lineas_activas_operadora,
    curr.total_nacional_lineas_activas,
    curr.poblacion_nacional,
    curr.densidad_nacional_lineas_activas,
    ROUND(
        CAST(curr.lineas_activas_operadora AS DOUBLE)
        / NULLIF(CAST(curr.total_nacional_lineas_activas AS DOUBLE), 0.0),
        6
    ) AS market_share_pct,
    ROUND(
        CAST(curr.lineas_activas_operadora AS DOUBLE)
        / NULLIF(CAST(curr.poblacion_nacional AS DOUBLE), 0.0),
        6
    ) AS densidad_operadora_pct,
    prev_m.lineas_activas_operadora AS lineas_mes_anterior,
    curr.lineas_activas_operadora - prev_m.lineas_activas_operadora AS var_mom_lineas,
    ROUND(
        CAST(curr.lineas_activas_operadora - prev_m.lineas_activas_operadora AS DOUBLE)
        / NULLIF(CAST(prev_m.lineas_activas_operadora AS DOUBLE), 0.0),
        6
    ) AS var_mom_pct,
    prev_y.lineas_activas_operadora AS lineas_anio_anterior,
    curr.lineas_activas_operadora - prev_y.lineas_activas_operadora AS var_yoy_lineas,
    ROUND(
        CAST(curr.lineas_activas_operadora - prev_y.lineas_activas_operadora AS DOUBLE)
        / NULLIF(CAST(prev_y.lineas_activas_operadora AS DOUBLE), 0.0),
        6
    ) AS var_yoy_pct,
    curr.max_load_date AS load_date
FROM con_auditoria_marca AS curr
LEFT JOIN operadora_mensual AS prev_m
    ON curr.hk_operadora = prev_m.hk_operadora
    AND prev_m.fecha_corte = ADD_MONTHS(curr.fecha_corte, -1)
LEFT JOIN operadora_mensual AS prev_y
    ON curr.hk_operadora = prev_y.hk_operadora
    AND prev_y.fecha_corte = ADD_MONTHS(curr.fecha_corte, -12)
