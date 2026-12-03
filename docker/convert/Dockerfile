FROM python:3.12-alpine

RUN pip install --no-cache-dir "openpyxl~=3.1"

COPY excel_to_json.py /app/excel_to_json.py
COPY crontab /etc/crontabs/root

# Une conversion au démarrage, puis cron (busybox crond) au premier plan.
CMD ["sh", "-c", "python /app/excel_to_json.py && exec crond -f -l 8"]
