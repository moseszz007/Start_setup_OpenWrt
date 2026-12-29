# Start_setup_OpenWrt 2.12

Установщик пакетов и утилит для OpenWrt (24.10 / 25.12, `opkg` и `apk`).

## Запуск

```sh
sh <(wget -O - https://raw.githubusercontent.com/moseszz007/Start_setup_OpenWrt/refs/heads/main/Start_setup_OpenWrt.sh)
```

Быстрый старт на новом роутере одной строкой:

```sh
wget -O - https://raw.githubusercontent.com/moseszz007/Start_setup_OpenWrt/refs/heads/main/Start_setup_OpenWrt.sh | sh -s -- --profile home
```

Без интерактивного меню:

```sh
sh Start_setup_OpenWrt.sh --all              # установить всё
sh Start_setup_OpenWrt.sh --profile home     # профиль: base, dns, bypass, tv, home, all
sh Start_setup_OpenWrt.sh --list-profiles    # показать профили
sh Start_setup_OpenWrt.sh 1 4 9              # выбранные пункты
sh Start_setup_OpenWrt.sh 2-5                # диапазон пунктов
sh Start_setup_OpenWrt.sh --only 13,20       # только указанные пункты
sh Start_setup_OpenWrt.sh --skip 12,19       # все, кроме указанных
sh Start_setup_OpenWrt.sh --dry-run ...      # показать план и ничего не менять
sh Start_setup_OpenWrt.sh --yes ...          # без вопросов (значения по умолчанию)
sh Start_setup_OpenWrt.sh --no-preflight ... # без проверки окружения
sh Start_setup_OpenWrt.sh --only 13,20       # (без --all) фильтр по всему списку
sh Start_setup_OpenWrt.sh --profile-file f   # профили из своего файла (имя|пункты|описание)
sh Start_setup_OpenWrt.sh --verify --profile home # после установки прогнать диагностику
sh Start_setup_OpenWrt.sh --rollback         # откатить конфиги из последнего бэкапа
sh Start_setup_OpenWrt.sh --list-backups     # список бэкапов конфигов
sh Start_setup_OpenWrt.sh --update           # скачать свежую версию скрипта
sh Start_setup_OpenWrt.sh --version          # версия
sh Start_setup_OpenWrt.sh --help             # справка
```

## Что умеет

- Определяет `opkg`/`apk` и версию прошивки, показывает их в шапке меню.
- **Профили установки** (`--profile base|dns|bypass|tv|home|all`) — готовые наборы
  пунктов для нового роутера, не нужно тыкать пункты вручную.
- **Флаги**: `--only`, `--skip`, `--dry-run` (план без изменений), `--yes`
  (без вопросов), `--no-preflight`, `--verify` (диагностика после установки),
  `--profile-file`, `--rollback` / `--list-backups`, `--update`, `--version`.
  `--only`/`--skip` без выбора пунктов работают по всему списку; при запуске без
  аргументов и не-tty stdin скрипт не «висит» в меню, а подсказывает флаги.
- **Бэкапы конфигов**: перед работой сохраняет `/etc/config/{dnsproxy,zapret2,dhcp,firewall,network,zerotier,wireless}`,
  `/etc/steer/spec.json`, `custom.lst` и `/etc/hosts` в `/root/StartSetup_backups/`
  (держит последние 10), откат — `--rollback [каталог]`.
- **Lock-файл** `/var/lock/start-setup.lock`: второй одновременный запуск не стартует.
- **Проверка окружения** перед работой: версия OpenWrt/менеджер пакетов, интернет,
  время (NTP), свободная RAM и flash, конфликтующие `youtubeUnblock`.
- Помечает в меню уже установленные пакеты и компоненты (`[+]` / `[ ]`); пункты
  сгруппированы по разделам (DNS, обход блокировок и WARP, сеть/VPN, система,
  диагностика). Применённые компоненты записываются в `/etc/start-setup.state`.
- Принимает несколько пунктов сразу, диапазоны и запятые; номера сортируются
  по порядку (зависимости соблюдаются).
- Короткий итог в конце: что установилось, что упало; код возврата ≠ 0 при ошибках.
- В тихом режиме пишет логи установки в `/tmp/setup-install.log` и показывает
  последние строки только при ошибке.
- Сам ставит `wget`/`curl`/`ca-bundle`, если на роутере нет загрузчика.
- **Диагностика** (пункт 24 `check`): интернет, DNS, DNS Proxy, YouTube, googlevideo,
  Zapret 2, `GooglevideoWS`, DNS-feed, QUIC-блок, Steer/WARP (выход, режим, сервисы
  `youtube`/`whatsapp`/`custom`, Свой список, живые туннели AmneziaWG), Usteer — таблица OK/FAIL.

## Профили установки

| Профиль | Пункты | Назначение |
|---|---|---|
| `base` | 1-8 | только базовые пакеты |
| `dns` | 9 10 23 | DNS Proxy + конфиг + тест DNS |
| `bypass` | 11 13 14 21 | Zapret Manager, Zapret 2, WARP (steer), доработки Zapret 2 |
| `tv` | 1-8 11 13 14 21 22 24 | роутер/приставка: база, обход, WARP, usteer, диагностика |
| `home` | 1-8 9-21 22 24 | домашний роутер: всё, кроме теста DNS |
| `all` | 0 | установить всё |

Примеры: `--profile home`, `--profile tv --yes`, `--profile bypass --dry-run`.
Применённые компоненты пишутся в `/etc/start-setup.state` (используется для `[+]` в меню).

## Мои пакеты

Версии закреплены в скрипте: пакет качается напрямую по ссылке на релиз
(`.ipk` для opkg, `.apk` + ключ подписи для apk), без запроса к GitHub API.
API используется только если прямая ссылка не открылась.

- **luci-theme-koka** — [luci-theme-koka](https://github.com/moseszz007/luci-theme-koka):
  самостоятельная тема Koka Modern (свой движок, дашборд и иконки).
  `luci-theme-footstrap` не нужен и не устанавливается. Отдельный пункт меню
  и установка в режиме «Установить всё».
- **luci-app-dnsproxy** — [luci-app-dnsproxy](https://github.com/moseszz007/luci-app-dnsproxy):
  мой UI вместо сторонней сборки, вместе с демоном `dnsproxy` и готовым конфигом
  (dnsmasq переключается на `127.0.0.1#5353`).
- **luci-app-internet-detector** — [luci-app-internet-detector](https://github.com/moseszz007/luci-app-internet-detector):
  форк Internet Detector: тип подключения в экземпляре задаёт иконку, статусы
  интернета/VPN и Wi-Fi показываются на главном дашборде.
- **luci-app-zerotier** — [luci-app-zerotier](https://github.com/moseszz007/luci-app-zerotier):
  панель ZeroTier в LuCI (VPN → ZeroTier): статус узла, сети, пиры,
  join/leave, флаги сетей и кнопка доступа к веб-интерфейсу через ZeroTier.

## Пункты меню

1–8. Базовые пакеты: `nano`, `unzip`, `ttyd` + LuCI, файловый менеджер, русификация.
9. DNS Proxy — демон, мой UI и готовый конфиг (Яндекс RU + AliDNS DoQ + magicdns).
10. Только конфиг DNS Proxy.
11. Zapret Manager.
12. Rust (MTProto) из Zapret Manager + прозрачный режим.
13. Zapret 2 + Flowseal general (ALT4) + доработки YouTube/Shorts, DNS-feed.
14. Steer: YouTube, WhatsApp и свой список доменов через WARP (AmneziaWG): Steer и подключение WARP ставятся из Zapret Manager, в Steer отмечаются сервисы `youtube` (встроенный список `svc_youtube.lst`: youtube.com, googlevideo.com, ytimg.com, ggpht.com, youtubei.googleapis.com, youtu.be и др.), `whatsapp` и `custom` (rutor.is, rutor.info, 2ip.io, googlevideo.com + доп. домены из `/etc/start-setup.domains` и `SETUP_CUSTOM_DOMAINS`) — весь этот трафик идёт через WARP.
15. Steer: обновить каталог списков сервисов (ручной `catalog_refresh`).
16. Internet Detector с русификатором.
17. Тема Koka Modern.
18. ZeroTier: демон + моя панель LuCI + мастер настройки (см. ниже).
19. Фикс APK в LuCI (25.12).
20. Отключение IPv6.
21. Доработки Zapret 2: повторно применить `GooglevideoWS` (YouTube/Shorts) и DNS-feed.
22. Usteer: роуминг Wi-Fi (802.11r/k/v) — пакет `usteer`, LuCI-приложение и русский перевод, служба включается и запускается.
23. Тест DNS: замерить резолверы (UDP/DoT/DoH/DoQ) и выбрать лучший — ставит `bind-dig` (`dig`), поднимает каждого кандидата через временный `dnsproxy`, проверяет задержку и подмену/недоступность ответов; сохраняет результат в `/tmp/dnstest.last` (предыдущий — `/tmp/dnstest.prev`).
24. Диагностика: проверить интернет, DNS, DNS Proxy, YouTube, googlevideo, Zapret 2, `GooglevideoWS`, DNS-feed, QUIC-блок, Steer/WARP, сервисы Steer, живые туннели AmneziaWG и Usteer — сводная таблица OK/FAIL.

Пункт 14 выполняется и в режиме «Установить всё» (сразу после Zapret Manager):
Steer ставится из Zapret Manager, затем панель поднимает WARP через AmneziaWG
(регистрирует ключи, подбирает точку входа Cloudflare и создаёт туннели-
интерфейсы с обфускацией), включает выход WARP и направляет через него
встроенный сервис YouTube, WhatsApp и свой список доменов (custom: rutor.is,
rutor.info, 2ip.io, googlevideo.com). Свой список сохраняется в
`/etc/zm-steer/user/custom.lst` до выбора сервисов, затем в Steer отмечаются
сервисы `youtube`, `whatsapp` и `custom`.

Важно: в туннель (WARP или Proton-интерфейс, выбранный в Steer → Подключение)
нужно отправлять **весь YouTube**, а не только `googlevideo.com` — для этого и
включён сервис `youtube` (`svc_youtube.lst`). Если через туннель идёт только CDN,
а `youtube.com`/`youtubei.googleapis.com` — напрямую с российского IP, YouTube видит
RU-адрес и в ответе плеера выдаёт российские GGC-кластеры (`rr*---sn-gvnuxaxjvh-*`),
и трафик через зарубежный выход тянется к ним — медленно. С сервисом `youtube`
выдаются зарубежные кластеры: проверено на WARP (8.3 МиБ/с, 12 Shorts — 0 зависаний)
и на Proton CH (6.5 МиБ/с, 0 зависаний).

## Доработки DNS и Zapret 2

Пункт «DNS Proxy» (и «Только конфиг DNS Proxy») пишет облегчённый конфиг `dnsproxy`:

- РФ-домены (`ru`/`xn--p1ai`) → Яндекс `77.88.8.1/77.88.8.8`;
- остальное → **AliDNS DoQ** (`quic://dns.alidns.com:853`; DoH на этом провайдере
  зависает, поэтому не используется);
- домены сервисов (OpenAI, Claude, GitHub, X, Instagram, Spotify и др. из списка) →
  `dns.magicdns.ru` (нужны рабочие не-RU IP);
- bootstrap `223.5.5.5/223.6.6.6`, fallback Яндекс; старые `9.9.9.9`, `doh.sb`,
  `malw.link` убраны.

После применения Flowseal general (ALT4) скрипт донастраивает Zapret 2:

- `GooglevideoWS`: убирается `wssize_first_retry` (поддельный RST ломал первый коннект
  к CDN и давал таймауты/зависания Shorts) и добавляется `c.youtube.com` в hostlist
  (health-check Shorts `generate_204`);
- создаётся DNS-feed `/usr/share/nftables.d/ruleset-post/90-dns-intercept.nft`:
  DNS-ответы `udp sport 53` ловятся в `postrouting` (после NAT; steer dnsd отвечает
  с порта 5300, а NAT возвращает 53 только в postrouting) и отправляются в очередь
  nfqws2, чтобы `ipcache` знал имена хостов до первого TLS-коннекта;
- убирается устаревшая nft-цепочка `youtubeUnblock`, если она осталась.

## Тест DNS (пункт 23)

Лёгкий разовый замер резолверов: ставит `bind-dig` (если нет), затем для каждого
кандидата (Яндекс UDP/DoT, AliDNS UDP/DoH/DoQ, AdGuard DNS/Unfiltered DoT/DoH/DoQ,
Cloudflare, Google, Quad9, magicdns) поднимает временный `dnsproxy` на
`127.0.0.1:5399` и гоняет через `dig` набор доменов
(`ya.ru vk.com google.com youtube.com rutracker.org instagram.com openai.com`).
Печатает таблицу: сколько ответов получено, сколько подозрительных (NXDOMAIN,
приватные/нулевые IP) и таймаутов, средняя/мин/макс задержка, затем топ-6 по
средней задержке. Нагрузка — десятки DNS-запросов (~1 мин), демоном ничего не
висит; список доменов можно переопределить `DNST_DOMAINS="..."`.

## Бэкапы, откат и блокировка

- Перед каждым запуском (кроме `--dry-run`) конфиги сохраняются в
  `/root/StartSetup_backups/<дата>_run/backup.tar`: `/etc/config/{dnsproxy,zapret2,dhcp,firewall,network,zerotier,wireless}`,
  `/etc/steer/spec.json`, `/etc/zm-steer/user/custom.lst`, `/etc/zm-steer/services`, `/etc/hosts`.
  Хранятся последние 10 бэкапов.
- `--rollback [DIR]` — восстановить конфиги из указанного (или последнего) бэкапа и
  перезапустить dnsmasq/zapret2/firewall и применить спек Steer; `--list-backups` — список.
- Lock `/var/lock/start-setup.lock`: одновременный второй запуск завершается с ошибкой.
- Свои домены для «Своего списка» Steer: файл `/etc/start-setup.domains` (по одному
  домену в строке, `#` — комментарий) или переменная `SETUP_CUSTOM_DOMAINS="a.com b.com"`;
  они объединяются с базовым списком при установке пункта 14.
- Свои профили: `--profile-file /path/file` — файл в формате `имя|пункты|описание`
  (как встроенные), `--profile myname` ищет сначала в файле, потом во встроенных.

## Troubleshooting

- **YouTube залипает/не грузит:** `sh Start_setup_OpenWrt.sh --profile-file … ` не нужен —
  запусти пункт 24 (или `--only check`). Проверь `steer explain www.youtube.com` — должен
  показывать выход `zm_warp`/`ch`; если `direct` — не отмечен сервис `youtube` в Steer
  (пункт 14) или не выбран выход (LuCI → Steer → Подключение).
- **WARP не поднимается / нет интернета через туннель:** LuCI → Steer → Подключение →
  WARP → «Авто» (или `steer_action warp_mode auto`); проверь `awg show` — handshake.
- **DNS:** `--only dns-test` (пункт 23) — таблица резолверов и подмен; локальный DNS —
  `nslookup ya.ru`.
- **Что-то сломал после установки:** `--rollback` вернёт конфиги из последнего бэкапа.
- **Скрипт не стартует второй раз:** проверь `/var/lock/start-setup.lock` (PID внутри);
  если процесс мёртв — lock снимается автоматически при следующем запуске.

## Мастер ZeroTier (пункт 15)

Ставит демон `zerotier` из фида и `luci-app-zerotier` из GitHub Releases, затем
спрашивает:

1. **Network ID** — 16 hex-символов; если сеть уже есть в конфиге, предлагается
   она (Enter — оставить), пустой ввод — пропустить.
2. **Запускать при загрузке** (по умолчанию да) — выставляет
   `zerotier.global.enabled` и `init.d/zerotier enable`.
3. **Открыть LuCI через ZeroTier** (по умолчанию да) — создаёт правило
   фаервола `Allow-LuCI-ZeroTier` (TCP 80/443 на интерфейсе `zt*`) и применяет
   его, после чего печатает адрес вида `http://10.x.x.x/`.

Сеть пишется в актуальной схеме `zerotier >= 1.14` (`config network` +
`option id`), а не в устаревшую `openwrt_network/join` — именно из-за неё
старый мастер не подключал сеть. Отдельный netifd-интерфейс больше не
создаётся: ZeroTier поднимает `ztXXXXXXXX` сам, а адрес выдаёт контроллер
(скрипт ждёт его до 30 секунд).
