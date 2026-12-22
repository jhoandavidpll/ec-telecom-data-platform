{{
    config(
        materialized='view',
        schema=var('silver_sma_rv_schema', 'silver_sma_rv'),
        tags=['layer:silver_rv', 'domain:sma', 'model:lineas_tecnologia']
    )
}}

/*
  Staging Raw Vault (AutomateDV):
  Fuente: raw_sma_lineas_tecnologia (Bronze)
  Grano: (fecha_corte, operadora, tecnologia)
  Nota: periodo_raw y source_file quedan fuera del hashdiff para evitar falsos
  cambios en histórico cuando cambia el nombre del Excel mensual.
*/

{%- set yaml_metadata -%}
source_model: 'raw_sma_lineas_tecnologia'

derived_columns:
  effective_from: 'fecha_corte'

hashed_columns:
  hk_operadora: 'operadora'
  hk_tecnologia: 'tecnologia'
  hk_periodo: 'fecha_corte'
  hk_lineas_tecnologia:
    - 'operadora'
    - 'tecnologia'
    - 'fecha_corte'
  hd_lineas_tecnologia:
    is_hashdiff: true
    columns:
      - 'cantidad_lineas'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.stage(
    include_source_columns=true,
    source_model=metadata_dict['source_model'],
    derived_columns=metadata_dict['derived_columns'],
    hashed_columns=metadata_dict['hashed_columns']
) }}
