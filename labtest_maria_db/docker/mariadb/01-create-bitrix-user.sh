#!/bin/bash
# Выполняется только при первом создании пустого тома.
set -eu

mariadb --protocol=socket -uroot -p"${MARIADB_ROOT_PASSWORD}" <<EOSQL
CREATE DATABASE IF NOT EXISTS labtest CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${MYSQL_BITRIX_USER}'@'%' IDENTIFIED BY '${MYSQL_BITRIX_PASSWORD}';
GRANT ALL PRIVILEGES ON *.* TO '${MYSQL_BITRIX_USER}'@'%';
FLUSH PRIVILEGES;
EOSQL
