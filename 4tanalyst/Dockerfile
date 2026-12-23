# Production image for 4tAnalyst, whose repository only has a development one.
# Built with the app repository as the context: scripts/build-push.sh 4tanalyst main <registry>
FROM python:3.11-slim

ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 HOME=/tmp
WORKDIR /opt/4tanalyst

COPY . .

# Editable installs keep the folder layout the app finds its files by. Versions are pinned by the
# app's own constraints file.
RUN pip install --no-cache-dir uv && uv pip install --system --no-cache -c constraints.txt \
    -e mcp_common/ -e standards_mcp/ -e fortimanager_mcp/ -e feedback_mcp/ -e intake_mcp/ \
    -e zone_mcp/ -e planner/ -e psirt/ -e psirt_mcp/ -e hygiene/ -e hygiene_mcp/ -e fwanalyst_server/

RUN useradd --uid 1000 --no-create-home --shell /usr/sbin/nologin appuser \
    && mkdir -p data && chown appuser:appuser data
USER appuser

EXPOSE 8000
CMD ["python", "-m", "fwanalyst_server"]
