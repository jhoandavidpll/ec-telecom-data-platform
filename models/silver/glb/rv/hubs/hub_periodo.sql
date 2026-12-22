{{
    config(
        materialized='incremental',
        schema=var('silver_glb_rv_schema', 'silver_glb_rv'),
        tags=['layer:silver_rv', 'domain:glb', 'model:hub_periodo']
    )
}}

/*
  Hub Raw Vault Global (AutomateDV):
  Entidad transversal de período de corte regulatorio mensual reportado por ARCOTEL
  (fecha_corte). Carga multi-fuente desde las 4 vistas de staging de SMA.
*/

{%- set yaml_metadata -%}
source_model:
  - 'v_stg_sma_lineas_servicio'
  - 'v_stg_sma_lineas_modalidad'
  - 'v_stg_sma_lineas_tecnologia'
  - 'v_stg_sma_metricas_nacionales'
src_pk: 'hk_periodo'
src_nk: 'fecha_corte'
src_ldts: 'load_date'
src_source: 'record_source'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.hub(
    src_pk=metadata_dict['src_pk'],
    src_nk=metadata_dict['src_nk'],
    src_ldts=metadata_dict['src_ldts'],
    src_source=metadata_dict['src_source'],
    source_model=metadata_dict['source_model']
) }}
