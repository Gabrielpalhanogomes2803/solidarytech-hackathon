FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py .
USER 10001
CMD ["sh","-c","exec gunicorn --no-control-socket --bind 0.0.0.0:$PORT app:app"]
