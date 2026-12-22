{{
    config(
        materialized='incremental',
        schema=var('silver_glb_rv_schema', 'silver_glb_rv'),
        tags=['layer:silver_rv', 'domain:glb', 'model:hub_operadora']
    )
}}

/*
  Hub Raw Vault Global (AutomateDV):
  Entidad core empresarial transversal a todos los dominios ARCOTEL:
  operadora móvil (CONECEL, OTECEL, CNT EP).
  Carga multi-fuente desde las 3 vistas de staging por operadora.
*/

{%- set yaml_metadata -%}
source_model:
  - 'v_stg_sma_lineas_servicio'
  - 'v_stg_sma_lineas_modalidad'
  - 'v_stg_sma_lineas_tecnologia'
src_pk: 'hk_operadora'
src_nk: 'operadora'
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
