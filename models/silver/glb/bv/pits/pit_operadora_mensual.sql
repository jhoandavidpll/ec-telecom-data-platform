{{
    config(
        materialized='table',
        schema=var('silver_glb_bv_schema', 'silver_glb_bv'),
        tags=['layer:silver_bv', 'domain:glb', 'model:pit_operadora_mensual']
    )
}}

/*
  Point-In-Time (PIT) Business Vault Global (AutomateDV):
  Para cada (hk_operadora, as_of_date) mensual, precalcula exactamente qué versión de
  sat_operadora_marca estaba vigente en ese corte (auditoría as-was: Movistar/Tuenti ->
  adquisición Millicom oct 2025 -> rebranding nacional Tigo oct 2026).

  Materializado como tabla Delta completa (table): evita el bug de paréntesis de
  automate_dv 0.11.5 en pit_incremental con enable_native_hashes=true y reconstruye
  ~650 filas en < 2 segundos.
*/

{%- set yaml_metadata -%}
source_model: 'hub_operadora'
src_pk: 'hk_operadora'
as_of_dates_table: 'as_of_date_mensual'
satellites:
  sat_operadora_marca:
    pk:
      PK: 'hk_operadora'
    ldts:
      LDTS: 'load_date'
stage_tables_ldts:
  v_stg_operadora_marca_historia: 'load_date'
src_ldts: 'load_date'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.pit(
    source_model=metadata_dict['source_model'],
    src_pk=metadata_dict['src_pk'],
    as_of_dates_table=metadata_dict['as_of_dates_table'],
    satellites=metadata_dict['satellites'],
    stage_tables_ldts=metadata_dict['stage_tables_ldts'],
    src_ldts=metadata_dict['src_ldts']
) }}
