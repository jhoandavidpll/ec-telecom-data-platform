{{
    config(
        materialized='view',
        schema=var('silver_glb_rv_schema', 'silver_glb_rv'),
        tags=['layer:silver_rv', 'domain:glb', 'model:operadora_marca']
    )
}}

/*
  Staging Raw Vault Global (AutomateDV):
  Fuente: seed_operadora_marca_historia (catálogo versionado de marcas y grupos controladores).
  Nota: load_date se alinea a CAST(effective_from AS TIMESTAMP) para representar la línea de tiempo
  efectiva de cada hito societario/de marca y habilitar joins Point-In-Time (PIT) por fecha de corte.
*/

{%- set yaml_metadata -%}
source_model: 'seed_operadora_marca_historia'

derived_columns:
  load_date: 'CAST(effective_from AS TIMESTAMP)'
  record_source: '!seed_operadora_marca_historia'

hashed_columns:
  hk_operadora: 'operadora'
  hd_operadora_marca:
    is_hashdiff: true
    columns:
      - 'marca_comercial'
      - 'grupo_controlador'
      - 'estado_marca'
      - 'hito_auditoria'
{%- endset -%}

{% set metadata_dict = fromyaml(yaml_metadata) %}

{{ automate_dv.stage(
    include_source_columns=true,
    source_model=metadata_dict['source_model'],
    derived_columns=metadata_dict['derived_columns'],
    hashed_columns=metadata_dict['hashed_columns']
) }}
