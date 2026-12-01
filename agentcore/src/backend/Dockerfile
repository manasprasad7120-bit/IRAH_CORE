FROM python:3.12-slim

COPY --from=ghcr.io/astral-sh/uv@sha256:4b96ee9429583983fd172c33a02ecac5242d63fb46bc27804748e38c1cc9ad0d /uv /uvx /bin/

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/app/.venv/bin:$PATH" \
    UV_HTTP_TIMEOUT=60 \
    UV_HTTP_RETRIES=8 \
    UV_CONCURRENT_DOWNLOADS=4 \
    CONFIG_DIR=/tmp/agentcore

WORKDIR /app

COPY pyproject.toml uv.lock ./
COPY base ./base
RUN uv sync --frozen --no-dev

RUN useradd --create-home --uid 10001 agentcore \
    && mkdir -p /tmp/agentcore \
    && chown -R agentcore:agentcore /app /tmp/agentcore

USER 10001:10001

EXPOSE 7860

CMD ["uvicorn", "agentcore.main:create_app", "--factory", "--host", "0.0.0.0", "--port", "7860"]
