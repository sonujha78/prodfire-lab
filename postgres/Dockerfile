FROM postgres:16-alpine
RUN apk add --no-cache pgbackrest \
 && mkdir -p /var/lib/pgbackrest \
 && chown postgres:postgres /var/lib/pgbackrest
