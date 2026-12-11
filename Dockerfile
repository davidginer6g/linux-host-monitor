# Image used by the Docker Compose demo and by the test suite.
# On a real host the script runs from a systemd timer instead (see systemd/).

FROM debian:trixie-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends bash ca-certificates curl postgresql-client \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --system --no-create-home --shell /usr/sbin/nologin monitor \
    && install -d -o monitor -g monitor /var/lib/linux-host-monitor

COPY scripts/ /opt/linux-host-monitor/scripts/
COPY docker/loop.sh /usr/local/bin/monitor-loop

USER monitor
ENV STATE_DIR=/var/lib/linux-host-monitor
CMD ["monitor-loop"]

# Test image: runtime + bats + the test suite.
FROM runtime AS test
USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends bats \
    && rm -rf /var/lib/apt/lists/*
COPY tests/ /opt/linux-host-monitor/tests/
WORKDIR /opt/linux-host-monitor
USER monitor
CMD ["bats", "tests/unit"]
