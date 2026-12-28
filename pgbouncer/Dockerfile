FROM alpine:3.21
RUN apk add --no-cache pgbouncer
COPY pgbouncer.ini /etc/pgbouncer/pgbouncer.ini
USER nobody
ENTRYPOINT ["sh", "-c", "umask 077; printf '\"app\" \"%s\"\\n' \"$DB_PASSWORD\" > /tmp/userlist.txt; exec pgbouncer /etc/pgbouncer/pgbouncer.ini"]
