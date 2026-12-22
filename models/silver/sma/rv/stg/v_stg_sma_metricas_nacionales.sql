{{
    config(
        materialized='view',
        schema=var('silver_sma_rv_schema', 'silver_sma_rv'),
        tags=['layer:silver_rv', 'domain:sma', 'model:metricas_nacionales']
    )
}}

/*
  Staging Raw Vault (AutomateDV):
  Fuente: raw_sma_metricas_nacionales (Bronze)
  Grano: (fecha_corte)
  Nota: periodo_raw y source_file quedan fuera del hashdiff para evitar falsos
  cambios en histórico cuando cambia el nombre del Excel mensual.
*/

{%- set yaml_metadata -%}
source_model: 'raw_sma_metricas_nacionales'

derived_columns:
  effective_from: 'fecha_corte'

hashed_columns:
  hk_periodo: 'fecha_corte'
  hd_metricas_nacionales:
    is_hashdiff: true
    columns:
      - 'total_nacional_lineas_activas'
      - 'poblacion_nacional'
      - 'densidad_nacional_lineas_activas'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.stage(
    include_source_columns=true,
    source_model=metadata_dict['source_model'],
    derived_columns=metadata_dict['derived_columns'],
    hashed_columns=metadata_dict['hashed_columns']
) }}
