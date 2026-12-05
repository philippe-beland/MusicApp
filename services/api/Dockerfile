# Parse-only service (MusicXML / MuseScore / MIDI). Build from services/api/.
FROM python:3.13-slim

# MuseScore CLI for .mscz -> MusicXML conversion. Debian ships MuseScore 3, which
# may not open files saved by MuseScore 4; set MSCORE_PATH to a MuseScore 4
# AppImage/binary in a derived image if you need that.
RUN apt-get update \
    && apt-get install -y --no-install-recommends musescore3 \
    && rm -rf /var/lib/apt/lists/*

ENV QT_QPA_PLATFORM=offscreen \
    XDG_RUNTIME_DIR=/tmp/runtime \
    PYTHONUNBUFFERED=1

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY server.py ./
COPY src ./src
COPY db ./db

# Set PARSE_API_KEY at deploy time; the Swift app sends it as X-API-Key.
EXPOSE 8000
CMD ["sh", "-c", "uvicorn server:app --host 0.0.0.0 --port ${PORT:-8000}"]
