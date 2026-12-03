{#
    Par défaut, dbt préfixe les schémas personnalisés par le schéma du profil
    (analytics_staging). On utilise directement le nom de la couche.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
