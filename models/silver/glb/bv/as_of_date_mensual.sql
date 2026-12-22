{{
    config(
        materialized='table',
        schema=var('silver_glb_bv_schema', 'silver_glb_bv'),
        tags=['layer:silver_bv', 'domain:glb', 'model:as_of_date_mensual']
    )
}}

/*
  Calendario Point-In-Time (Business Vault Global):
  Genera una fila por cada período mensual reportado en hub_periodo (as_of_date TIMESTAMP),
  utilizado por automate_dv.pit() para resolver el estado vigente de cada satélite en cada mes.
*/

SELECT DISTINCT
    CAST(fecha_corte AS TIMESTAMP) AS as_of_date,
    fecha_corte
FROM {{ ref('hub_periodo') }}
WHERE fecha_corte IS NOT NULL
ORDER BY as_of_date
