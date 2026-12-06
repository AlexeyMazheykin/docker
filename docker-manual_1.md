# Локальная разработка: Docker + Caddy + `.loc` домены (с нуля на новой машине)

Мануал описывает, как развернуть всё с нуля: общий прокси Caddy, DNS для `.loc`, сайты в Docker, а также `labtest.loc` на MariaDB 11.8.

Все команды `docker compose ...` выполняются **в папке проекта**, где лежит `docker-compose.yml`.

---

## 0. Как всё устроено

```
Браузер -> http://labtest.loc
        -> DNS (dnsmasq) или /etc/hosts  -> 127.0.0.1
        -> Caddy (проект docker-proxy, порт 80)
        -> host.docker.internal:WEB_PORT
        -> контейнер web (Apache + PHP)
        -> контейнер db (MySQL / MariaDB), хост БД в коде сайта: db
```

Ключевые правила:

- Caddy один на всех, слушает порт 80 и по домену решает, на какой порт хоста отправить запрос.
- У каждого сайта свой `docker compose` и своя docker-сеть. Имя `db` работает только внутри сети своего проекта, поэтому у всех сайтов хост БД одинаково `db`.
- Порты на хосте (`WEB_PORT` и порт БД) должны быть **уникальными** у каждого проекта.
- Имя контейнера собирается как `<папка проекта>-<сервис>-<номер>`. В командах удобнее использовать имя **сервиса** (`docker compose restart caddy`).

---

## 1. Что установить

| Что | macOS | Linux | Windows |
|---|---|---|---|
| Docker | Docker Desktop | Docker Engine + compose plugin | Docker Desktop (WSL2) |
| git | `xcode-select --install` | `apt install git` | Git for Windows |
| dnsmasq (wildcard DNS) | `brew install dnsmasq` | dnsmasq / systemd-resolved | Acrylic DNS Proxy |
| mysql-клиент (необязательно) | `brew install mysql-client` | `apt install mariadb-client` | - |

Проверка:

```bash
docker --version
docker compose version
```

Порт 80 на машине должен быть свободен: `sudo lsof -i :80`.

---

## 2. Структура папок

```
~/Documents/
├── docker-proxy/            # Caddy, один на все сайты
│   ├── docker-compose.yml
│   └── Caddyfile
├── cmd-online.loc/          # проект (порт 8088, БД 33068)
├── amplisens.loc/           # 8089
├── kino.loc/                # 8090
├── webinar.crie.loc/        # 8091
├── crie.loc/                # 8092
├── plus-centr.loc/          # 8093
└── labtest.loc/             # 8094, БД 33069 (MariaDB 11.8)
    ├── .env
    ├── docker-compose.yml
    └── docker/
        ├── php/{Dockerfile, php.ini, xdebug.ini}
        └── mariadb/{Dockerfile, 01-create-bitrix-user.sh}
```

Что нужно перенести на новую машину кроме кода из git:

- файлы `.env` (обычно в git не лежат);
- дампы баз (`.sql`);
- загруженные пользовательские файлы сайтов (например `upload/`), если они не в git.

---

## 3. Шаг 1: Caddy (docker-proxy)

Это шаблон. Сверьте его с вашим текущим `docker-proxy/docker-compose.yml`: имя сервиса должно быть `caddy`.

`docker-proxy/docker-compose.yml`:

```yaml
services:
  caddy:
    image: caddy:2-alpine
    ports:
      - "80:80"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile
      - caddy_data:/data
      - caddy_config:/config
    extra_hosts:
      - "host.docker.internal:host-gateway"   # нужно на Linux; на macOS/Windows безвредно
    restart: unless-stopped

volumes:
  caddy_data:
  caddy_config:
```

`docker-proxy/Caddyfile`:

```
http://cmd-online.loc, http://192.168.0.103 {
    reverse_proxy host.docker.internal:8088
}
http://amplisens.loc {
    reverse_proxy host.docker.internal:8089
}
http://kino.loc {
    reverse_proxy host.docker.internal:8090
}
http://webinar.crie.loc {
    reverse_proxy host.docker.internal:8091
}
http://crie.loc {
    reverse_proxy host.docker.internal:8092
}
http://plus-centr.loc {
    reverse_proxy host.docker.internal:8093
}
http://labtest.loc, http://*.labtest.loc {
    reverse_proxy host.docker.internal:8094
}
```

Замечания:

- `http://192.168.0.103` это IP конкретной машины в локальной сети. На новой машине замените на её IP или уберите.
- `*.labtest.loc` не включает сам `labtest.loc`, поэтому корень указан отдельно.
- Один и тот же адрес нельзя описывать дважды, иначе Caddy не стартует с ошибкой `ambiguous site definition`.
- Каждый порт один раз: `plus-centr.loc` и `labtest.loc` не должны смотреть на один порт.

Запуск:

```bash
cd ~/Documents/docker-proxy
docker compose up -d
docker compose logs caddy --tail 5
```

В логе не должно быть `Error: adapting config`. Предупреждение `Caddyfile input is not formatted` безобидно.

---

## 4. Шаг 2: DNS для `.loc`

### Вариант А: dnsmasq (рекомендуется, работает и для `*.labtest.loc`)

macOS:

```bash
brew install dnsmasq
echo 'address=/loc/127.0.0.1' >> $(brew --prefix)/etc/dnsmasq.conf
sudo brew services start dnsmasq

sudo mkdir -p /etc/resolver
echo 'nameserver 127.0.0.1' | sudo tee /etc/resolver/loc

sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
```

Проверка (именно `ping`, а не `nslookup`/`dig`, они игнорируют `/etc/resolver`):

```bash
ping -c1 1234.labtest.loc
```

Должен отвечать `127.0.0.1`.

### Вариант Б: /etc/hosts (без wildcard)

```
127.0.0.1 plus-centr.loc crie.loc amplisens.loc cmd-online.loc kino.loc webinar.crie.loc labtest.loc
```

Каждый поддомен вида `1234.labtest.loc` пришлось бы вписывать вручную, поэтому для labtest нужен dnsmasq.

### Доступ с других машин в сети

На их стороне нужен DNS, указывающий на IP вашей машины: поднять dnsmasq на сервере/роутере с `address=/loc/IP_СЕРВЕРА` и прописать его DNS-адресом.

---

## 5. Шаг 3: обычный проект (MySQL)

Пример на cmdonline. Каждый такой проект содержит:

- `docker-compose.yml` с сервисами `web` и `db`;
- `.env`:
  ```
  MYSQL_ROOT_PASSWORD=root
  MYSQL_BITRIX_USER=...
  MYSQL_BITRIX_PASSWORD=...
  WEB_PORT=8088
  ```
- `docker/php/Dockerfile`, `php.ini`, `xdebug.ini`;
- `docker/mysql/Dockerfile` (`FROM mysql:8.4`) и `01-create-bitrix-user.sh`.

Запуск и импорт дампа:

```bash
cd ~/Documents/cmd-online.loc
docker compose up -d --build
docker compose ps        # web: Up, db: Up (healthy)

docker compose exec -T db mysql -uroot -p"root" -e "CREATE DATABASE IF NOT EXISTS имя_базы CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
docker compose exec -T db mysql -uroot -p"root" имя_базы < ~/Downloads/dump.sql
```

В коде сайта хост БД: **`db`** (не `localhost`).

---

## 6. Шаг 4: labtest.loc на MariaDB 11.8

### `.env`

```
MYSQL_ROOT_PASSWORD=root
MYSQL_BITRIX_USER=labtest
MYSQL_BITRIX_PASSWORD=labtest
WEB_PORT=8094
```

### `docker-compose.yml`

```yaml
services:
  web:
    build:
      context: .
      dockerfile: docker/php/Dockerfile
    ports:
      - "${WEB_PORT}:80"
    volumes:
      - ./:/var/www/html
      - ./docker/php/xdebug.ini:/usr/local/etc/php/conf.d/zz-xdebug.ini:ro
    depends_on:
      db:
        condition: service_healthy

  db:
    build:
      context: .
      dockerfile: docker/mariadb/Dockerfile
    ports:
      - "127.0.0.1:33069:3306"
    command:
      - --character-set-server=utf8mb4
      - --collation-server=utf8mb4_unicode_ci
      - --default-time-zone=+03:00
    environment:
      MARIADB_ROOT_PASSWORD: ${MYSQL_ROOT_PASSWORD}
      MYSQL_BITRIX_USER: ${MYSQL_BITRIX_USER}
      MYSQL_BITRIX_PASSWORD: ${MYSQL_BITRIX_PASSWORD}
    volumes:
      - labtest_mariadb_data:/var/lib/mysql
    healthcheck:
      test: ["CMD-SHELL", "mariadb-admin ping -h localhost -uroot -p\"$$MARIADB_ROOT_PASSWORD\" --silent"]
      interval: 5s
      timeout: 5s
      retries: 20

volumes:
  labtest_mariadb_data:
```

### `docker/mariadb/Dockerfile`

```dockerfile
FROM mariadb:11.8

# init-скрипты в MariaDB запускаются от пользователя mysql, поэтому права 755
COPY --chmod=755 docker/mariadb/01-create-bitrix-user.sh /docker-entrypoint-initdb.d/01-create-bitrix-user.sh
RUN chmod 755 /docker-entrypoint-initdb.d/01-create-bitrix-user.sh
```

### `docker/mariadb/01-create-bitrix-user.sh`

```bash
#!/bin/bash
# Выполняется только при первом создании пустого тома.
set -eu

mariadb --protocol=socket -uroot -p"${MARIADB_ROOT_PASSWORD}" <<EOSQL
CREATE DATABASE IF NOT EXISTS labtest CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${MYSQL_BITRIX_USER}'@'%' IDENTIFIED BY '${MYSQL_BITRIX_PASSWORD}';
GRANT ALL PRIVILEGES ON *.* TO '${MYSQL_BITRIX_USER}'@'%';
FLUSH PRIVILEGES;
EOSQL
```

### Отличия MariaDB 11.x от MySQL

| MySQL | MariaDB 11.x |
|---|---|
| клиент `mysql` | `mariadb` |
| `mysqladmin`, `mysqldump` | `mariadb-admin`, `mariadb-dump` |
| `MYSQL_ROOT_PASSWORD` | `MARIADB_ROOT_PASSWORD` (старое имя тоже работает) |

Бинарников `mysql*` в образе MariaDB 11 нет, поэтому старые healthcheck и скрипты с `mysql` не подойдут.

### Первый запуск

```bash
cd ~/Documents/labtest.loc
docker compose up -d --build
docker compose ps
docker compose exec db mariadb -uroot -p"root" -e "SHOW DATABASES;"   # должна быть labtest
docker compose exec -T db mariadb -uroot -p"root" labtest < ~/Downloads/personal.sql
docker compose exec db mariadb -uroot -p"root" labtest -e "SHOW TABLES;"
```

Если дамп пришёл из MySQL 8 и импорт падает с `Unknown collation`:

```bash
sed -i '' 's/utf8mb4_0900_ai_ci/utf8mb4_unicode_ci/g' ~/Downloads/personal.sql
```

(на Linux `sed -i` без пустых кавычек).

### Код сайта

В `connect.php`:

```php
$sqlhost = "db";
$sqluser = "root";
$sqlpass = "root";
$db      = "labtest";
```

### Поддомены по 4 цифрам

Сайт открывается на `labtest.loc`, после ввода 4 цифр редиректит на `http://NNNN.labtest.loc`. Это работает благодаря wildcard в Caddyfile и dnsmasq. Если внутри Apache сайт отдаёт не то при обращении по поддомену, добавьте в виртуальный хост `ServerAlias *.labtest.loc`.

---

## 7. Таблица портов

| Домен | WEB_PORT | Порт БД на хосте |
|---|---|---|
| cmd-online.loc | 8088 | 33068 |
| amplisens.loc | 8089 | - |
| kino.loc | 8090 | - |
| webinar.crie.loc | 8091 | - |
| crie.loc | 8092 | - |
| plus-centr.loc | 8093 | - |
| labtest.loc (+ `*.labtest.loc`) | 8094 | 33069 |

Порты БД, не указанные в таблице, подставьте из `docker-compose.yml` соответствующего проекта. Новый сайт: берите следующий свободный `WEB_PORT` и порт БД.

---

## 8. Ежедневная работа

| Действие | Команда |
|---|---|
| Включить проект | `docker compose up -d` |
| Выключить (данные БД сохраняются) | `docker compose stop` |
| Статус контейнеров проекта | `docker compose ps` |
| Логи PHP/Apache | `docker compose logs web --tail 30` |
| Логи БД | `docker compose logs db --tail 30` |
| Зайти в контейнер | `docker compose exec web bash` |
| Все контейнеры и порты | `docker ps -a --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'` |

Если проект остановлен, Caddy возвращает 502, это нормально.

---

## 9. Что запускать после изменений

| Что изменили | Команда |
|---|---|
| PHP-код, шаблоны, JS/CSS (папка примонтирована) | ничего, обновить страницу (Cmd+Shift+R) |
| `xdebug.ini` (примонтирован файлом) | `docker compose restart web` |
| `.env`, `docker-compose.yml` | `docker compose up -d` |
| `Dockerfile` (php или БД), файлы, копируемые в образ | `docker compose up -d --build` |
| `Caddyfile` (в папке docker-proxy) | `docker compose restart caddy` |
| Новый сайт | блок в Caddyfile, `restart caddy`, домен в DNS/hosts |

Важно:

- `docker compose up -d` **не перечитывает** смонтированный Caddyfile. Нужен именно `restart caddy`. После него проверьте: `docker compose logs caddy --tail 5`.
- Удаление образа ничего не даёт: Caddyfile в образ не входит.

---

## 10. База данных: тома и пароли

- Данные БД живут в **томе**. Удаление контейнера (в том числе в дашборде) том не удаляет.
- `MYSQL_ROOT_PASSWORD`, `MARIADB_ROOT_PASSWORD`, `MYSQL_BITRIX_*` и init-скрипты срабатывают **только при первом создании пустого тома**. Если том уже есть, MariaDB/MySQL пропускают их. Поменяли пароль в `.env`, а в БД он прежний: так и задумано.
- `docker compose down` данные сохраняет.
- `docker compose down -v` удаляет том вместе с базой (`-v` набирайте на английской раскладке). Начать с чистой базы:
  ```bash
  docker compose down -v
  docker compose up -d --build
  ```
- Данные MySQL и MariaDB в одном томе не смешивать: при смене движка используйте новое имя тома и импортируйте дамп заново.
- Тома других проектов затрагивать не нужно: `down -v` действует только на тома текущего compose-файла.

Резервная копия:

```bash
docker compose exec -T db mariadb-dump -uroot -p"root" labtest > labtest-backup.sql   # MariaDB
docker compose exec -T db mysqldump   -uroot -p"root" имя_базы > backup.sql           # MySQL
```

---

## 11. Подключение из IDE (Database Explorer)

| Параметр | Значение |
|---|---|
| Host | `127.0.0.1` |
| Port | из `ports:` проекта (cmdonline `33068`, labtest `33069`) |
| User / Password | `root` / из `.env` |
| Driver | MariaDB для labtest, MySQL для остальных |

- На каждый проект отдельный источник, чтобы не залить дамп не в ту базу.
- После подключения отметьте схему на вкладке **Schemas**, иначе будет `0 of N`.
- Импорт дампа лучше делать через терминал командой `docker compose exec -T db ...`. Диалог IDE «Restore with mysql» запускает клиент на вашем компьютере (`/opt/homebrew/bin/mysql`), а не подключение IDE, и с MariaDB бывает капризным.

---

## 12. Подводные камни, на которые мы наступили

| Симптом | Причина | Решение |
|---|---|---|
| `ambiguous site definition` в логе Caddy | адрес описан в Caddyfile дважды | найти дубликат: `grep -n "имя.loc" Caddyfile` |
| 502 на новом сайте | порт в Caddyfile не совпал с `WEB_PORT`, или Caddy не перезапущен, или контейнер не поднят | сверить порт, `restart caddy`, `docker compose ps` |
| `curl -I http://localhost:ПОРТ` отвечает, а домен нет | проблема в Caddy или DNS | см. разделы 3 и 4 |
| `mysqli_sql_exception: No such file or directory` | в коде хост `localhost` (unix-сокет) | поставить хост `db` |
| `Unknown database 'labtest'` | init-скрипт не отработал, том остался от прошлого запуска | `docker compose down -v`, затем `up -d --build` |
| `db` падает с кодом 126, в логе `Permission denied` на init-скрипте | MariaDB запускает init-скрипты от пользователя `mysql`, а у файла права `700` | в Dockerfile `COPY --chmod=755` и `chmod 755` |
| `no match for platform in manifest` | образ без arm64 (например `mysql:5.7`) на Apple Silicon | `mysql:8.x` или `mariadb:11.8` |
| healthcheck не проходит на MariaDB 11 | нет `mysqladmin` | использовать `mariadb-admin ping` |
| `Unknown collation: utf8mb4_0900_ai_ci` при импорте | дамп из MySQL 8 | `sed`-замена коллации (см. раздел 6) |
| картинка капчи/JSON сломаны, перед данными HTML-таблица | xdebug выводит PHP-ворнинги в тело ответа | исправить код или `error_reporting=E_ALL & ~E_DEPRECATED` и `html_errors=0` в `xdebug.ini` |
| `Deprecated: imagepolygon(): Using the $num_points parameter` (PHP 8.1+) | устаревший параметр | вызов `imagepolygon($image, $points, $color)` без числа точек |
| `Uninitialized string offset 0` (PHP 8) | обращение `$s[0]` к пустой строке | проверка `if ($s === '') return $s;` |
| `Path to executable is wrong` в IDE | в IDE указан путь, где нет клиента `mysql` | указать `/opt/homebrew/bin/mysql` или импортировать через терминал |
| команда `-v` не работает | набрано на русской раскладке (`м`) | английская раскладка |

---

## 13. Чек-лист: новая машина с нуля

1. Установить Docker (раздел 1), проверить `docker compose version`.
2. Склонировать проекты из git, положить `.env`, дампы и пользовательские файлы.
3. Создать `docker-proxy` с `docker-compose.yml` и `Caddyfile` (раздел 3), запустить `docker compose up -d`.
4. Настроить DNS: dnsmasq (раздел 4) или `/etc/hosts`.
5. Для каждого проекта:
   ```bash
   docker compose up -d --build
   docker compose ps
   ```
   затем создать базу (если её не создал init-скрипт) и импортировать дамп.
6. В коде сайтов хост БД: `db`.
7. Открыть `http://имя.loc` в браузере и проверить, что нет 502.

## 14. Чек-лист: новый сайт

1. Уникальные `WEB_PORT`, порт БД (`127.0.0.1:3306x:3306`) и имя тома.
2. Блок в Caddyfile на этот `WEB_PORT`, затем `docker compose restart caddy` в docker-proxy.
3. Домен в dnsmasq (подхватится автоматически) или в hosts.
4. `docker compose up -d --build`, создать базу, импортировать дамп.
5. В коде хост БД: `db`.
