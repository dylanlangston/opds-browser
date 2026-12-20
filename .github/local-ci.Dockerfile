FROM ghcr.io/actions/actions-runner:latest

USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        fonts-dejavu-core \
        gcc-multilib \
        libc6-dev-i386 \
        make \
        unzip \
    && rm -rf /var/lib/apt/lists/*
USER runner
