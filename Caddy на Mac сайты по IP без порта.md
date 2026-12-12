# Caddy на Mac: открываем локальные сайты по IP без порта

Пошаговая инструкция для Mac с Docker Desktop. Сайты и базы остаются в Docker, а Caddy запускается прямо на Mac (как MAMP).

## Коротко: в чём была проблема

Сайт на Битриксе открывался только с портом (`http://192.168.0.103:8088`), а без порта соединение сбрасывалось (`Connection reset by peer`). Битрикс обрезает порт при запросе капчи, поэтому сайт нужен именно без порта.

Тест с обычным python-сервером на порту 80 показал: сам Mac принимает подключения на `192.168.0.103:80`. Значит, рвал соединение проброс порта в Docker Desktop. Конфиги Caddyfile и docker-compose при этом правильные, на Windows они работают без правок.

**Решение:** запустить Caddy на самом Mac, а не в контейнере. Контейнеры с сайтами остаются в Docker на своих портах.

## Что получится в итоге

```
Телефон / Mac  →  192.168.0.103:80  →  Caddy (на Mac)  →  127.0.0.1:8088  →  сайт в Docker
```

## Шаг 1. Остановить Caddy в Docker

Порт 80 может держать только один процесс, поэтому контейнер Caddy нужно остановить:

```bash
cd ~/путь/к/docker-proxy
docker compose stop caddy
```

Проверка: `sudo lsof -iTCP:80 -sTCP:LISTEN -n -P` не должна показывать `com.docke`.

## Шаг 2. Установить Caddy

```bash
brew install caddy
```

Проверка: `caddy version` выводит версию.

## Шаг 3. Создать Caddyfile

Файл лежит по стандартному пути brew: `/opt/homebrew/etc/Caddyfile` (на Intel Mac: `/usr/local/etc/Caddyfile`).

Главное отличие от старого файла: вместо `host.docker.internal` везде стоит `127.0.0.1`, потому что Caddy теперь работает на самом Mac.

```
http://cmd-online.loc, http://192.168.0.103 {
    reverse_proxy 127.0.0.1:8088
}

http://amplisens.loc {
    reverse_proxy 127.0.0.1:8089
}

http://kino.loc {
    reverse_proxy 127.0.0.1:8090
}

http://webinar.crie.loc {
    reverse_proxy 127.0.0.1:8091
}

http://crie.loc {
    reverse_proxy 127.0.0.1:8092
}

http://plus-centr.loc {
    reverse_proxy 127.0.0.1:8093
}

http://labtest.loc, http://*.labtest.loc {
    reverse_proxy 127.0.0.1:8094
}
```

> IP `http://192.168.0.103` может стоять только в одном блоке. Дубликат даёт ошибку `ambiguous site definition`.

## Шаг 4. Проверить файл и запустить

```bash
caddy validate --config /opt/homebrew/etc/Caddyfile
sudo brew services start caddy
```

`sudo` нужен, потому что порт 80 привилегированный. Запуск через `brew services` включает автозапуск, после перезагрузки Mac ничего делать не надо.

## Шаг 5. Проверить

На Mac:

```bash
curl -I http://192.168.0.103/
```

Ответ `200` или `301` значит, что всё работает. Потом откройте `http://192.168.0.103/` на телефоне в той же Wi-Fi сети. Капча теперь грузится, потому что порт в адресе не нужен.

## Повседневная работа

| Что нужно | Команда или действие |
| --- | --- |
| Применить правки Caddyfile | `sudo brew services restart caddy` |
| Проверить конфиг перед перезапуском | `caddy validate --config /opt/homebrew/etc/Caddyfile` |
| Остановить Caddy | `sudo brew services stop caddy` |
| Посмотреть статус | `sudo brew services list` |
| Кто держит порт 80 | `sudo lsof -iTCP:80 -sTCP:LISTEN -n -P` |

### Как открыть с телефона другой сайт

Телефон не знает домены `.loc`, поэтому он заходит по IP. Чтобы показать другой проект, перенесите `, http://192.168.0.103` в нужный блок и перезапустите Caddy:

```
http://cmd-online.loc {
    reverse_proxy 127.0.0.1:8088
}

http://amplisens.loc, http://192.168.0.103 {
    reverse_proxy 127.0.0.1:8089
}
```

### Как добавить новый сайт

1. Поднимите проект в Docker на свободном порту (`WEB_PORT` в `.env`).
2. Добавьте блок в Caddyfile с этим портом.
3. `sudo brew services restart caddy`.
4. Добавьте домен в `/etc/hosts` на Mac: `127.0.0.1 новый-сайт.loc`.

## Если что-то не работает

**Порт 80 занят.** Выполните `sudo lsof -iTCP:80 -sTCP:LISTEN -n -P`. Должен остаться один процесс `caddy`. Если там `com.docke`, контейнер Caddy в Docker ещё запущен: `docker compose stop caddy`.

**Caddy не стартует.** Запустите `caddy validate --config /opt/homebrew/etc/Caddyfile`. Ошибка покажет строку с проблемой. Частые причины: дубликат адреса или пропущенная скобка.

**502 Bad Gateway.** Caddy работает, но сайт на нужном порту не запущен. Проверьте `docker compose ps` в папке проекта и `curl -I http://localhost:ПОРТ`.

**Не открывается по IP.** Роутер мог выдать Mac другой адрес. Проверьте: `ipconfig getifaddr en0`. Если адрес изменился, поправьте его в Caddyfile. Чтобы это не повторялось, зарезервируйте адрес за Mac в настройках роутера.

**Битрикс редиректит на `.loc` или рвёт соединение по IP.** Битрикс отвечает только на свои домены. Подставьте ему домен в заголовке:

```
http://192.168.0.103 {
    reverse_proxy 127.0.0.1:8088 {
        header_up Host cmd-online.loc
    }
}
```

**Поддомены `*.labtest.loc` не открываются.** Файл `/etc/hosts` не поддерживает wildcard. Нужен dnsmasq: строка `address=/loc/127.0.0.1` в его конфиге и файл `/etc/resolver/loc` с содержимым `nameserver 127.0.0.1`.

## Важно помнить

- Не запускайте контейнер `caddy` из папки docker-proxy, пока работает Caddy на Mac. Оба хотят порт 80.
- Контейнеры сайтов и баз остаются в Docker и управляются как раньше: `docker compose up -d` в папке проекта.
- Если Docker Desktop когда-нибудь начнёт нормально отдавать порт 80 по LAN, можно вернуться на Caddy в контейнере: верните `host.docker.internal` в Caddyfile и остановите `brew services`.
