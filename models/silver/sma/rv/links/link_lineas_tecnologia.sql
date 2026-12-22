{{
    config(
        materialized='incremental',
        schema=var('silver_sma_rv_schema', 'silver_sma_rv'),
        tags=['layer:silver_rv', 'domain:sma', 'model:link_lineas_tecnologia']
    )
}}

/*
  Link Raw Vault (AutomateDV):
  Relación mensual (operadora × tecnologia × periodo) para líneas activas del SMA (ARCOTEL 1.1.3).
*/

{%- set yaml_metadata -%}
source_model: 'v_stg_sma_lineas_tecnologia'
src_pk: 'hk_lineas_tecnologia'
src_fk:
  - 'hk_operadora'
  - 'hk_tecnologia'
  - 'hk_periodo'
src_ldts: 'load_date'
src_source: 'record_source'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.link(
    src_pk=metadata_dict['src_pk'],
    src_fk=metadata_dict['src_fk'],
    src_ldts=metadata_dict['src_ldts'],
    src_source=metadata_dict['src_source'],
    source_model=metadata_dict['source_model']
) }}
