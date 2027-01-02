FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY *.py ./
ENV OTEL_EXPORTER_OTLP_PROTOCOL=grpc \
    OTEL_SEMCONV_STABILITY_OPT_IN=http \
    OTEL_PYTHON_FLASK_EXCLUDED_URLS=health \
    OTEL_LOGS_EXPORTER=none
USER 10001
CMD ["sh","-c","exec opentelemetry-instrument gunicorn --bind 0.0.0.0:$PORT app:app"]
