{{
    config(
        materialized='incremental',
        schema=var('silver_sma_rv_schema', 'silver_sma_rv'),
        tags=['layer:silver_rv', 'domain:sma', 'model:sat_lineas_tecnologia']
    )
}}

/*
  Satélite Raw Vault (AutomateDV):
  Métricas históricas de líneas activas del SMA por operadora, tecnología y período.
  Detecta únicamente cambios en cantidad_lineas vía hd_lineas_tecnologia; periodo_raw y
  source_file se preservan como columnas extra de auditoría.
*/

{%- set yaml_metadata -%}
source_model: 'v_stg_sma_lineas_tecnologia'
src_pk: 'hk_lineas_tecnologia'
src_hashdiff: 'hd_lineas_tecnologia'
src_payload:
  - 'cantidad_lineas'
src_extra_columns:
  - 'periodo_raw'
  - 'source_file'
src_eff: 'effective_from'
src_ldts: 'load_date'
src_source: 'record_source'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.sat(
    src_pk=metadata_dict['src_pk'],
    src_hashdiff=metadata_dict['src_hashdiff'],
    src_payload=metadata_dict['src_payload'],
    src_extra_columns=metadata_dict['src_extra_columns'],
    src_eff=metadata_dict['src_eff'],
    src_ldts=metadata_dict['src_ldts'],
    src_source=metadata_dict['src_source'],
    source_model=metadata_dict['source_model']
) }}
