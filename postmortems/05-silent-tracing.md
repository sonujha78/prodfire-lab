# Postmortem 05: tracing silently off (lab exercise)

- **Impact:** no traces, while every container reported healthy.
- **Cause:** the OTLP settings were never added to Compose, so the exporter defaulted to gRPC, which was not installed.
- **Detection:** a traceback in container logs.
- **Fix:** set the settings in the Dockerfile and rebuilt.
- **Lesson:** verify telemetry after a deploy.
