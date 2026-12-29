# Start_setup_OpenWrt 2.10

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
sh Start_setup_OpenWrt.sh --update           # скачать свежую версию скрипта
sh Start_setup_OpenWrt.sh --version          # версия
sh Start_setup_OpenWrt.sh --help             # справка
```

## Что умеет

- Определяет `opkg`/`apk` и версию прошивки, показывает их в шапке меню.
- **Профили установки** (`--profile base|dns|bypass|tv|home|all`) — готовые наборы
  пунктов для нового роутера, не нужно тыкать пункты вручную.
- **Флаги**: `--only`, `--skip`, `--dry-run` (план без изменений), `--yes`
  (без вопросов), `--no-preflight`, `--update` (обновить скрипт), `--version`.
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
  Zapret 2, `GooglevideoWS`, DNS-feed, QUIC-блок, Steer/WARP, Usteer — таблица OK/FAIL.

## Профили установки

| Профиль | Пункты | Назначение |
|---|---|---|
| `base` | 1-8 | только базовые пакеты |
| `dns` | 9 10 23 | DNS Proxy + конфиг + тест DNS |
| `bypass` | 11 13 14 20 | Zapret Manager, Zapret 2, WARP (steer), доработки Zapret 2 |
| `tv` | 1-8 11 13 14 20 22 24 | роутер/приставка: база, обход, WARP, usteer, диагностика |
| `home` | 1-8 9-20 22 24 | домашний роутер: всё, кроме блокировки RU GGC и теста DNS |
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
14. Steer: YouTube, WhatsApp и свой список доменов через WARP (AmneziaWG): Steer и подключение WARP ставятся из Zapret Manager, в Steer отмечаются сервисы `youtube` (встроенный список `svc_youtube.lst`: youtube.com, googlevideo.com, ytimg.com, ggpht.com, youtubei.googleapis.com, youtu.be и др.), `whatsapp` и `custom` (rutor.is, rutor.info, 2ip.io, googlevideo.com) — весь этот трафик идёт через WARP.
15. Internet Detector с русификатором.
16. Тема Koka Modern.
17. ZeroTier: демон + моя панель LuCI + мастер настройки (см. ниже).
18. Фикс APK в LuCI (25.12).
19. Отключение IPv6.
20. Доработки Zapret 2: повторно применить `GooglevideoWS` (YouTube/Shorts) и DNS-feed.
21. RU GGC: блокировать российские кэширующие узлы YouTube (см. раздел ниже) — находит хосты по DNS провайдера, проверяет IP (RU) через ip-api.com, пишет `/etc/ru-ggc.hosts` и подключает его в dnsmasq (`addnhosts`). Снять: `--ru-ggc-off`.
22. Usteer: роуминг Wi-Fi (802.11r/k/v) — пакет `usteer`, LuCI-приложение и русский перевод, служба включается и запускается.
23. Тест DNS: замерить резолверы (UDP/DoT/DoH/DoQ) и выбрать лучший — ставит `bind-dig` (`dig`), поднимает каждого кандидата через временный `dnsproxy`, проверяет задержку и подмену/недоступность ответов.
24. Диагностика: проверить интернет, DNS, DNS Proxy, YouTube, googlevideo, Zapret 2, `GooglevideoWS`, DNS-feed, QUIC-блок, Steer/WARP и Usteer — сводная таблица OK/FAIL.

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

## Блокировка российских кэшей YouTube (RU GGC, пункт 21)

Осенью 2026 российские кэширующие узлы Google (`*.googlevideo.com` внутри РФ) начали
отдавать видео очень медленно: ролики встают в 360p или не грузятся вовсе
(обсуждение: Flowseal/zapret-discord-youtube#18271). Решение из темы — заворачивать
такие хосты в `0.0.0.0`, чтобы плеер шёл на зарубежные узлы.

Пункт 21 делает это автоматически под твоего провайдера:
1. берёт DNS провайдера из WAN (`ubus call network.interface.wan status` → `dns-server`);
2. по 54 кластерам GGC (52 из темы + `sn-gvnuxaxjvh-2x1e`, `sn-gvnuxaxjvh-2x1l`, замеченные в запросах клиентов) разрешает `rr1-20---sn-*.googlevideo.com`
   и `r1-6---sn-*.googlevideo.com` через DNS провайдера (8 потоков, ~20-30 с);
3. проверяет все полученные IP через `http://ip-api.com/batch` и оставляет только `countryCode=RU`;
4. пишет `/etc/ru-ggc.hosts` (`0.0.0.0 <host>`) и подключает его в dnsmasq
   (`uci add_list dhcp.@dnsmasq[0].addnhosts=/etc/ru-ggc.hosts`, reload dnsmasq);
5. имена, уже прописанные в `/etc/hosts`, не дублирует.

Полностью «все» узлы найти нельзя: имена кластеров индивидуальны для провайдера/региона
и видны только из запросов клиента (DevTools → Network / HAR). Поэтому скрипт проверяет
кластеры из темы — обычно это покрывает основные узлы; свой список можно дополнить
в `RU_GGC_CLUSTERS`. Снять блокировку: `sh Start_setup_OpenWrt.sh --ru-ggc-off`.

Важно: если DNS клиентов перехватывает Steer с каналом на `googlevideo.com` (как в
нашей связке WARP), запросы идут в steer dnsd мимо dnsmasq — там блокировка не влияет,
но при WARP она и не нужна (трафик и так идёт через зарубежный выход).

Не блокируй все RU GGC подряд: если перекрыть все кластеры, которые предлагает YouTube
для твоего IP, плеер застревает на переборе `0.0.0.0` (проверено: 12 зависаний из 16
Shorts против 1–2 при блокировке только проблемных `2x1e/2x1l`). Список хостов лучше
держать точечно (проблемные кластеры) и обновлять через пункт 21.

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
