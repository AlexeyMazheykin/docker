FROM mariadb:11.8

# init-скрипты в MariaDB запускаются от пользователя mysql, поэтому 755
COPY --chmod=755 docker/mariadb/01-create-bitrix-user.sh /docker-entrypoint-initdb.d/01-create-bitrix-user.sh
RUN chmod 755 /docker-entrypoint-initdb.d/01-create-bitrix-user.sh
