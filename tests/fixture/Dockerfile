# A minimal image for testing the smoke test and the image action: serves its revision at /
# and, unless built with HEALTHY=0, 200 at /healthz.
FROM busybox:stable
ARG REVISION=unknown
ARG HEALTHY=1
LABEL org.opencontainers.image.revision=$REVISION
RUN mkdir -p /www && echo "$REVISION" > /www/index.html && \
    if [ "$HEALTHY" = 1 ]; then echo ok > /www/healthz; fi
EXPOSE 8080
# Quick both ways, for the tests: healthy at the first 100ms poll; a broken image is
# unhealthy about 3s after the start period.
HEALTHCHECK --interval=1s --timeout=1s --start-period=1s --start-interval=100ms --retries=2 \
  CMD wget -qO /dev/null http://127.0.0.1:8080/healthz || exit 1
CMD ["sh", "-c", "date > /data/started && exec httpd -f -p 8080 -h /www"]
