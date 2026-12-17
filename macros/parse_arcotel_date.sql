{% macro parse_arcotel_date(column_name) -%}
{#
  Normaliza los formatos de período publicados en los Excel históricos de ARCOTEL
  hacia una fecha estándar DATE (primer día del mes correspondiente).

  Casos soportados:
    1. Cierres anuales ('2008', '2009', '2025') -> YYYY-12-01
       (en las series mensuales de ARCOTEL el año solo representa el cierre de diciembre)
    2. Mes en español + año con o sin separador ('Ene 2025', 'Ene2026', 'Sept 2023', 'Enero 2026') -> YYYY-MM-01
    3. Formatos ISO ('YYYY-MM-DD', 'YYYY-MM') -> DATE
    4. Nulos y valores vacíos/basura delegados a clean_null_or_empty() -> NULL
#}
{%- set cleaned -%}
({{ clean_null_or_empty(column_name) }})
{%- endset -%}

{%- set month_token -%}
REGEXP_EXTRACT(LOWER({{ cleaned }}), '^([a-záéíóúñ]+)[\\s\\-\\/_\\.]*([0-9]{4})$', 1)
{%- endset -%}

{%- set year_token -%}
REGEXP_EXTRACT(LOWER({{ cleaned }}), '^([a-záéíóúñ]+)[\\s\\-\\/_\\.]*([0-9]{4})$', 2)
{%- endset -%}

CASE
    WHEN {{ cleaned }} IS NULL THEN CAST(NULL AS DATE)

    -- Formato ISO completo: YYYY-MM-DD
    WHEN {{ cleaned }} RLIKE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
        THEN TRY_TO_DATE({{ cleaned }}, 'yyyy-MM-dd')

    -- Formato ISO año-mes: YYYY-MM -> YYYY-MM-01
    WHEN {{ cleaned }} RLIKE '^[0-9]{4}-[0-9]{2}$'
        THEN TRY_TO_DATE(CONCAT({{ cleaned }}, '-01'), 'yyyy-MM-dd')

    -- Cierre anual ARCOTEL: YYYY -> YYYY-12-01 (diciembre del año)
    WHEN {{ cleaned }} RLIKE '^[0-9]{4}$'
        THEN TRY_TO_DATE(CONCAT({{ cleaned }}, '-12-01'), 'yyyy-MM-dd')

    -- Mes en español (3 letras, 4 letras como 'Sept', o nombre completo) + año (con o sin espacio)
    WHEN LOWER({{ cleaned }}) RLIKE '^[a-záéíóúñ]+[\\s\\-\\/_\\.]*[0-9]{4}$'
        THEN TRY_TO_DATE(
            CONCAT(
                {{ year_token }},
                '-',
                CASE {{ month_token }}
                    WHEN 'ene' THEN '01'
                    WHEN 'enero' THEN '01'
                    WHEN 'feb' THEN '02'
                    WHEN 'febrero' THEN '02'
                    WHEN 'mar' THEN '03'
                    WHEN 'marzo' THEN '03'
                    WHEN 'abr' THEN '04'
                    WHEN 'abril' THEN '04'
                    WHEN 'may' THEN '05'
                    WHEN 'mayo' THEN '05'
                    WHEN 'jun' THEN '06'
                    WHEN 'junio' THEN '06'
                    WHEN 'jul' THEN '07'
                    WHEN 'julio' THEN '07'
                    WHEN 'ago' THEN '08'
                    WHEN 'agosto' THEN '08'
                    WHEN 'sep' THEN '09'
                    WHEN 'sept' THEN '09'
                    WHEN 'set' THEN '09'
                    WHEN 'septiembre' THEN '09'
                    WHEN 'setiembre' THEN '09'
                    WHEN 'oct' THEN '10'
                    WHEN 'octubre' THEN '10'
                    WHEN 'nov' THEN '11'
                    WHEN 'noviembre' THEN '11'
                    WHEN 'dic' THEN '12'
                    WHEN 'diciembre' THEN '12'
                    ELSE NULL
                END,
                '-01'
            ),
            'yyyy-MM-dd'
        )

    ELSE CAST(NULL AS DATE)
END
{%- endmacro %}
