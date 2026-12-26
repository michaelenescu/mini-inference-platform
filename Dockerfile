# Image of the gateway, run as a pod inside the kind cluster
# Build: docker build -t gateway:dev .   (done by up.ps1)
FROM python:3.10-slim
WORKDIR /app
# Libraries first: Docker reuses this layer as long as requirements.txt doesn't change
COPY gateway/requirements.txt gateway/requirements.txt
RUN pip install --no-cache-dir --root-user-action=ignore --disable-pip-version-check -r gateway/requirements.txt
# Then the code, which changes more often
COPY gateway/ gateway/
# Port uvicorn listens on: 8000 by default, Helm can change it (gateway.port)
ENV PORT=8000
EXPOSE $PORT
# Number of uvicorn processes, each with its own event loop: 1 by default, like on Windows
ENV WORKERS=1
# Shell form so that $PORT and $WORKERS are replaced; exec so uvicorn receives Kubernetes' stop signal
CMD exec uvicorn gateway.main:app --host 0.0.0.0 --port $PORT --no-access-log --workers $WORKERS
