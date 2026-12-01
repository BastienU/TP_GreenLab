FROM python:3.12

RUN pip install --no-cache-dir "openpyxl~=3.1"

COPY split_excel.py /app/split_excel.py
ENTRYPOINT ["python", "/app/split_excel.py"]
