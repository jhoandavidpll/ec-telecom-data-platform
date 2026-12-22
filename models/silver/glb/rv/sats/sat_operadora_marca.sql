{{
    config(
        materialized='incremental',
        schema=var('silver_glb_rv_schema', 'silver_glb_rv'),
        tags=['layer:silver_rv', 'domain:glb', 'model:sat_operadora_marca'],
        apply_source_filter=true
    )
}}

/*
  Satélite Raw Vault Global (AutomateDV):
  Historial auditable de marcas comerciales y grupos controladores asociado a hub_operadora.
  Preserva todas las versiones históricas (ej. OTECEL: Movistar/Tuenti -> Transición Millicom
  oct 2025 -> Tigo oct 2026; CONECEL: Porta -> Claro feb 2011).
  apply_source_filter=true garantiza idempotencia incremental en recargas posteriores.
*/

{%- set yaml_metadata -%}
source_model: 'v_stg_operadora_marca_historia'
src_pk: 'hk_operadora'
src_hashdiff: 'hd_operadora_marca'
src_payload:
  - 'marca_comercial'
  - 'grupo_controlador'
  - 'estado_marca'
  - 'hito_auditoria'
src_eff: 'effective_from'
src_ldts: 'load_date'
src_source: 'record_source'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.sat(
    src_pk=metadata_dict['src_pk'],
    src_hashdiff=metadata_dict['src_hashdiff'],
    src_payload=metadata_dict['src_payload'],
    src_eff=metadata_dict['src_eff'],
    src_ldts=metadata_dict['src_ldts'],
    src_source=metadata_dict['src_source'],
    source_model=metadata_dict['source_model']
) }}
