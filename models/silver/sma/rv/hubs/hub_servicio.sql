{{
    config(
        materialized='incremental',
        schema=var('silver_sma_rv_schema', 'silver_sma_rv'),
        tags=['layer:silver_rv', 'domain:sma', 'model:hub_servicio']
    )
}}

/*
  Hub Raw Vault (AutomateDV):
  Catálogo de servicios del SMA (TELEFONIA, TELEFONIA_E_INTERNET, INTERNET, DATOS).
*/

{%- set yaml_metadata -%}
source_model: 'v_stg_sma_lineas_servicio'
src_pk: 'hk_servicio'
src_nk: 'servicio'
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
