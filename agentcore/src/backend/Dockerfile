FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DEFAULT_TIMEOUT=60 \
    PIP_RETRIES=8 \
    CONFIG_DIR=/tmp/agentcore

WORKDIR /app

RUN pip install --no-cache-dir uv

COPY pyproject.toml uv.lock ./
COPY base ./base
RUN uv pip install --system .

RUN useradd --create-home --uid 10001 agentcore \
    && mkdir -p /tmp/agentcore \
    && chown -R agentcore:agentcore /app /tmp/agentcore

USER 10001:10001

EXPOSE 7860

CMD ["uvicorn", "agentcore.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "7860"]
