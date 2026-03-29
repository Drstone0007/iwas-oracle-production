# IWAS ORACLE — Dockerfile
# I WAS before I AM

FROM python:3.12-slim AS base

WORKDIR /app

# System dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl git build-essential \
    && rm -rf /var/lib/apt/lists/*

# Python dependencies
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# ─── ORACLE CORE ───
FROM base AS oracle

COPY oracle/ ./oracle/
COPY config/ ./config/
COPY scripts/ ./scripts/

# Create workspace directory
RUN mkdir -p /workspace

EXPOSE 8000 8001

HEALTHCHECK --interval=30s --timeout=10s --retries=3 --start-period=60s \
    CMD curl -f http://localhost:8000/health || exit 1

CMD ["python", "-m", "oracle.server", "--host", "0.0.0.0", "--port", "8000"]
