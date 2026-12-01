FROM python:3.12

COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

WORKDIR /usr/app/dbt
ENV DBT_PROFILES_DIR=/usr/app/dbt
ENTRYPOINT ["dbt"]
CMD ["debug"]
