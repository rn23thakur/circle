FROM python:3.13-slim
# ffmpeg converts voice notes (webm, ogg, m4a) to WAV before speech-to-text
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
RUN mkdir /data
ENV PYTHONUNBUFFERED=1
CMD ["python", "main.py"]
