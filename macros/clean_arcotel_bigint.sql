{% macro clean_arcotel_bigint(column_name) -%}
{#
  Normaliza conteos enteros publicados en los Excel de ARCOTEL (líneas activas,
  población nacional) hacia BIGINT, redondeando al entero más cercano (HALF_UP,
  equivalente al formato visual #,##0 de Excel).

  Por qué ROUND(..., 0) y no truncamiento:
    - Los Excel oficiales contienen decimales por fórmulas/prorrateos
      (ej. 7313331.557142857 -> 7313332, 6296032.2128277775 -> 6296032) y ruido
      de punto flotante IEEE 754 (ej. 3155020.9999999995 -> 3155021).
    - Pasa previamente por clean_null_or_empty() para neutralizar cadenas vacías
      o tokens ('N/D', '-', 'NaN') antes de TRY_CAST(... AS DOUBLE).
#}
CAST(ROUND(TRY_CAST({{ clean_null_or_empty(column_name) }} AS DOUBLE), 0) AS BIGINT)
{%- endmacro %}
