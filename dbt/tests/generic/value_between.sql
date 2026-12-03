{#
    Test générique : la colonne reste dans une plage plausible.
    Les valeurs nulles sont ignorées (mesure absente d'un réseau).
    Usage :
      - value_between:
          min_value: 0
          max_value: 100
#}
{% test value_between(model, column_name, min_value, max_value) %}

select {{ column_name }}
from {{ model }}
where {{ column_name }} < {{ min_value }}
   or {{ column_name }} > {{ max_value }}

{% endtest %}
