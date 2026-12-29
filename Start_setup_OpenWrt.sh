#!/bin/sh
# ============================================================
#  Start_setup_OpenWrt
#  Установщик пакетов и утилит для OpenWrt
#  https://github.com/moseszz007/Start_setup_OpenWrt
#
#  Использование:
#    sh Start_setup_OpenWrt.sh                # интерактивное меню
#    sh Start_setup_OpenWrt.sh 1 4 9          # сразу выбранные пункты
#    sh Start_setup_OpenWrt.sh 2-5            # диапазон пунктов
#    sh Start_setup_OpenWrt.sh --all          # установить всё
#    sh Start_setup_OpenWrt.sh --profile home # профиль установки
#    sh Start_setup_OpenWrt.sh --only 13,20   # только указанные пункты
#    sh Start_setup_OpenWrt.sh --dry-run ...  # показать план без выполнения
# ============================================================

APP_VER="2.12"

# ---------- Цвета (только в терминале) ----------
if [ -t 1 ]; then
    C_RED='\033[0;31m'
    C_GRN='\033[0;32m'
    C_YEL='\033[1;33m'
    C_BLU='\033[0;34m'
    C_CYN='\033[0;36m'
    C_DIM='\033[2m'
    C_BLD='\033[1m'
    C_RST='\033[0m'
else
    C_RED=''; C_GRN=''; C_YEL=''; C_BLU=''; C_CYN=''; C_DIM=''; C_BLD=''; C_RST=''
fi

# ---------- Единый вывод ----------
info() { printf '%b  ... %s%b\n' "$C_CYN" "$1" "$C_RST"; }
ok()   { printf '%b  [ok] %s%b\n' "$C_GRN" "$1" "$C_RST"; }
warn() { printf '%b  [!]  %s%b\n' "$C_YEL" "$1" "$C_RST"; }
err()  { printf '%b  [x]  %s%b\n' "$C_RED" "$1" "$C_RST"; }
step() { printf '\n%b>>> %s%b\n' "$C_BLD$C_BLU" "$1" "$C_RST"; }
line() { printf '%b%s%b\n' "$C_DIM" "------------------------------------------------------------" "$C_RST"; }

# ---------- Итоги ----------
SUM_OK=0
SUM_FAIL=0
SUM_LINES=""

# ---------- Флаги и состояние ----------
FORCE_YES="${FORCE_YES:-0}"
DRY_RUN="${DRY_RUN:-0}"
NO_PREFLIGHT="${NO_PREFLIGHT:-0}"
PREFLIGHT_DONE=0
STATE_FILE="${STATE_FILE:-/etc/start-setup.state}"
LOCK_DIR="${LOCK_DIR:-/var/lock/start-setup.lock}"
BK_ROOT="${BK_ROOT:-/root/StartSetup_backups}"
BK_KEEP="${BK_KEEP:-10}"
PROFILE_FILE="${PROFILE_FILE:-}"
ROLLBACK_DIR=""
VERIFY_AFTER=0

acquire_lock() {
    mkdir -p "${LOCK_DIR%/*}" 2>/dev/null
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo $$ > "$LOCK_DIR/pid"
        trap 'rm -rf "$LOCK_DIR" 2>/dev/null' EXIT INT TERM HUP
        return 0
    fi
    _lp="$(cat "$LOCK_DIR/pid" 2>/dev/null)"
    if [ -n "$_lp" ] && ! kill -0 "$_lp" 2>/dev/null; then
        rm -rf "$LOCK_DIR" 2>/dev/null
        if mkdir "$LOCK_DIR" 2>/dev/null; then
            echo $$ > "$LOCK_DIR/pid"
            trap 'rm -rf "$LOCK_DIR" 2>/dev/null' EXIT INT TERM HUP
            return 0
        fi
    fi
    err "Скрипт уже запущен (PID ${_lp:-?}) — дождитесь завершения"
    return 1
}

make_backup() {   # [tag]
    _tag="${1:-run}"
    mkdir -p "$BK_ROOT" 2>/dev/null || return 0
    _bd="$BK_ROOT/$(date '+%Y%m%d_%H%M%S')_$_tag"
    mkdir -p "$_bd" 2>/dev/null || return 0
    _rels=""
    for _f in etc/config/dnsproxy etc/config/zapret2 etc/config/dhcp etc/config/firewall \
              etc/config/network etc/config/zerotier etc/config/wireless \
              etc/steer/spec.json etc/zm-steer/user/custom.lst etc/zm-steer/services etc/hosts; do
        [ -f "/$_f" ] && _rels="$_rels $_f"
    done
    if [ -n "$_rels" ]; then
        # shellcheck disable=SC2086
        ( cd / && tar -cf "$_bd/backup.tar" $_rels ) 2>/dev/null || rmdir "$_bd" 2>/dev/null
    fi
    if [ -f "$_bd/backup.tar" ]; then
        printf '%s\n' "$_bd" > "$BK_ROOT/last"
        info "Бэкап конфигов: $_bd"
    fi
    _cnt=0
    for _d in $(ls -1dt "$BK_ROOT"/*/ 2>/dev/null); do
        _cnt=$((_cnt + 1))
        [ "$_cnt" -gt "$BK_KEEP" ] && rm -rf "$_d"
    done
    return 0
}

rollback_backup() {   # [dir]
    _bd="${1:-}"
    if [ -z "$_bd" ] && [ -f "$BK_ROOT/last" ]; then _bd="$(cat "$BK_ROOT/last" 2>/dev/null)"; fi
    if [ -z "$_bd" ] && [ -d "$BK_ROOT" ]; then _bd="$(ls -1dt "$BK_ROOT"/*/ 2>/dev/null | head -n 1)"; fi
    if [ -z "$_bd" ] || [ ! -f "$_bd/backup.tar" ]; then
        err "Бэкапов нет в $BK_ROOT"
        return 1
    fi
    step "Откат конфигов из $_bd"
    tar -xf "$_bd/backup.tar" -C / || { err "Не удалось распаковать $_bd/backup.tar"; return 1; }
    ok "Конфиги восстановлены из $_bd"
    [ -x /etc/init.d/dnsmasq ] && { /etc/init.d/dnsmasq reload >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1; }
    [ -x /etc/init.d/zapret2 ] && /etc/init.d/zapret2 restart >/dev/null 2>&1
    [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1
    if [ -x "$ZM_BACKEND" ]; then "$ZM_BACKEND" steer_action apply >/dev/null 2>&1 || true; fi
    ok "Службы перезапущены"
    add_result ok "Откат конфигов"
    return 0
}

state_has() {   # <key>
    [ -f "$STATE_FILE" ] && grep -q "^$1|" "$STATE_FILE" 2>/dev/null
}

state_set() {   # <key>
    [ "$DRY_RUN" = "1" ] && return 0
    mkdir -p "${STATE_FILE%/*}" 2>/dev/null
    grep -v "^$1|" "$STATE_FILE" > "$STATE_FILE.tmp" 2>/dev/null
    printf '%s|%s|%s\n' "$1" "$(date '+%F %T')" "v$APP_VER" >> "$STATE_FILE.tmp"
    mv -f "$STATE_FILE.tmp" "$STATE_FILE"
}

add_result() {
    if [ "$1" = "ok" ]; then
        SUM_OK=$((SUM_OK + 1))
        SUM_LINES="${SUM_LINES}\n ${C_GRN}[ok]${C_RST}  $2"
    else
        SUM_FAIL=$((SUM_FAIL + 1))
        SUM_LINES="${SUM_LINES}\n ${C_RED}[x]${C_RST}   $2"
    fi
}

# ---------- Пакетный менеджер ----------
if command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"; UPDATE_CMD="apk update"; INSTALL_CMD="apk add"; ALLOW_UNTRUSTED="--allow-untrusted"
elif command -v opkg >/dev/null 2>&1; then
    PKG_MGR="opkg"; UPDATE_CMD="opkg update"; INSTALL_CMD="opkg install"; ALLOW_UNTRUSTED=""
else
    printf '%bОшибка: ни opkg, ни apk не найдены%b\n' "$C_RED" "$C_RST"
    exit 1
fi

# ---------- Прошивка ----------
RELEASE="unknown"; ARCH="unknown"
if [ -f /etc/openwrt_release ]; then
    . /etc/openwrt_release
    [ -n "$DISTRIB_RELEASE" ] && RELEASE="$DISTRIB_RELEASE"
    [ -n "$DISTRIB_ARCH" ] && ARCH="$DISTRIB_ARCH"
fi

# ---------- Базовые пакеты ----------
PACKAGES="
nano|Текстовый редактор nano
unzip|Распаковка ZIP-архивов
ttyd|Веб-терминал
luci-app-ttyd|LuCI-приложение для ttyd
luci-i18n-ttyd-ru|Русский язык для ttyd
luci-app-filemanager|Файловый менеджер в LuCI
luci-i18n-filemanager-ru|Русский язык для файлового менеджера
luci-i18n-base-ru|Русский язык для LuCI
"

# ---------- Компоненты: key|описание|пакет для статуса ----------
FEATURES="
dnsproxy|DNS Proxy: мой UI + готовый конфиг|luci-app-dnsproxy
dnsproxy-config|Только применить готовый конфиг|
zapret|Zapret Manager: обход блокировок|
tg-rust|Rust (MTProto): установка из Zapret Manager + прозрачный режим|
zapret2|Zapret 2: установка из Zapret Manager + Flowseal general (ALT4)|zapret2|
steer|Steer: WARP (AmneziaWG) + WhatsApp и свой список|
steer-refresh|Steer: обновить каталог списков сервисов|
internet-detector|Детектор интернета + русификатор|luci-app-internet-detector
luci-theme-koka|Моя тема: скин и дашборд|luci-theme-koka
zerotier|VPN: ZeroTier + моя панель LuCI|luci-app-zerotier
fix-apk|Фикс установки локальных пакетов в LuCI|
ipv6-off|Полное отключение IPv6|
zapret2-tuning|Доработки Zapret 2: YouTube/Shorts, DNS-feed|zapret2|
usteer|Usteer: роуминг Wi-Fi (802.11r/k/v) + LuCI|usteer|
dns-test|Тест DNS: замерить резолверы и выбрать лучший|bind-dig|
check|Диагностика: DNS, YouTube, zapret2, WARP/steer|
"

BASE_COUNT=$(printf '%s\n' "$PACKAGES" | grep -c '|')
FEAT_COUNT=$(printf '%s\n' "$FEATURES" | grep -c '|')
FEAT_START=$((BASE_COUNT + 1))
MAX_NUM=$((BASE_COUNT + FEAT_COUNT))

# ---------- Профили установки: имя|пункты|описание ----------
PROFILES="
base|1-8|Только базовые пакеты
dns|9 10 23|DNS Proxy + конфиг + тест DNS
bypass|11 13 14 21|Zapret Manager, Zapret 2, WARP (steer), доработки Zapret 2
tv|1-8 11 13 14 21 22 24|Роутер/приставка: база, обход блокировок, WARP, usteer, диагностика
home|1-8 9-21 22 24|Домашний роутер: всё, кроме теста DNS
all|0|Установить всё (как пункт 0)
"

profile_selection() {   # <имя профиля>
    _ln=""
    if [ -n "$PROFILE_FILE" ] && [ -f "$PROFILE_FILE" ]; then
        _ln="$(grep -v '^[[:space:]]*#' "$PROFILE_FILE" 2>/dev/null | grep "^$1|" | head -n 1)"
    fi
    [ -n "$_ln" ] || _ln="$(printf '%s\n' "$PROFILES" | grep "^$1|" | head -n 1)"
    [ -n "$_ln" ] || return 1
    printf '%s' "$_ln" | cut -d'|' -f2
}

profile_list() {
    printf '%s\n' "$PROFILES" | while IFS='|' read -r _pn _sel _pd; do
        [ -z "$_pn" ] && continue
        printf '  %-8s %-42s %s\n' "$_pn" "$_sel" "$_pd"
    done
    if [ -n "$PROFILE_FILE" ] && [ -f "$PROFILE_FILE" ]; then
        printf '\n  Из файла %s:\n' "$PROFILE_FILE"
        grep -v '^[[:space:]]*#' "$PROFILE_FILE" 2>/dev/null | while IFS='|' read -r _pn _sel _pd; do
            [ -z "$_pn" ] && continue
            printf '  %-8s %-42s %s\n' "$_pn" "$_sel" "$_pd"
        done
    fi
}

# ---------- Проверка окружения перед работой ----------
preflight_check() {
    [ "$NO_PREFLIGHT" = "1" ] && return 0
    [ "$PREFLIGHT_DONE" = "1" ] && return 0
    PREFLIGHT_DONE=1
    step "Проверка окружения"
    ok "OpenWrt ${RELEASE} (${ARCH}), пакеты: ${PKG_MGR}"

    # интернет
    _pf_net=0
    if command -v curl >/dev/null 2>&1; then
        _c="$(curl -s -m 5 -o /dev/null -w '%{http_code}' http://connectivitycheck.gstatic.com/generate_204 2>/dev/null)"
        [ "$_c" = "204" ] || _c="$(curl -s -m 5 -o /dev/null -w '%{http_code}' https://ya.ru 2>/dev/null)"
        case "$_c" in 200|204|301|302) _pf_net=1 ;; esac
    fi
    if [ "$_pf_net" = "1" ]; then ok "Интернет есть"; else warn "Интернет не отвечает — установка пакетов может не сработать"; fi

    # время (без него ломаются TLS/DoH/DoT)
    _yr="$(date +%Y 2>/dev/null)"
    case "$_yr" in ''|*[!0-9]*) _yr=0 ;; esac
    if [ "$_yr" -ge 2024 ]; then
        ok "Время: $(date '+%F %T')"
    else
        warn "Время не синхронизировано ($(date 2>/dev/null)) — включите NTP, иначе TLS/DoH могут не работать"
    fi

    # память и место
    _mem="$(awk '/^MemAvailable:/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null)"
    if [ -n "$_mem" ]; then
        if [ "$_mem" -lt 40 ]; then warn "Мало свободной RAM: ${_mem} МБ"; else ok "Свободно RAM: ${_mem} МБ"; fi
    fi
    _free="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
    [ -n "$_free" ] || _free="$(df -k / 2>/dev/null | awk 'NR==2{print $4}')"
    case "$_free" in ''|*[!0-9]*) ;; *)
        if [ "$_free" -lt 4096 ]; then warn "Мало места на flash: $((_free / 1024)) МБ"; else ok "Свободно на flash: $((_free / 1024)) МБ"; fi ;;
    esac

    # конфликты
    if [ -f /usr/share/nftables.d/ruleset-post/537-youtubeUnblock.nft ] || \
       { [ -x /etc/init.d/youtubeUnblock ] && /etc/init.d/youtubeUnblock running 2>/dev/null; }; then
        info "Найден устаревший youtubeUnblock — пункт zapret2-tuning его уберёт"
    fi
    return 0
}

# ---------- Мои репозитории ----------
GH_USER="moseszz007"
DNSPROXY_REPO="$GH_USER/luci-app-dnsproxy"
DNSPROXY_PKG="luci-app-dnsproxy"
DNSPROXY_FALLBACK="2026.11.28-r4"
KOKA_REPO="$GH_USER/luci-theme-koka"
KOKA_PKG="luci-theme-koka"
KOKA_FALLBACK="2026.12.29-r281"
ZT_REPO="$GH_USER/luci-app-zerotier"
ZT_PKG="luci-app-zerotier"
ZT_FALLBACK="2026.11.28-r4"
IDET_REPO="$GH_USER/luci-app-internet-detector"
IDET_PKG="luci-app-internet-detector"
IDET_FALLBACK="2026.11.30-r11"

# Прямая ссылка на конкретный релиз — без GitHub API, без поиска "последнего"
release_url() {   # <repo> <pkg> <версия> <apk|ipk>
    if [ "$4" = "apk" ]; then
        printf 'https://github.com/%s/releases/download/v%s/%s-%s.apk' "$1" "$3" "$2" "$3"
    else
        printf 'https://github.com/%s/releases/download/v%s/%s_%s_all.ipk' "$1" "$3" "$2" "$3"
    fi
}

# ---------- Загрузчик ----------
DOWNLOADER=""
detect_downloader() {
    if command -v curl >/dev/null 2>&1; then DOWNLOADER="curl"
    elif command -v wget >/dev/null 2>&1; then DOWNLOADER="wget"
    elif command -v uclient-fetch >/dev/null 2>&1; then DOWNLOADER="uclient-fetch"
    else DOWNLOADER=""
    fi
}

ensure_downloader() {
    detect_downloader
    [ -n "$DOWNLOADER" ] && return 0
    info "Ставлю инструмент загрузки"
    $INSTALL_CMD ca-bundle >/dev/null 2>&1
    $INSTALL_CMD libustream-mbedtls >/dev/null 2>&1
    $INSTALL_CMD curl >/dev/null 2>&1 || $INSTALL_CMD wget-ssl >/dev/null 2>&1
    detect_downloader
    [ -n "$DOWNLOADER" ]
}

# Жёсткий лимит времени: если загрузчик завис, процесс убивается сам
run_limited() {   # <секунды> <команда...>
    _lim="$1"; shift
    "$@" < /dev/null &
    _pid=$!
    _n=0
    while kill -0 "$_pid" 2>/dev/null; do
        if [ "$_n" -ge "$_lim" ]; then
            kill -9 "$_pid" 2>/dev/null
            wait "$_pid" 2>/dev/null
            return 124
        fi
        sleep 1
        _n=$((_n + 1))
    done
    wait "$_pid" 2>/dev/null
}

# Пробует все загрузчики по очереди: на части прошивок uclient-fetch
# не умеет редиректы github.com, поэтому одного выбранного мало.
http_get() {
    _f="/tmp/setup-http.$$"
    _p="$_f.part"
    rm -f "$_f" "$_p"
    if command -v curl >/dev/null 2>&1; then
        run_limited 30 curl -fsSL --connect-timeout 8 --max-time 25 \
            -A "Start_setup_OpenWrt" -o "$_p" "$1" 2>/dev/null
        [ -s "$_p" ] && mv -f "$_p" "$_f"
    fi
    if [ ! -s "$_f" ] && command -v wget >/dev/null 2>&1; then
        run_limited 30 wget -q -T 25 -t 1 --header="User-Agent: Start_setup_OpenWrt" -O "$_p" "$1" 2>/dev/null
        [ -s "$_p" ] && mv -f "$_p" "$_f"
    fi
    if [ ! -s "$_f" ] && command -v uclient-fetch >/dev/null 2>&1; then
        run_limited 30 uclient-fetch -q -T 25 --header="User-Agent: Start_setup_OpenWrt" -O "$_p" "$1" 2>/dev/null
        [ -s "$_p" ] && mv -f "$_p" "$_f"
    fi
    if [ -s "$_f" ]; then
        cat "$_f"
        rm -f "$_f" "$_p"
        return 0
    fi
    rm -f "$_f" "$_p"
    return 1
}

fetch_file() {
    rm -f "$2"
    if command -v curl >/dev/null 2>&1; then
        run_limited 90 curl -fsSL --connect-timeout 10 --max-time 60 -o "$2" "$1" 2>/dev/null
        [ -s "$2" ] && { DOWNLOADER="curl"; return 0; }
    fi
    if command -v wget >/dev/null 2>&1; then
        run_limited 90 wget -q -T 60 -t 1 -O "$2" "$1" 2>/dev/null
        [ -s "$2" ] && { DOWNLOADER="wget"; return 0; }
    fi
    if command -v uclient-fetch >/dev/null 2>&1; then
        run_limited 90 uclient-fetch -q -T 60 -O "$2" "$1" 2>/dev/null
        [ -s "$2" ] && { DOWNLOADER="uclient-fetch"; return 0; }
    fi
    if [ "$DOWNLOADER" != "curl" ]; then
        info "Ставлю curl для загрузки"
        $INSTALL_CMD curl >>/tmp/setup-install.log 2>&1 && \
            run_limited 90 curl -fsSL --connect-timeout 10 --max-time 60 -o "$2" "$1" 2>/dev/null && \
            [ -s "$2" ] && { DOWNLOADER="curl"; return 0; }
    fi
    rm -f "$2"
    return 1
}

# github_asset <repo> <префикс имени> <ext> — ссылка на файл из последнего релиза
github_asset() {
    _json=$(http_get "https://api.github.com/repos/$1/releases/latest")
    [ -z "$_json" ] && return 1
    printf '%s' "$_json" | tr ',' '\n' | grep 'browser_download_url' \
        | grep -F "$2" | grep -F ".$3" | head -n 1 | cut -d'"' -f4
}

# ---------- Статус установленных пакетов ----------
INSTALLED=""
load_installed() {
    if [ "$PKG_MGR" = "apk" ]; then
        INSTALLED=$(apk info 2>/dev/null)
    else
        INSTALLED=$(opkg list-installed 2>/dev/null | awk '{print $1}')
    fi
}

is_installed() {
    [ -n "$INSTALLED" ] || return 1
    printf '%s\n' "$INSTALLED" | grep -qx "$1"
}

# ---------- Установка одного пакета ----------
install_pkg() {
    if is_installed "$1"; then
        ok "$1 уже установлен"
        add_result ok "$1"
        return 0
    fi
    info "Ставлю $1"
    if $INSTALL_CMD "$1" >/tmp/setup-install.log 2>&1; then
        ok "$1 установлен"
        add_result ok "$1"
        load_installed
    else
        err "Не удалось установить $1"
        tail -n 3 /tmp/setup-install.log 2>/dev/null | sed 's/^/       /'
        add_result fail "$1"
    fi
}

# ---------- Установка пакета с GitHub Releases ----------
install_github_pkg() {
    _repo="$1"; _pkg="$2"; _fb="$3"

    ensure_downloader || { err "Нет wget/curl"; add_result fail "$_pkg"; return 1; }

    if [ "$PKG_MGR" = "apk" ]; then _ext="apk"; else _ext="ipk"; fi
    _file="/tmp/$_pkg.$_ext"

    # 1) сразу качаем закреплённый релиз по прямой ссылке — API не нужен
    _url=$(release_url "$_repo" "$_pkg" "$_fb" "$_ext")
    info "Скачиваю $_pkg $_fb"
    if ! fetch_file "$_url" "$_file"; then
        # 2) не вышло — только тогда спрашиваем API (с жёстким лимитом времени)
        info "Прямая ссылка не открылась — ищу последний релиз $_pkg"
        _url=$(github_asset "$_repo" "$_pkg" "$_ext")
        [ -z "$_url" ] && _url=$(release_url "$_repo" "$_pkg" "$_fb" "$_ext")
        info "Скачиваю $(basename "$_url")"
        if ! fetch_file "$_url" "$_file"; then
            err "Ошибка скачивания $_pkg"
            rm -f "$_file"
            add_result fail "$_pkg"
            return 1
        fi
    fi

    # для apk нужен ключ подписи пакета
    if [ "$_ext" = "apk" ] && [ ! -s "/etc/apk/keys/$_pkg.rsa.pub" ]; then
        _key="https://github.com/$_repo/releases/download/v$_fb/$_pkg.rsa.pub"
        mkdir -p /etc/apk/keys
        fetch_file "$_key" "/etc/apk/keys/$_pkg.rsa.pub" >/dev/null 2>&1 || \
            warn "Ключ подписи не скачан"
    fi

    _done=0
    if [ "$PKG_MGR" = "apk" ]; then
        apk add $ALLOW_UNTRUSTED "$_file" >/tmp/setup-install.log 2>&1 && _done=1
    else
        opkg install "$_file" >/tmp/setup-install.log 2>&1 && _done=1
        if [ "$_done" = "0" ]; then
            opkg install --force-depends "$_file" >/tmp/setup-install.log 2>&1 && _done=1
        fi
    fi
    rm -f "$_file"

    if [ "$_done" = "1" ]; then
        ok "$_pkg установлен"
        add_result ok "$_pkg"
        return 0
    fi
    err "Не удалось установить $_pkg"
    tail -n 3 /tmp/setup-install.log 2>/dev/null | sed 's/^/       /'
    add_result fail "$_pkg"
    return 1
}

# ---------- Конфиг dnsproxy ----------
apply_dnsproxy_config() {
    info "Применяю конфигурацию dnsproxy"
    cat > /etc/config/dnsproxy << 'EOF'
config dnsproxy 'global'
	option ipv6_disabled '1'
	list listen_addr '127.0.0.1'
	list listen_port '5353'
	option refuse_any '1'
	option upstream_mode 'parallel'
	option enabled '1'

config dnsproxy 'bogus_nxdomain'

config dnsproxy 'cache'
	option cache_optimistic '1'
	option size '65536'
	option enabled '1'
	option min_ttl '60'
	option max_ttl '43200'

config dnsproxy 'dns64'
	option dns64_prefix '64:ff9b::'

config dnsproxy 'edns'

config dnsproxy 'hosts'
	option enabled '0'
	list hosts_files ''

config dnsproxy 'private_rdns'
	option enabled '0'
	list upstream '127.0.0.1:53'

# DNS: РФ-домены -> Яндекс; остальное -> AliDNS DoQ (DoH на этом провайдере зависает);
# домены сервисов из списка ниже -> magicdns (нужны рабочие не-RU IP).
# Старые 9.9.9.9/doh.sb/malw.link убраны.
config dnsproxy 'servers'
	list bootstrap '223.5.5.5'
	list bootstrap '223.6.6.6'
	list upstream '[/ru/xn--p1ai/]77.88.8.1'
	list upstream '[/ru/xn--p1ai/]77.88.8.8'
	list upstream '[/37signals.com/aave.com/access.broadcom.com/adobe.io/affinity.studio/ai.google.dev/aicode.googleapis.com/aida.googleapis.com/aisandbox-pa.googleapis.com/aistudio.google.com/aitestkitchen.withgoogle.com/alkalicore-pa.clients6.google.com/alkalimakersuite-pa.clients6.google.com/amd.com/analog.com/anthropic.com/antigravity-pa.googleapis.com/antigravity-unleash.goog/antigravity.google/antigravity.googleapis.com/api-sg-central.trae.ai/api.cdnlibs.org/api.fitbit.com/api.groq.com/api.home-connect.com/api.imgur.com/api.jetbrains.ai/api.radarr.video/api.trae.ai/api.workos.com/api16-normal-alisg.mchost.guru/api2.cursor.sh/api3.cursor.sh/api4.cursor.sh/api5.cursor.sh/apis.google.com/app.zerossl.com/appcatalyst.pa.googleapis.com/arduino.cc/arkoselabs.com/arrow.com/assistant-s3-pa.googleapis.com/astockcdn.net/atlassian.com/audacy.com/auth.xboxlive.com/authenticate.cursor.sh/authenticator.cursor.sh/autodesk.com/autodesk.net/avast.com/avast.ru/aybest.xyz/badoo.app/badoo.com/badoocdn.com/bard.google.com/basecamp.com/basecampapi.com/behance.net/bestbuy.com/bike-components.de/bike24.com/blogs.sap.com/brave.com/buf.build/build.nvidia.com/builds.parsec.app/bumble.com/buymeacoffee.com/camelai.com/canva-apps.com/canva.com/canva.dev/capcut.com/cdn.web-platform.io/cerebras.ai/cgtrader.com/chaos.com/chatgpt.com/chatgpt.site/chess.com/cici.com/ciscobinary.openh264.org/claude.ai/claude.com/claudemcpclient.com/claudeusercontent.com/clickup.com/cms-images.mmst.eu/codeium.com/community.sap.com/consent.trustarc.com/console.groq.com/console.neon.tech/controlplane.tailscale.com/copilot.microsoft.com/coreweave.com/corsair.com/crunchyroll.com/cummins.com/cursor-cdn.com/cursor.com/cursorvm.com/daily-cloudcode-pa.googleapis.com/datastudio.google.com/deepl.app/deepl.com/deepmind.com/deepmind.google/deezer.com/dell.com/dellcdn.com/deniko.xyz/designer.microsoft.com/designify.com/developer.nvidia.com/developerprofiles-pa.googleapis.com/digikey.com/digikeyassets.com/dl.teamviewer.com/dnsspeedtest.online/dola.com/download.teamviewer.com/download.todesktop.com/dr.miromind.ai/dtm8.dinamicagenerale.com/dyson.com/dyson.de/dyson.se/ecosia.org/ecs.office.com/edgeservices.bing.com/efsanetv.xyz/elevenlabs.io/elevenmusic.io/elevenreader.io/elgato.com/elmastvnet.xyz/eneba.com/enscape3d.com/etsy.com/eu.posthog.com/euro.com.pl/evike.com/eyyo.xyz/f00.esfr.pl/files-s2pb.pbsync.com/files.manuscdn.com/fitbit-pa.googleapis.com/fitbit.google.com/fitbitvestibuleshim-pa.googleapis.com/flow.google/flow.google.com/flowmusic.app/fmhy.net/formula1.com/framer.com/freakhosting.com/g2a.com/game8.co/game8.co.jp/game8.jp/gamestop.com/geller-pa.googleapis.com/gemini.google/gemini.google.com/geminiweb-pa.clients.google.com/geminiweb-pa.clients6.google.com/generativeai.google/generativelanguage.googleapis.com/genspark.ai/geolocation.onetrust.com/gql.twitch.tv/grok.com/grok.x.com/gssv-play-prod.xboxlive.com/guidedhacking.com/guilded.gg/hapi.hentaicdn.org/hume.ai/ikea.com/images.contentstack.io/img.modivo.cloud/inceptionlabs.ai/indeed.com/intel.com/intel.de/intel.se/iperf3serverlist.net/jetbrains.com/jetbrains.space/jules.google/jules.google.com/kaleido.ai/knowledge.broadcom.com/labs.google/labs.google.com/labstailwind.pa.googleapis.com/last.fm/lego.com/linear.app/linguee.com/lookerstudio.google.com/m3u.in/madmapper.com/make.com/makersuite.google.com/makita.ca/makita.cl/makita.co.nz/makita.com.au/makita.com.kh/makita.com.tw/makita.sk/makita.ua/makitalatinamerica.com/malwarebytes.com/manus.im/manybooks.net/marketplace.cursorapi.com/mediaexpert.pl/mediamarkt.pl/meta.ai/microcenter.com/microchip.com/minicircuits.com/miro.com/misterfpga.org/modivo.pl/mongodb.com/monica.im/mouser.com/myjetbrains.com/n8n.cloud/naukimg.com/naukri.com/ndi.tv/ndi.video/netapp.com/ngc.nvidia.com/notebook-pa.googleapis.com/notebook.google/notebook.google.com/notebooklm-pa.googleapis.com/notebooklm.google/notebooklm.google.com/notion.com/notion.so/o.pki.goog/oaistatic.com/oaiusercontent.com/octanorm.com/octanorm.expo.shop/old.yummyani.me/opal.google/opal.google.com/opal.withgoogle.com/openai.com/opencode.ai/openrouter.ai/oracle.com/padi.com/pandasecurity.com/panic.com/pcmag.com/people-pa.clients6.google.com/pi.ai/platform.parallel.ai/play.date/playground.google/powertoolsuk.co.uk/ppkas.com/pr0gramm.com/proactivebackend-pa.googleapis.com/profile.broadcom.com/promods.net/prowlarr.servarr.com/pump.fun/qoder.com/qualtrics.com/qwant.com/remove.bg/repo42.cursor.sh/res.cloudinary.com/reve.art/reve.com/rewards.bing.com/robinfrontend-pa.googleapis.com/romsgames.net/scdn.co/scribd.com/scribdassets.com/se.com/securitytrails.com/signaler-pa.clients6.google.com/singlekey-id.com/sketchup.com/slack-core.com/slack-edge.com/slack.com/slackb.com/spotify.com/spotify.dev/squareup.com/stitch.withgoogle.com/strava.com/superpharm.eu/superpharm.pl/support.broadcom.com/sydney.bing.com/tableau.com/ti.com/titlestorage.xboxlive.com/tokenharbor.ai/trae-api-sg.mchost.guru/tria.ge/trimble.com/trueachievements.com/truthsocial.com/tuta.com/uainvest.com.ua/ultimaker.com/unscreen.com/us-asia.gcpp.cursor.sh/us-eu.gcpp.cursor.sh/us-only.gcpp.cursor.sh/users.wix.com/usher.ttvnw.net/vipvera.com/w-x.co/waa-pa.clients6.google.com/wbagora.com/wbgames.com/weather.com/web.archive.org/webchannel-alkalimakersuite-pa.clients6.google.com/weborama.nl/whimsical.com/windguru.cz/windsurf.com/wise.com/ws.audioscrobbler.com/wund.com/wunderground.com/wxug.com/x.ai/xboxdesignlab.xbox.com/xerox.com/xiaomi.eu/yeggi.com/yupp.ai/zapier-deployment.com/zapier.com/]https://dns.magicdns.ru/dns-query'
	list upstream 'quic://dns.alidns.com:853'
	list fallback '77.88.8.8'
	list fallback '77.88.8.1'

config dnsproxy 'tls'
	option enabled '0'
	option https_port '8443'
	option tls_port '853'
	option quic_port '853'

config profile
	option label 'KOKA'
	option upstream_mode 'parallel'
	list bootstrap '223.5.5.5'
	list bootstrap '223.6.6.6'
	list fallback '77.88.8.8'
	list fallback '77.88.8.1'
	list upstream '[/ru/xn--p1ai/]77.88.8.1'
	list upstream '[/ru/xn--p1ai/]77.88.8.8'
	list upstream '[/37signals.com/aave.com/access.broadcom.com/adobe.io/affinity.studio/ai.google.dev/aicode.googleapis.com/aida.googleapis.com/aisandbox-pa.googleapis.com/aistudio.google.com/aitestkitchen.withgoogle.com/alkalicore-pa.clients6.google.com/alkalimakersuite-pa.clients6.google.com/amd.com/analog.com/anthropic.com/antigravity-pa.googleapis.com/antigravity-unleash.goog/antigravity.google/antigravity.googleapis.com/api-sg-central.trae.ai/api.cdnlibs.org/api.fitbit.com/api.groq.com/api.home-connect.com/api.imgur.com/api.jetbrains.ai/api.radarr.video/api.trae.ai/api.workos.com/api16-normal-alisg.mchost.guru/api2.cursor.sh/api3.cursor.sh/api4.cursor.sh/api5.cursor.sh/apis.google.com/app.zerossl.com/appcatalyst.pa.googleapis.com/arduino.cc/arkoselabs.com/arrow.com/assistant-s3-pa.googleapis.com/astockcdn.net/atlassian.com/audacy.com/auth.xboxlive.com/authenticate.cursor.sh/authenticator.cursor.sh/autodesk.com/autodesk.net/avast.com/avast.ru/aybest.xyz/badoo.app/badoo.com/badoocdn.com/bard.google.com/basecamp.com/basecampapi.com/behance.net/bestbuy.com/bike-components.de/bike24.com/blogs.sap.com/brave.com/buf.build/build.nvidia.com/builds.parsec.app/bumble.com/buymeacoffee.com/camelai.com/canva-apps.com/canva.com/canva.dev/capcut.com/cdn.web-platform.io/cerebras.ai/cgtrader.com/chaos.com/chatgpt.com/chatgpt.site/chess.com/cici.com/ciscobinary.openh264.org/claude.ai/claude.com/claudemcpclient.com/claudeusercontent.com/clickup.com/cms-images.mmst.eu/codeium.com/community.sap.com/consent.trustarc.com/console.groq.com/console.neon.tech/controlplane.tailscale.com/copilot.microsoft.com/coreweave.com/corsair.com/crunchyroll.com/cummins.com/cursor-cdn.com/cursor.com/cursorvm.com/daily-cloudcode-pa.googleapis.com/datastudio.google.com/deepl.app/deepl.com/deepmind.com/deepmind.google/deezer.com/dell.com/dellcdn.com/deniko.xyz/designer.microsoft.com/designify.com/developer.nvidia.com/developerprofiles-pa.googleapis.com/digikey.com/digikeyassets.com/dl.teamviewer.com/dnsspeedtest.online/dola.com/download.teamviewer.com/download.todesktop.com/dr.miromind.ai/dtm8.dinamicagenerale.com/dyson.com/dyson.de/dyson.se/ecosia.org/ecs.office.com/edgeservices.bing.com/efsanetv.xyz/elevenlabs.io/elevenmusic.io/elevenreader.io/elgato.com/elmastvnet.xyz/eneba.com/enscape3d.com/etsy.com/eu.posthog.com/euro.com.pl/evike.com/eyyo.xyz/f00.esfr.pl/files-s2pb.pbsync.com/files.manuscdn.com/fitbit-pa.googleapis.com/fitbit.google.com/fitbitvestibuleshim-pa.googleapis.com/flow.google/flow.google.com/flowmusic.app/fmhy.net/formula1.com/framer.com/freakhosting.com/g2a.com/game8.co/game8.co.jp/game8.jp/gamestop.com/geller-pa.googleapis.com/gemini.google/gemini.google.com/geminiweb-pa.clients.google.com/geminiweb-pa.clients6.google.com/generativeai.google/generativelanguage.googleapis.com/genspark.ai/geolocation.onetrust.com/gql.twitch.tv/grok.com/grok.x.com/gssv-play-prod.xboxlive.com/guidedhacking.com/guilded.gg/hapi.hentaicdn.org/hume.ai/ikea.com/images.contentstack.io/img.modivo.cloud/inceptionlabs.ai/indeed.com/intel.com/intel.de/intel.se/iperf3serverlist.net/jetbrains.com/jetbrains.space/jules.google/jules.google.com/kaleido.ai/knowledge.broadcom.com/labs.google/labs.google.com/labstailwind.pa.googleapis.com/last.fm/lego.com/linear.app/linguee.com/lookerstudio.google.com/m3u.in/madmapper.com/make.com/makersuite.google.com/makita.ca/makita.cl/makita.co.nz/makita.com.au/makita.com.kh/makita.com.tw/makita.sk/makita.ua/makitalatinamerica.com/malwarebytes.com/manus.im/manybooks.net/marketplace.cursorapi.com/mediaexpert.pl/mediamarkt.pl/meta.ai/microcenter.com/microchip.com/minicircuits.com/miro.com/misterfpga.org/modivo.pl/mongodb.com/monica.im/mouser.com/myjetbrains.com/n8n.cloud/naukimg.com/naukri.com/ndi.tv/ndi.video/netapp.com/ngc.nvidia.com/notebook-pa.googleapis.com/notebook.google/notebook.google.com/notebooklm-pa.googleapis.com/notebooklm.google/notebooklm.google.com/notion.com/notion.so/o.pki.goog/oaistatic.com/oaiusercontent.com/octanorm.com/octanorm.expo.shop/old.yummyani.me/opal.google/opal.google.com/opal.withgoogle.com/openai.com/opencode.ai/openrouter.ai/oracle.com/padi.com/pandasecurity.com/panic.com/pcmag.com/people-pa.clients6.google.com/pi.ai/platform.parallel.ai/play.date/playground.google/powertoolsuk.co.uk/ppkas.com/pr0gramm.com/proactivebackend-pa.googleapis.com/profile.broadcom.com/promods.net/prowlarr.servarr.com/pump.fun/qoder.com/qualtrics.com/qwant.com/remove.bg/repo42.cursor.sh/res.cloudinary.com/reve.art/reve.com/rewards.bing.com/robinfrontend-pa.googleapis.com/romsgames.net/scdn.co/scribd.com/scribdassets.com/se.com/securitytrails.com/signaler-pa.clients6.google.com/singlekey-id.com/sketchup.com/slack-core.com/slack-edge.com/slack.com/slackb.com/spotify.com/spotify.dev/squareup.com/stitch.withgoogle.com/strava.com/superpharm.eu/superpharm.pl/support.broadcom.com/sydney.bing.com/tableau.com/ti.com/titlestorage.xboxlive.com/tokenharbor.ai/trae-api-sg.mchost.guru/tria.ge/trimble.com/trueachievements.com/truthsocial.com/tuta.com/uainvest.com.ua/ultimaker.com/unscreen.com/us-asia.gcpp.cursor.sh/us-eu.gcpp.cursor.sh/us-only.gcpp.cursor.sh/users.wix.com/usher.ttvnw.net/vipvera.com/w-x.co/waa-pa.clients6.google.com/wbagora.com/wbgames.com/weather.com/web.archive.org/webchannel-alkalimakersuite-pa.clients6.google.com/weborama.nl/whimsical.com/windguru.cz/windsurf.com/wise.com/ws.audioscrobbler.com/wund.com/wunderground.com/wxug.com/x.ai/xboxdesignlab.xbox.com/xerox.com/xiaomi.eu/yeggi.com/yupp.ai/zapier-deployment.com/zapier.com/]https://dns.magicdns.ru/dns-query'
	list upstream 'quic://dns.alidns.com:853'
EOF
    uci set dhcp.@dnsmasq[0].noresolv='1'
    uci -q delete dhcp.@dnsmasq[0].server
    uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5353'
    uci commit dhcp

    if [ -x /etc/init.d/dnsproxy ]; then
        /etc/init.d/dnsproxy enable 2>/dev/null
        /etc/init.d/dnsproxy restart 2>/dev/null
    fi
    if [ -x /etc/init.d/dnsmasq ]; then
        /etc/init.d/dnsmasq restart 2>/dev/null
    fi

    ok "Конфиг dnsproxy применён (127.0.0.1:5353)"
    add_result ok "Конфиг dnsproxy"
}

install_dnsproxy() {
    step "DNS Proxy"
    install_pkg dnsproxy
    install_github_pkg "$DNSPROXY_REPO" "$DNSPROXY_PKG" "$DNSPROXY_FALLBACK"
    /etc/init.d/rpcd restart 2>/dev/null
    rm -rf /tmp/luci-indexcache* 2>/dev/null
    apply_dnsproxy_config
}

# Мой форк Zapret Manager (moseszz007/Zapret-Manager): установщик, зеркала и
# Koka-слой (LuCI-режим, оформление, карточки Zapret2, автофикс запуска Zapret2,
# сторож, возвращающий слой после самообновления панели).
ZM_FORK_REPO="moseszz007/Zapret-Manager"
ZM_FORK_BRANCH="main"

_zapret_fetch_installer() {   # <out>
    for _u in \
        "https://raw.githubusercontent.com/$ZM_FORK_REPO/$ZM_FORK_BRANCH/ZapretManager_LuCI.sh" \
        "https://cdn.jsdelivr.net/gh/$ZM_FORK_REPO@$ZM_FORK_BRANCH/ZapretManager_LuCI.sh" \
        "https://gh-proxy.org/https://raw.githubusercontent.com/$ZM_FORK_REPO/$ZM_FORK_BRANCH/ZapretManager_LuCI.sh" \
        "https://ghfast.top/https://raw.githubusercontent.com/$ZM_FORK_REPO/$ZM_FORK_BRANCH/ZapretManager_LuCI.sh"
    do
        fetch_file "$_u" "$1" || continue
        # Защита от заглушек провайдера/HTML-страниц «not found» с кодом 200.
        head -n 1 "$1" 2>/dev/null | grep -qx '#!/bin/sh' || continue
        grep -q '^# Version:' "$1" 2>/dev/null || continue
        grep -q 'ZM_INSTALLER_EOF' "$1" 2>/dev/null || continue
        sh -n "$1" 2>/dev/null || continue
        return 0
    done
    return 1
}

_zapret_koka_layer() {
    # koka/bootstrap.sh сам скачивает файлы слоя (с зеркалами) и применяет их.
    _kb=/tmp/koka-bootstrap.sh
    for _u in \
        "https://raw.githubusercontent.com/$ZM_FORK_REPO/$ZM_FORK_BRANCH/koka/bootstrap.sh" \
        "https://cdn.jsdelivr.net/gh/$ZM_FORK_REPO@$ZM_FORK_BRANCH/koka/bootstrap.sh" \
        "https://gh-proxy.org/https://raw.githubusercontent.com/$ZM_FORK_REPO/$ZM_FORK_BRANCH/koka/bootstrap.sh" \
        "https://ghfast.top/https://raw.githubusercontent.com/$ZM_FORK_REPO/$ZM_FORK_BRANCH/koka/bootstrap.sh"
    do
        rm -f "$_kb"
        fetch_file "$_u" "$_kb" || continue
        head -n 1 "$_kb" 2>/dev/null | grep -qx '#!/bin/sh' || continue
        sh -n "$_kb" 2>/dev/null || continue
        if sh "$_kb" >/tmp/koka-setup.log 2>&1; then
            rm -f "$_kb"
            return 0
        fi
    done
    rm -f "$_kb"
    # Запасной вариант: слой уже лежал на роутере с прошлой установки.
    [ -x /root/koka/install.sh ] && sh /root/koka/install.sh >/tmp/koka-setup.log 2>&1
}

install_zapret() {
    step "Zapret Manager"
    ensure_downloader || { err "Нет wget/curl"; add_result fail "Zapret Manager"; return 1; }
    _tmp=/tmp/zapret-install.sh
    _log=/tmp/zapret-install.log
    _rcfile=/tmp/zapret-install.rc
    info "Скачиваю установщик Zapret Manager (форк $ZM_FORK_REPO)"
    if ! _zapret_fetch_installer "$_tmp"; then
        rm -f "$_tmp"
        err "Не удалось скачать установщик Zapret Manager: GitHub и зеркала не ответили или вернули не скрипт"
        add_result fail "Zapret Manager"
        return 1
    fi
    info "Устанавливаю (лог: $_log)"
    rm -f "$_rcfile"
    ( sh "$_tmp" 2>&1; echo $? > "$_rcfile" ) | tee "$_log"
    _rc="$(cat "$_rcfile" 2>/dev/null)"; [ -n "$_rc" ] || _rc=1
    rm -f "$_tmp" "$_rcfile"
    if [ "$_rc" != "0" ]; then
        err "Установщик Zapret Manager завершился с ошибкой (код $_rc, лог: $_log)"
        add_result fail "Zapret Manager"
        return 1
    fi
    # Всегда применяем Koka-слой из форка: установщик мог поставить базовую версию
    # или слой устарел (новые доработки: DoH/dnsproxy, профили, Zapret2, автозапуск и т.д.).
    info "Применяю Koka-слой из форка ($ZM_FORK_REPO): оформление, Zapret2, DoH (dnsproxy) и доработки"
    if _zapret_koka_layer; then
        ok "Koka-слой Zapret Manager применён"
    else
        warn "Панель установлена, но Koka-слой не применился — лог: /tmp/koka-setup.log"
    fi
    ok "Zapret Manager установлен"
    add_result ok "Zapret Manager"
}

# ---------- Steer + WARP (AmneziaWG) через Zapret Manager ----------
# Steer ставится из Zapret Manager, WARP (Cloudflare через AmneziaWG: три
# туннеля-интерфейса с обфускацией) панель поднимает сама: регистрирует ключи,
# подбирает точку входа и включает выход. Через WARP идут встроенный сервис
# YouTube (svc_youtube.lst: youtube.com, googlevideo.com, ytimg.com, ggpht.com,
# youtubei.googleapis.com и т.д.), WhatsApp и свой список (custom: rutor.is,
# rutor.info, 2ip.io, googlevideo.com).
ZM_BACKEND="${ZM_BACKEND:-/opt/zapret-manager-luci/backend.sh}"
ZM_STEER_SEL="${ZM_STEER_SEL:-/etc/zm-steer/services}"
ZM_JOB_DIR="${ZM_JOB_DIR:-/tmp/zapret-manager-luci}"
ZM_STEER_SERVICES="youtube,whatsapp,custom"
ZM_STEER_CUSTOM_FILE="${ZM_STEER_CUSTOM_FILE:-/etc/zm-steer/user/custom.lst}"
ZM_CUSTOM_DOMAINS="rutor.is
rutor.info
2ip.io
googlevideo.com"

_zm_steer_job_running() {   # <job>
    _zp="$(cat "$ZM_JOB_DIR/$1.pid" 2>/dev/null)"
    [ -n "$_zp" ] && kill -0 "$_zp" 2>/dev/null || return 1
    ! grep -q '^__DONE__' "$ZM_JOB_DIR/$1.log" 2>/dev/null
}

_zm_steer_job_ready() {   # <job> — дождаться прошлой операции, чтобы новая не приклеилась к старой
    _zw=0
    while _zm_steer_job_running "$1"; do
        [ "$_zw" = 0 ] && info "Жду завершения прошлой операции Zapret Manager ($1)…"
        [ "$_zw" -ge 90 ] && { warn "Прошлая операция Zapret Manager ($1) всё ещё идёт"; return 1; }
        sleep 1; _zw=$((_zw + 1))
    done
    return 0
}

_zm_steer_job_wait() {   # <job> <timeout> — печатает новые строки журнала и возвращает код задачи
    _jw=0; _jseen=0
    _jlog="$ZM_JOB_DIR/$1.log"
    while [ "$_jw" -lt "$2" ]; do
        if [ -f "$_jlog" ]; then
            _jn="$(wc -l < "$_jlog" 2>/dev/null | tr -d ' ')"
            case "$_jn" in ''|*[!0-9]*) _jn=0 ;; esac
            if [ "$_jn" -gt "$_jseen" ]; then
                tail -n +"$((_jseen + 1))" "$_jlog" 2>/dev/null | tr -d '\r' | grep -v -E '^(__DONE__|Подождите)' | sed 's/^/     /'
                _jseen="$_jn"
            fi
            if grep -q '^__DONE__' "$_jlog" 2>/dev/null; then
                _jrc="$(grep '^__DONE__' "$_jlog" | tail -n 1 | awk '{ print $2 }')"
                [ -n "$_jrc" ] || _jrc=1
                return "$_jrc"
            fi
        fi
        if [ -f "$ZM_JOB_DIR/$1.pid" ] && ! _zm_steer_job_running "$1"; then
            sleep 1
            if grep -q '^__DONE__' "$_jlog" 2>/dev/null; then
                _jrc="$(grep '^__DONE__' "$_jlog" | tail -n 1 | awk '{ print $2 }')"
                [ -n "$_jrc" ] || _jrc=1
                return "$_jrc"
            fi
            warn "Задача Zapret Manager завершилась без отчёта — смотрите $_jlog"
            return 1
        fi
        sleep 1; _jw=$((_jw + 1))
    done
    warn "Задача Zapret Manager не завершилась за $2 с (журнал: $_jlog)"
    return 1
}

_zm_steer_call() {   # <steer_action> <job> <action> [mode] [timeout]
    local fn="$1" job="$2" action="$3" mode="${4:-}" tmo="${5:-600}" resp emsg
    _zm_steer_job_ready "$job" || return 1
    if [ -n "$mode" ]; then
        resp="$(printf '%s' "$mode" | "$ZM_BACKEND" "$fn" "$action" @stdin 2>&1)"
    else
        resp="$("$ZM_BACKEND" "$fn" "$action" 2>&1)"
    fi
    case "$resp" in
        *'"error"'*)
            emsg="$(printf '%s' "$resp" | sed -n 's/.*"error":"\([^"]*\)".*/\1/p')"
            [ -n "$emsg" ] || emsg="$resp"
            warn "Zapret Manager отклонил действие «$action»: $emsg"
            return 1 ;;
    esac
    case "$resp" in
        *'"started":true'*) ;;
        *'"ok":true'*) return 0 ;;
        *)
            warn "Zapret Manager: неожиданный ответ на «$action»: $resp"
            return 1 ;;
    esac
    _zm_steer_job_wait "$job" "$tmo"
}

install_steer_warp() {
    step "Steer + WARP (AmneziaWG): WhatsApp + свой список"
    if [ ! -x "$ZM_BACKEND" ]; then
        err "Zapret Manager не установлен ($ZM_BACKEND) — Steer ставится из него"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi

    # 1. Ядро Steer через Zapret Manager
    _sst="$("$ZM_BACKEND" steer_status 2>/dev/null)"
    if printf '%s' "$_sst" | grep -q '"installed":true'; then
        ok "Ядро Steer уже установлено"
    else
        info "Устанавливаю ядро Steer через Zapret Manager"
        if ! _zm_steer_call steer_action steer install latest 900; then
            err "Не удалось установить Steer (журнал: $ZM_JOB_DIR/steer.log)"
            add_result fail "Steer + WARP (AmneziaWG)"
            return 1
        fi
        _sst="$("$ZM_BACKEND" steer_status 2>/dev/null)"
        if ! printf '%s' "$_sst" | grep -q '"installed":true'; then
            err "Steer не установился (журнал: $ZM_JOB_DIR/steer.log)"
            add_result fail "Steer + WARP (AmneziaWG)"
            return 1
        fi
        ok "Ядро Steer установлено"
    fi

    # 2. Свой список доменов (custom): сохраняем до выбора сервисов, иначе
    #    панель не даст отметить custom (пустой список она не выбирает).
    # доп. домены: переменная SETUP_CUSTOM_DOMAINS и файл /etc/start-setup.domains
    _cdoms="$ZM_CUSTOM_DOMAINS"
    [ -n "$SETUP_CUSTOM_DOMAINS" ] && _cdoms="$_cdoms
$SETUP_CUSTOM_DOMAINS"
    if [ -f /etc/start-setup.domains ]; then
        _cdoms="$_cdoms
$(sed 's/#.*//' /etc/start-setup.domains 2>/dev/null | tr -d ' \t\r' | grep -v '^$')"
    fi
    _cdoms="$(printf '%s\n' "$_cdoms" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | grep -v '^$' | awk '!s[$0]++')"
    info "Сохраняю свой список доменов Steer: rutor.is, rutor.info, 2ip.io, googlevideo.com (плюс /etc/start-setup.domains и SETUP_CUSTOM_DOMAINS)"
    if ! _zm_steer_call steer_action steer list_set "custom|$_cdoms" 600; then
        err "Не удалось сохранить свой список доменов Steer (журнал: $ZM_JOB_DIR/steer.log)"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi

    # 3. Сервисы YouTube, WhatsApp и свой список (custom) в списке Steer (нужны до подключения WARP)
    info "Выбираю сервисы для Steer: YouTube + WhatsApp + свой список"
    if ! _zm_steer_call steer_action steer lists "$ZM_STEER_SERVICES" 600; then
        err "Не удалось применить выбор сервисов Steer (журнал: $ZM_JOB_DIR/steer.log)"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi
    if ! grep -qxF youtube "$ZM_STEER_SEL" 2>/dev/null; then
        err "В списке выбранных сервисов Steer нет: youtube"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi
    if ! grep -qxF whatsapp "$ZM_STEER_SEL" 2>/dev/null; then
        err "В списке выбранных сервисов Steer нет: whatsapp"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi
    if ! grep -qxF custom "$ZM_STEER_SEL" 2>/dev/null; then
        err "В списке выбранных сервисов Steer нет: custom"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi

    # 4. WARP через AmneziaWG: регистрация ключей, три туннеля-интерфейса и выход
    info "Подключаю WARP через AmneziaWG (регистрирую ключи и поднимаю туннели)"
    if ! _zm_steer_call steer_action steer warp_setup "" 900; then
        err "Не удалось подключить WARP через AmneziaWG (журнал: $ZM_JOB_DIR/steer.log)"
        add_result fail "Steer + WARP (AmneziaWG)"
        return 1
    fi

    # 5. Проверка: выход WARP активен, туннель поднят, Steer запущен, YouTube, WhatsApp и свой список выбраны
    _sst="$("$ZM_BACKEND" steer_status 2>/dev/null)"
    _ok_exit=0; _ok_warp=0; _ok_run=0; _ok_lists=0; _ok_yt=0; _ok_custom=0; _ok_dom=0
    printf '%s' "$_sst" | grep -q '"exit":"warp"' && _ok_exit=1
    printf '%s' "$_sst" | grep -q '"warp_on":true' && printf '%s' "$_sst" | grep -q '"warp_up":true' && _ok_warp=1
    printf '%s' "$_sst" | grep -q '"steer_running":true' && _ok_run=1
    grep -qxF whatsapp "$ZM_STEER_SEL" 2>/dev/null && _ok_lists=1
    grep -qxF youtube "$ZM_STEER_SEL" 2>/dev/null && _ok_yt=1
    grep -qxF custom "$ZM_STEER_SEL" 2>/dev/null && _ok_custom=1
    grep -qxF googlevideo.com "$ZM_STEER_CUSTOM_FILE" 2>/dev/null && _ok_dom=1

    if [ "$_ok_exit" = "1" ] && [ "$_ok_warp" = "1" ] && [ "$_ok_run" = "1" ] && [ "$_ok_lists" = "1" ] && [ "$_ok_yt" = "1" ] && [ "$_ok_custom" = "1" ] && [ "$_ok_dom" = "1" ]; then
        ok "Steer: YouTube, WhatsApp и свой список идут через WARP (AmneziaWG)"
        add_result ok "Steer + WARP (AmneziaWG)"
        return 0
    fi

    [ "$_ok_exit" != "1" ] && warn "Steer не подтвердил выход через WARP (проверьте вкладку Steer → Подключение)"
    [ "$_ok_warp" != "1" ] && warn "WARP (AmneziaWG) не подключён или туннель не поднят (Steer → Подключение → WARP)"
    [ "$_ok_run" != "1" ] && warn "Steer не запущен (проверьте вкладку Steer)"
    [ "$_ok_lists" != "1" ] && warn "В Steer не отмечен сервис whatsapp"
    [ "$_ok_yt" != "1" ] && warn "В Steer не отмечен сервис youtube"
    [ "$_ok_custom" != "1" ] && warn "В Steer не отмечен свой список (custom)"
    [ "$_ok_dom" != "1" ] && warn "Свой список Steer не содержит googlevideo.com"
    add_result fail "Steer + WARP (AmneziaWG)"
    return 1
}

# ---------- Обновление каталога списков Steer ----------
refresh_steer_lists() {
    step "Steer: обновление каталога списков"
    if [ ! -x "$ZM_BACKEND" ]; then
        err "Zapret Manager не установлен ($ZM_BACKEND)"
        add_result fail "Steer: списки"
        return 1
    fi
    if _zm_steer_call steer_action steer catalog_refresh "" 300; then
        ok "Каталог списков обновлён (обновление идёт в фоне)"
        add_result ok "Steer: списки"
        return 0
    fi
    err "Не удалось обновить каталог списков (журнал: $ZM_JOB_DIR/steer.log)"
    add_result fail "Steer: списки"
    return 1
}

# ---------- Rust (MTProto) из Zapret Manager + прозрачный режим ----------
install_tg_rust() {
    step "Rust (MTProto) + прозрачный режим"
    if [ ! -x "$ZM_BACKEND" ]; then
        err "Zapret Manager не установлен ($ZM_BACKEND) — Rust ставится из него"
        add_result fail "Rust (MTProto)"
        return 1
    fi
    info "Устанавливаю Rust (MTProto) через Zapret Manager"
    if ! _zm_steer_call tg_action tg_install_rust rust install "" 900; then
        err "Не удалось установить Rust (MTProto) (журнал: $ZM_JOB_DIR/tg_install_rust.log)"
        add_result fail "Rust (MTProto)"
        return 1
    fi
    ok "Rust (MTProto) установлен"
    _lan="$(uci -q get network.lan.device 2>/dev/null | awk '{print $1}')"
    [ -n "$_lan" ] || _lan="br-lan"
    _tx_args="--default-domains --cf-balance --cf-priority --cf-disable-tls --transparent"
    [ "$_lan" != "br-lan" ] && _tx_args="$_tx_args --transparent-interface $_lan"
    info "Включаю прозрачный режим Rust (интерфейс: $_lan)"
    if ! _zm_steer_call tg_action tg_args rust "args=$_tx_args" 120; then
        warn "Rust установлен, но прозрачный режим не включился — проверьте версию прокси, nft и iproute2"
        add_result fail "Rust (MTProto)"
        return 1
    fi
    ok "Rust (MTProto): прозрачный режим включён"
    add_result ok "Rust (MTProto)"
}

# ---------- Доработки Zapret 2 (YouTube/Shorts, DNS-feed) ----------
# 1) GooglevideoWS: убираем wssize_first_retry (поддельный RST убивал первый коннект к
#    CDN и health-check Shorts) и добавляем c.youtube.com (generate_204).
# 2) DNS-feed: DNS-ответы (udp/53) отдаём в nfqws2 (queue main qnum), чтобы ipcache
#    знал имена до первого TLS-коннекта.
# 3) Убираем устаревшую nft-цепочку youtubeUnblock, если она осталась.
apply_zapret2_tuning() {
    info "Применяю доработки Zapret 2 (YouTube WS, DNS-feed)"
    if uci -q get zapret2.GooglevideoWS >/dev/null 2>&1; then
        uci set zapret2.GooglevideoWS.enabled='1'
        uci set zapret2.GooglevideoWS.script="$(printf '%s\n' \
            '--name=GooglevideoWS --ipcache-hostname=1' \
            '--filter-tcp=443' \
            '--hostlist-domains=googlevideo.com,c.youtube.com' \
            '--payload=all' \
            '--lua-desync=wssize_fixer:wsize=1:scale=1' \
            '--payload=tls_client_hello' \
            '--lua-desync=multidisorder:pos=1,midsld-1:ip_id=seq:ip_id_conn')"
        uci commit zapret2
        ok "GooglevideoWS: wssize_first_retry убран, добавлен c.youtube.com"
    else
        warn "Секция zapret2.GooglevideoWS не найдена — правка YouTube WS пропущена"
    fi

    _qnum="$(uci -q get zapret2.main.qnum 2>/dev/null)"
    [ -n "$_qnum" ] || _qnum=300
    mkdir -p /usr/share/nftables.d/ruleset-post
    # ВАЖНО: steer перехватывает DNS клиентов через dnsd (:5300), а NAT возвращает
    # source port 53 только после srcnat. Поэтому ловим DNS-ответы в postrouting после NAT.
    cat > /usr/share/nftables.d/ruleset-post/90-dns-intercept.nft <<EOF
#!/usr/sbin/nft -f
add chain inet fw4 dns_feed_postrouting { type filter hook postrouting priority 101; policy accept; }
add rule inet fw4 dns_feed_postrouting udp sport 53 queue num $_qnum bypass
add chain inet fw4 dns_feed_input { type filter hook input priority mangle; policy accept; }
add rule inet fw4 dns_feed_input udp sport 53 queue num $_qnum bypass
EOF
    ok "DNS-feed для nfqws2 записан (postrouting, queue $_qnum)"

    if [ -f /usr/share/nftables.d/ruleset-post/537-youtubeUnblock.nft ]; then
        cp -f /usr/share/nftables.d/ruleset-post/537-youtubeUnblock.nft /root/537-youtubeUnblock.nft.bak 2>/dev/null
        rm -f /usr/share/nftables.d/ruleset-post/537-youtubeUnblock.nft
        ok "Убрана устаревшая nft-цепочка youtubeUnblock (бэкап в /root)"
    fi
    if [ -x /etc/init.d/youtubeUnblock ] && /etc/init.d/youtubeUnblock running 2>/dev/null; then
        /etc/init.d/youtubeUnblock stop >/dev/null 2>&1
        /etc/init.d/youtubeUnblock disable >/dev/null 2>&1
        ok "Служба youtubeUnblock остановлена"
    fi

    [ -x /etc/init.d/zapret2 ] && /etc/init.d/zapret2 restart >/dev/null 2>&1
    /etc/init.d/firewall restart >/dev/null 2>&1 || true
    sleep 2

    _tune_ok=0
    _gw_script="$(uci -q get zapret2.GooglevideoWS.script 2>/dev/null)"
    printf '%s' "$_gw_script" | grep -q 'wssize_fixer' && _tune_ok=$((_tune_ok + 1))
    printf '%s' "$_gw_script" | grep -q 'c.youtube.com' && _tune_ok=$((_tune_ok + 1))
    printf '%s' "$_gw_script" | grep -q 'wssize_first_retry' || _tune_ok=$((_tune_ok + 1))
    [ "$(ps w 2>/dev/null | grep -c '[n]fqws2')" -ge 1 ] && _tune_ok=$((_tune_ok + 1))
    nft list ruleset 2>/dev/null | grep -q 'dns_feed_postrouting' && _tune_ok=$((_tune_ok + 1))

    if [ "$_tune_ok" -ge 5 ]; then
        ok "Доработки Zapret 2 применены (YouTube WS, DNS-feed)"
        add_result ok "Zapret 2: доработки"
        return 0
    fi
    warn "Доработки Zapret 2 применены не полностью ($_tune_ok/5) — проверьте вручную"
    add_result fail "Zapret 2: доработки"
    return 1
}

# ---------- Zapret 2 из Zapret Manager + Flowseal general (ALT4) ----------
install_zapret2() {
    step "Zapret 2 + Flowseal general (ALT4)"
    if [ ! -x "$ZM_BACKEND" ]; then
        err "Zapret Manager не установлен ($ZM_BACKEND) — Zapret 2 ставится из него"
        add_result fail "Zapret 2"
        return 1
    fi
    info "Устанавливаю Zapret 2 через Zapret Manager (форк с доработками)"
    if ! _zm_steer_call zapret2_action install_zapret2 install "" 1800; then
        err "Не удалось установить Zapret 2 (журнал: $ZM_JOB_DIR/install_zapret2.log)"
        add_result fail "Zapret 2"
        return 1
    fi
    ok "Zapret 2 установлен"
    info "Выбираю стратегию Flowseal general (ALT4)"
    _fs2_out="$("$ZM_BACKEND" fs2_replace "general (ALT4).bat" "" "" "" "" "" "" "" 2>&1)" || true
    _fs2_ok=0
    case "$_fs2_out" in
        *'"started":true'*)
            if _zm_steer_job_wait fs2 900; then _fs2_ok=1; fi ;;
        *'"ok":true'*)
            _fs2_ok=1 ;;
        *'"error"'*)
            warn "Zapret Manager отклонил general (ALT4): $_fs2_out" ;;
        *)
            warn "Неожиданный ответ fs2_replace: $_fs2_out" ;;
    esac
    if [ "$_fs2_ok" = "1" ]; then
        ok "Стратегия Flowseal general (ALT4) применена"
        apply_zapret2_tuning
        add_result ok "Zapret 2"
    else
        warn "Zapret 2 установлен, но стратегию general (ALT4) применить не удалось — выберите её в панели Flowseal"
        add_result fail "Zapret 2"
        return 1
    fi
}

# Выбрать имя файла из JSON-листинга GitHub: <json> <вхождение> [исключить]
_pick_asset() {
    if [ -n "$3" ]; then
        printf '%s' "$1" | tr ',' '\n' | grep '"name"' | grep -F "$2" \
            | grep -v -F "$3" | head -n 1 | cut -d'"' -f4
    else
        printf '%s' "$1" | tr ',' '\n' | grep '"name"' | grep -F "$2" \
            | head -n 1 | cut -d'"' -f4
    fi
}

install_internet_detector() {
    step "Internet Detector"
    ensure_downloader || { err "Нет wget/curl"; add_result fail "Internet Detector"; return 1; }

    if [ "$PKG_MGR" = "apk" ]; then
        _branch="25.12"; _ext="apk"
    else
        _branch="24.10"; _ext="ipk"
    fi

    info "Смотрю последние сборки ($_branch)"
    _list=$(http_get "https://api.github.com/repos/gSpotx2f/packages-openwrt/contents/$_branch")
    _core=$(_pick_asset "$_list" "internet-detector" "luci-")
    _luci=$(_pick_asset "$_list" "luci-app-internet-detector")
    _ru=$(_pick_asset "$_list" "luci-i18n-internet-detector-ru")

    if [ -z "$_core" ]; then
        warn "Не нашёл файлы в API — беру версию 1.7.4-r2"
        if [ "$_ext" = "apk" ]; then
            _core="internet-detector-1.7.4-r2.apk"
            _luci="luci-app-internet-detector-1.7.4-r2.apk"
            _ru="luci-i18n-internet-detector-ru-1.7.4-r2.apk"
        else
            _core="internet-detector_1.7.4-r2_all.ipk"
            _luci="luci-app-internet-detector_1.7.4-r2_all.ipk"
            _ru="luci-i18n-internet-detector-ru_1.7.4-r2_all.ipk"
        fi
    fi

    _base="https://github.com/gSpotx2f/packages-openwrt/raw/master/$_branch"
    _fail=0
    for _f in "$_core" "$_luci" "$_ru"; do
        [ -z "$_f" ] && continue
        info "Ставлю $_f"
        if ! fetch_file "$_base/$_f" "/tmp/$_f"; then
            err "Не скачался $_f"
            _fail=1
            continue
        fi
        $INSTALL_CMD $ALLOW_UNTRUSTED "/tmp/$_f" >/tmp/setup-install.log 2>&1
        _rc=$?
        if [ "$_rc" != "0" ]; then
            # чаще всего это устаревшие списки пакетов — обновляю и повторяю
            warn "Не встал с первого раза — обновляю списки и повторяю"
            $UPDATE_CMD >/tmp/setup-update.log 2>&1
            $INSTALL_CMD $ALLOW_UNTRUSTED "/tmp/$_f" >/tmp/setup-install.log 2>&1
            _rc=$?
        fi
        if [ "$_rc" = "0" ]; then
            ok "$_f установлен"
        else
            err "Ошибка: $_f"
            tail -n 3 /tmp/setup-install.log 2>/dev/null | sed 's/^/       /'
            _fail=1
        fi
        rm -f "/tmp/$_f"
    done

    if [ -x /etc/init.d/internet-detector ]; then
        /etc/init.d/internet-detector enable 2>/dev/null
        /etc/init.d/internet-detector restart 2>/dev/null
    fi
    /etc/init.d/rpcd restart 2>/dev/null

    if [ "$_fail" = "0" ]; then
        # моя сборка LuCI-приложения (статусы и настройки на дашборде)
        # встаёт поверх фидовой как обновление того же пакета
        if install_github_pkg "$IDET_REPO" "$IDET_PKG" "$IDET_FALLBACK"; then
            ok "Internet Detector: моя сборка LuCI ($IDET_FALLBACK)"
        else
            warn "Моя сборка LuCI не встала — осталась фидовая"
        fi
        ok "Internet Detector установлен"
        add_result ok "Internet Detector"
    else
        add_result fail "Internet Detector"
    fi
}

install_koka_theme() {
    step "Тема Koka Modern"
    install_github_pkg "$KOKA_REPO" "$KOKA_PKG" "$KOKA_FALLBACK" || return 1

    # Пакет сам регистрирует и включает тему; подстрахуемся, если LuCI не обновился
    if uci -q get luci.main >/dev/null 2>&1; then
        uci -q get luci.themes.Koka >/dev/null 2>&1 || \
            uci set luci.themes.Koka='/luci-static/koka'
        uci set luci.main.mediaurlbase='/luci-static/koka'
        uci commit luci
    fi
    /etc/init.d/rpcd restart 2>/dev/null
    rm -rf /tmp/luci-indexcache* 2>/dev/null

    ok "Тема Koka установлена и включена — обнови страницу LuCI (F5)"
}

# ---- ZeroTier: мастер настройки ----
# Вопрос вида "да/нет"; Enter = да
zt_ask() {   # <вопрос>
    [ "$FORCE_YES" = "1" ] && return 0
    printf '%b%s [Y/n]:%b ' "$C_CYN" "$1" "$C_RST"
    read -r _a
    case "${_a:-y}" in
        y|Y|yes|д|Д|да) return 0 ;;
        *) return 1 ;;
    esac
}

ask_zerotier_id() {
    [ -n "$ZEROTIER_NET_ID" ] && return 0

    # если сеть уже настроена — предлагаем её же по Enter
    _def=$(uci -q show zerotier 2>/dev/null \
        | sed -n "s/^zerotier\.[^.]*\.id='\([0-9a-fA-F]\{16\}\)'$/\1/p" | head -n 1)

    # неинтерактивный режим: берём существующую сеть или пропускаем
    if [ "$FORCE_YES" = "1" ]; then
        ZEROTIER_NET_ID="$_def"
        return 0
    fi

    echo ""
    if [ -n "$_def" ]; then
        printf '%bNetwork ID ZeroTier [%s]:%b ' "$C_CYN" "$_def" "$C_RST"
    else
        printf '%bNetwork ID ZeroTier (16 hex, Enter — пропустить):%b ' "$C_CYN" "$C_RST"
    fi
    read -r _in
    [ -z "$_in" ] && _in="$_def"

    if [ -z "$_in" ]; then
        ZEROTIER_NET_ID=""
        return 0
    fi

    if [ ${#_in} -ne 16 ]; then
        warn "Network ID — это ровно 16 hex-символов, пропускаю"
        ZEROTIER_NET_ID=""
        return 0
    fi

    case "$_in" in
        *[!0-9a-fA-F]*) warn "Network ID может содержать только 0-9 и a-f, пропускаю"
                        ZEROTIER_NET_ID=""; return 0 ;;
    esac

    ZEROTIER_NET_ID=$(printf '%s' "$_in" | tr 'A-F' 'a-f')
}

# Раздел global обязателен: без него init-скрипт zerotier не запускается
zt_ensure_global() {
    uci -q get zerotier.global >/dev/null 2>&1 || {
        uci set zerotier.global=zerotier
        uci set zerotier.global.enabled='0'
    }
}

# Сеть в /etc/config/zerotier (схема zerotier >= 1.14: config network + option id)
zt_add_network() {   # <nwid>
    _nwid="$1"

    if uci -q show zerotier 2>/dev/null | grep -q "\.id='$_nwid'"; then
        ok "Сеть $_nwid уже в конфиге"
        return 0
    fi

    _sid=$(uci add zerotier network)
    if [ -z "$_sid" ]; then
        err "Не удалось добавить сеть в /etc/config/zerotier"
        return 1
    fi

    uci set "zerotier.$_sid.id=$_nwid"
    uci set "zerotier.$_sid.allow_managed=1"
    uci set "zerotier.$_sid.allow_global=0"
    uci set "zerotier.$_sid.allow_default=0"
    uci set "zerotier.$_sid.allow_dns=0"
    ok "Сеть $_nwid добавлена"
}

# Доступ к LuCI через ZeroTier: в nft шаблон интерфейса — «zt*», не «zt+»
zt_open_luci() {
    uci set firewall.luci_zerotier=rule
    uci set firewall.luci_zerotier.name='Allow-LuCI-ZeroTier'
    uci set firewall.luci_zerotier.src='*'
    uci set firewall.luci_zerotier.device='zt*'
    uci set firewall.luci_zerotier.proto='tcp'
    uci set firewall.luci_zerotier.dest_port='80 443'
    uci set firewall.luci_zerotier.target='ACCEPT'
    uci commit firewall || return 1
    /etc/init.d/firewall reload >/dev/null 2>&1
    return 0
}

# Ждём адрес на zt-интерфейсе: после перезапуска демона контроллер
# выдаёт IP не мгновенно, обычно 15-25 секунд
zt_wait_ip() {
    _n=0
    while [ "$_n" -lt 30 ]; do
        _ip=$(ip -4 -o addr show 2>/dev/null \
            | awk '$2 ~ /^zt/ { sub(/\/.*/, "", $4); print $4; exit }')
        if [ -n "$_ip" ]; then
            printf '%s' "$_ip"
            return 0
        fi
        sleep 1
        _n=$((_n + 1))
    done
    return 1
}

install_zerotier() {
    step "ZeroTier"

    # 1. демон из штатного фида
    install_pkg zerotier
    load_installed
    if ! is_installed zerotier; then
        err "ZeroTier не установлен — проверь интернет и списки пакетов"
        add_result fail "ZeroTier"
        return 1
    fi

    # 2. моя панель LuCI из GitHub Releases (VPN → ZeroTier)
    install_github_pkg "$ZT_REPO" "$ZT_PKG" "$ZT_FALLBACK" || \
        warn "Панель не установилась — демон настрою и без неё"

    # 3. мастер
    ask_zerotier_id

    _boot=0
    zt_ask "Запускать ZeroTier при загрузке?" && _boot=1

    _web=0
    zt_ask "Открыть LuCI через ZeroTier (TCP 80/443 на zt*)?" && _web=1

    zt_ensure_global
    if [ "$_boot" = "1" ]; then
        uci set zerotier.global.enabled='1'
    else
        uci set zerotier.global.enabled='0'
    fi

    if [ -n "$ZEROTIER_NET_ID" ]; then
        zt_add_network "$ZEROTIER_NET_ID"
    else
        warn "Network ID не введён — сеть не добавляю"
    fi
    uci commit zerotier

    # старый мастер делал netifd-интерфейс с жёстким именем ztXXXX;
    # он ломается при смене сети, поэтому убираем, если устройства нет
    _legacy_dev=$(uci -q get network.zerotier.device)
    if [ -n "$_legacy_dev" ] && ! ip link show "$_legacy_dev" >/dev/null 2>&1; then
        uci -q delete network.zerotier
        uci commit network
        info "Убрал устаревший интерфейс network.zerotier ($_legacy_dev)"
    fi

    if [ -x /etc/init.d/zerotier ]; then
        if [ "$_boot" = "1" ]; then
            /etc/init.d/zerotier enable >/dev/null 2>&1
        else
            /etc/init.d/zerotier disable >/dev/null 2>&1
        fi
        /etc/init.d/zerotier restart >/dev/null 2>&1
    fi

    info "Жду адрес в ZeroTier (до 30 с)"
    ZT_IP=$(zt_wait_ip)
    if [ -n "$ZT_IP" ]; then
        ok "ZeroTier поднялся, адрес: $ZT_IP"
    else
        warn "Адрес не появился за 30 с — проверь статус в панели VPN → ZeroTier"
    fi

    if [ "$_web" = "1" ]; then
        if zt_open_luci; then
            ok "LuCI открыт через ZeroTier (TCP 80/443 на zt*)"
        else
            err "Не удалось применить правило фаервола"
        fi
    fi

    /etc/init.d/rpcd restart >/dev/null 2>&1
    rm -rf /tmp/luci-indexcache* 2>/dev/null

    if [ -n "$ZT_IP" ] && [ "$_web" = "1" ]; then
        info "Веб-панель из ZeroTier: http://$ZT_IP/"
    elif [ -n "$ZT_IP" ]; then
        info "Адрес роутера в ZeroTier: $ZT_IP"
    fi
    info "Панель управления: LuCI → VPN → ZeroTier"
    info "Авторизуй узел в сети: https://my.zerotier.com"

    add_result ok "ZeroTier"
}

fix_apk_luci() {
    step "Фикс APK в LuCI"
    if [ -f /usr/libexec/package-manager-call ]; then
        sed -i 's/action="add"/action="add --allow-untrusted"/g' /usr/libexec/package-manager-call
        ok "Фикс применён — локальные пакеты ставятся из LuCI"
        add_result ok "Фикс APK в LuCI"
    else
        warn "Файл не найден — похоже, это не OpenWrt 25.12"
        add_result fail "Фикс APK в LuCI"
    fi
}

disable_ipv6() {
    step "Отключение IPv6"
    uci set network.lan.ipv6='0'
    uci set network.wan.ipv6='0'
    uci set network.lan.delegate='0'
    uci -q delete dhcp.lan.dhcpv6
    uci -q delete dhcp.lan.ra
    uci -q delete dhcp.lan.ra_slaac
    uci -q delete network.globals.ula_prefix
    uci set dhcp.@dnsmasq[0].filter_aaaa='1'
    uci commit

    if [ -x /etc/init.d/odhcpd ]; then
        /etc/init.d/odhcpd disable 2>/dev/null
        /etc/init.d/odhcpd stop 2>/dev/null
    fi
    /etc/init.d/network restart >/dev/null 2>&1
    /etc/init.d/dnsmasq restart >/dev/null 2>&1

    ok "IPv6 отключён"
    add_result ok "Отключение IPv6"
}

# ---------- Usteer (роуминг Wi-Fi) ----------
install_usteer() {
    step "Usteer (роуминг Wi-Fi 802.11r/k/v)"
    install_pkg usteer
    if [ ! -x /sbin/usteerd ] && [ ! -x /etc/init.d/usteer ]; then
        err "Пакет usteer не установлен"
        add_result fail "Usteer"
        return 1
    fi

    info "Ставлю LuCI-приложение usteer"
    $INSTALL_CMD luci-app-usteer >>/tmp/setup-install.log 2>&1 || warn "luci-app-usteer не установился"
    $INSTALL_CMD luci-i18n-usteer-ru >>/tmp/setup-install.log 2>&1 || true

    [ -f /etc/config/usteer ] || warn "Нет /etc/config/usteer — конфиг по умолчанию не создан"

    if [ -x /etc/init.d/usteer ]; then
        /etc/init.d/usteer enable >/dev/null 2>&1
        /etc/init.d/usteer restart >/dev/null 2>&1
        sleep 1
    fi
    rm -rf /tmp/luci-indexcache* 2>/dev/null

    if [ -x /etc/init.d/usteer ] && /etc/init.d/usteer running >/dev/null 2>&1; then
        ok "Usteer запущен (LuCI → Сеть → Usteer)"
        add_result ok "Usteer"
    else
        warn "Usteer установлен, но служба не запущена — проверьте Wi-Fi/hostapd и настройки в LuCI"
        add_result fail "Usteer"
        return 1
    fi
}

# ---------- Тест DNS-резолверов ----------
# Лёгкий разовый тест: каждый кандидат поднимается временным dnsproxy на
# 127.0.0.1:5399, запросы идут через dig (пакет bind-dig). Нагрузка — десятки
# DNS-запросов, демоном ничего не висит.
_DT_CANDIDATES="
Яндекс UDP|77.88.8.8
Яндекс DoT|tls://common.dot.dns.yandex.net
AliDNS UDP|223.5.5.5
AliDNS DoH|https://dns.alidns.com/dns-query
AliDNS DoQ|quic://dns.alidns.com:853
AdGuard DNS DoT|tls://dns.adguard-dns.com
AdGuard DNS DoH|https://dns.adguard-dns.com/dns-query
AdGuard DNS DoQ|quic://dns.adguard-dns.com:853
AdGuard Unf DoH|https://unfiltered.adguard-dns.com/dns-query
AdGuard Unf DoT|tls://unfiltered.adguard-dns.com
Cloudflare UDP|1.1.1.1
Cloudflare DoT|tls://cloudflare-dns.com
Cloudflare DoH|https://cloudflare-dns.com/dns-query
Google UDP|8.8.8.8
Google DoT|tls://dns.google
Google DoH|https://dns.google/dns-query
Quad9 UDP|9.9.9.9
Quad9 DoT|tls://dns.quad9.net
magicdns DoH|https://dns.magicdns.ru/dns-query
"
_DT_DOMAINS="${DNST_DOMAINS:-ya.ru vk.com google.com youtube.com rutracker.org instagram.com openai.com}"
_DT_BOOTSTRAP="${DNST_BOOTSTRAP:-77.88.8.8}"
_DT_PORT="${DNST_PORT:-5399}"
_DT_TIMEOUT="${DNST_TIMEOUT:-3}"
_DT_PID=""

_dt_start() {   # <upstream>
    _bargs=""
    for _b in $_DT_BOOTSTRAP; do _bargs="$_bargs --bootstrap $_b"; done
    # shellcheck disable=SC2086
    /usr/bin/dnsproxy --listen 127.0.0.1 --port "$_DT_PORT" \
        --upstream "$1" $_bargs --timeout "${_DT_TIMEOUT}s" >/tmp/dnst.dnsproxy.log 2>&1 &
    _DT_PID=$!
    _i=0
    while [ "$_i" -lt 25 ]; do
        _o="$(dig +time=1 +tries=1 @127.0.0.1 -p "$_DT_PORT" example.com A 2>/dev/null)"
        printf '%s' "$_o" | grep -q 'Query time' && return 0
        _i=$((_i + 1)); sleep 0.2
    done
    return 1
}

_dt_stop() {
    [ -n "$_DT_PID" ] && kill "$_DT_PID" 2>/dev/null
    wait "$_DT_PID" 2>/dev/null
    _DT_PID=""
}

_dt_bench() {   # <label|upstream> -> "label|ok|bad|fail|avg|min|max"
    _label="${1%%|*}"
    _up="${1#*|}"
    _tot=0; for _d in $_DT_DOMAINS; do _tot=$((_tot + 1)); done
    if ! _dt_start "$_up"; then
        _dt_stop
        printf '%s|0|0|%s|0|0|0\n' "$_label" "$_tot"
        return 0
    fi
    _ok=0; _bad=0; _fail=0; _sum=0; _min=99999; _max=0
    for _d in $_DT_DOMAINS; do
        _o="$(dig +time="$_DT_TIMEOUT" +tries=1 +stats @127.0.0.1 -p "$_DT_PORT" "$_d" A 2>/dev/null)"
        _t="$(printf '%s\n' "$_o" | sed -n 's/.*Query time: \([0-9][0-9]*\) msec.*/\1/p' | head -n 1)"
        _st="$(printf '%s\n' "$_o" | sed -n 's/.*status: \([A-Z]*\),.*/\1/p' | head -n 1)"
        _ips="$(printf '%s\n' "$_o" | awk '/^;; ANSWER SECTION:/{f=1;next} /^;;/{f=0} f && $4=="A"{print $5}')"
        if [ -z "$_t" ]; then
            _fail=$((_fail + 1)); continue
        fi
        if [ "$_st" != "NOERROR" ] || [ -z "$_ips" ]; then
            _bad=$((_bad + 1)); continue
        fi
        _susp=0
        for _ip in $_ips; do
            case "$_ip" in
                0.*|127.*|10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*) _susp=1 ;;
            esac
        done
        if [ "$_susp" = "1" ]; then _bad=$((_bad + 1)); continue; fi
        _ok=$((_ok + 1)); _sum=$((_sum + _t))
        [ "$_t" -lt "$_min" ] && _min="$_t"
        [ "$_t" -gt "$_max" ] && _max="$_t"
    done
    _dt_stop
    [ "$_ok" -gt 0 ] || _min=0
    _avg=0; [ "$_ok" -gt 0 ] && _avg=$((_sum / _ok))
    printf '%s|%s|%s|%s|%s|%s|%s\n' "$_label" "$_ok" "$_bad" "$_fail" "$_avg" "$_min" "$_max"
}

run_dnstest() {
    step "Тест DNS-резолверов"
    if ! command -v dig >/dev/null 2>&1; then
        info "Ставлю dig (пакет bind-dig)"
        if ! $INSTALL_CMD bind-dig >/tmp/setup-install.log 2>&1; then
            err "Не удалось установить bind-dig"
            add_result fail "Тест DNS"
            return 1
        fi
        ok "bind-dig установлен"
    fi
    if [ ! -x /usr/bin/dnsproxy ]; then
        err "dnsproxy не найден — тест невозможен"
        add_result fail "Тест DNS"
        return 1
    fi

    _res="/tmp/dnst.result"
    : > "$_res"
    _tot=0; for _d in $_DT_DOMAINS; do _tot=$((_tot + 1)); done
    info "Домены: $_DT_DOMAINS"
    echo "  Резолвер             ок     подозр  таймаут  ср.мс  мин  макс"
    printf '%s\n' "$_DT_CANDIDATES" | while IFS= read -r _c; do
        [ -z "$_c" ] && continue
        _r="$(_dt_bench "$_c")"
        printf '%s\n' "$_r" >> "$_res"
        _l="${_r%%|*}"; _rest="${_r#*|}"
        _ok="$(printf '%s' "$_rest" | cut -d'|' -f1)"
        _bad="$(printf '%s' "$_rest" | cut -d'|' -f2)"
        _fail="$(printf '%s' "$_rest" | cut -d'|' -f3)"
        _avg="$(printf '%s' "$_rest" | cut -d'|' -f4)"
        _min="$(printf '%s' "$_rest" | cut -d'|' -f5)"
        _max="$(printf '%s' "$_rest" | cut -d'|' -f6)"
        printf '  %-20s %s/%s   %-6s  %-7s  %4s  %3s  %4s\n' \
            "$_l" "$_ok" "$_tot" "$_bad" "$_fail" "$_avg" "$_min" "$_max"
    done
    echo "  --------------------------------------------------------------------"
    echo "  Лучшие (без ошибок и подмен, по средней задержке):"
    awk -F'|' -v tot="$_tot" '$3==0 && $4==0 && $2==tot {printf "%s|%s|%s\n", $5, $6, $1}' "$_res" \
        | sort -t'|' -k1,1n | head -n 6 \
        | awk -F'|' '{printf "    %2d) %-20s ср %4s мс (мин %s)\n", NR, $3, $1, $2}'
    echo "  Недоступные или с подменой:"
    awk -F'|' -v tot="$_tot" '$3>0 || $4>0 || $2!=tot {printf "    %-20s ок:%s/%s подозр:%s таймаут:%s\n", $1, $2, tot, $3, $4}' "$_res"
    [ -f /tmp/dnstest.last ] && cp -f /tmp/dnstest.last /tmp/dnstest.prev 2>/dev/null
    cp -f "$_res" /tmp/dnstest.last 2>/dev/null
    rm -f "$_res" /tmp/dnst.dnsproxy.log
    info "Результат сохранён: /tmp/dnstest.last (предыдущий — /tmp/dnstest.prev)"
    ok "Тест DNS завершён"
    add_result ok "Тест DNS"
}

# ---------- Диагностика после настройки ----------
HC_OK=0
HC_FAIL=0

hc_line() {   # <проверка> <ok 0|1> [подробности]
    if [ "$2" = "1" ]; then
        printf '  %b[ OK ]%b %s%b%s%b\n' "$C_GRN" "$C_RST" "$1" "$C_DIM" "${3:+ — $3}" "$C_RST"
        HC_OK=$((HC_OK + 1))
    else
        printf '  %b[FAIL]%b %s%b%s%b\n' "$C_RED" "$C_RST" "$1" "$C_DIM" "${3:+ — $3}" "$C_RST"
        HC_FAIL=$((HC_FAIL + 1))
    fi
}

run_healthcheck() {
    step "Диагностика"
    HC_OK=0; HC_FAIL=0

    # 1. Интернет
    _c=""
    if command -v curl >/dev/null 2>&1; then
        _c="$(curl -s -m 6 -o /dev/null -w '%{http_code}' http://connectivitycheck.gstatic.com/generate_204 2>/dev/null)"
        [ "$_c" = "204" ] || _c="$(curl -s -m 6 -o /dev/null -w '%{http_code}' https://ya.ru 2>/dev/null)"
    fi
    case "$_c" in 200|204|301|302) hc_line "Интернет" 1 "HTTP $_c" ;; *) hc_line "Интернет" 0 "нет ответа" ;; esac

    # 2. Локальный DNS (через dnsmasq/dnsproxy)
    if nslookup ya.ru 2>/dev/null | grep -q 'Address'; then
        hc_line "DNS (локальный резолвер)" 1 "ya.ru резолвится"
    else
        hc_line "DNS (локальный резолвер)" 0 "ya.ru не резолвится"
    fi

    # 3. DNS Proxy
    if [ -x /usr/bin/dnsproxy ]; then
        if ps w 2>/dev/null | grep -q '[d]nsproxy'; then
            hc_line "DNS Proxy (dnsproxy)" 1 "запущен"
        else
            hc_line "DNS Proxy (dnsproxy)" 0 "не запущен"
        fi
    fi

    # 4. YouTube
    _c="$(curl -s -m 8 -o /dev/null -w '%{http_code}' https://www.youtube.com/ 2>/dev/null)"
    case "$_c" in 200|301|302) hc_line "YouTube (www.youtube.com)" 1 "HTTP $_c" ;; *) hc_line "YouTube (www.youtube.com)" 0 "HTTP ${_c:-000}" ;; esac

    # 5. Googlevideo
    _c="$(curl -s -m 8 -o /dev/null -w '%{http_code}' https://rr2---sn-5goeen7y.c.youtube.com/generate_204 2>/dev/null)"
    if [ "$_c" = "204" ]; then hc_line "Googlevideo (generate_204)" 1 "HTTP 204"; else hc_line "Googlevideo (generate_204)" 0 "HTTP ${_c:-000}"; fi

    # 6. Zapret 2
    if [ -d /opt/zapret2 ] || [ -f /etc/config/zapret2 ]; then
        _n="$(ps w 2>/dev/null | grep -c '[n]fqws2')"
        if [ "$_n" -ge 1 ]; then hc_line "Zapret 2 (nfqws2)" 1 "процессов: $_n"; else hc_line "Zapret 2 (nfqws2)" 0 "процессы не запущены"; fi
        _g="$(uci -q get zapret2.GooglevideoWS.enabled 2>/dev/null)"
        if [ "$_g" = "1" ]; then hc_line "Профиль GooglevideoWS" 1 "включён"; else hc_line "Профиль GooglevideoWS" 0 "выключен"; fi
        if nft list ruleset 2>/dev/null | grep -q 'dns_feed_postrouting'; then
            hc_line "DNS-feed (nft postrouting)" 1 "правило есть"
        else
            hc_line "DNS-feed (nft postrouting)" 0 "правила нет"
        fi
        if nft list ruleset 2>/dev/null | grep -q 'Block_UDP_443'; then
            printf '  %b[info]%b QUIC-блок: включён\n' "$C_DIM" "$C_RST"
        else
            printf '  %b[info]%b QUIC-блок: выключен\n' "$C_DIM" "$C_RST"
        fi
    fi

    # 7. Steer / WARP
    if [ -x "$ZM_BACKEND" ]; then
        _sst="$("$ZM_BACKEND" steer_status 2>/dev/null)"
        if printf '%s' "$_sst" | grep -q '"steer_running":true'; then
            _ex="$(printf '%s' "$_sst" | tr ',' '\n' | sed -n 's/.*"exit":"\([a-z]*\)".*/\1/p' | head -n 1)"
            _col="$(printf '%s' "$_sst" | tr ',' '\n' | sed -n 's/.*"warp_colo":"\([^"]*\).*/\1/p' | head -n 1)"
            _wm="$(printf '%s' "$_sst" | tr ',' '\n' | sed -n 's/.*"warp_mode":"\([^"]*\).*/\1/p' | head -n 1)"
            _wi="$(printf '%s' "$_sst" | tr ',' '\n' | sed -n 's/.*"warp_iface":"\([^"]*\).*/\1/p' | head -n 1)"
            _wd="${_ex:-?}"
            [ -n "$_wm" ] && _wd="$_wd, режим $_wm${_wi:+ ($_wi)}"
            hc_line "Steer" 1 "выход: ${_wd}${_col:+ колония $_col}"
            case "$_ex" in
                warp)
                    if printf '%s' "$_sst" | grep -q '"warp_up":true'; then
                        hc_line "WARP (AmneziaWG)" 1 "туннель поднят${_col:+ ($_col)}"
                    else
                        hc_line "WARP (AmneziaWG)" 0 "туннель не поднят"
                    fi ;;
                masque)
                    hc_line "WARP (MASQUE)" 1 "выход masque" ;;
            esac
        elif printf '%s' "$_sst" | grep -q '"installed":true'; then
            hc_line "Steer" 0 "установлен, но не запущен"
        fi
    fi

    # 7a. Сервисы Steer и свой список
    if [ -f "$ZM_STEER_SEL" ]; then
        _miss=""
        for _s in youtube whatsapp custom; do
            grep -qxF "$_s" "$ZM_STEER_SEL" 2>/dev/null || _miss="$_miss $_s"
        done
        if [ -z "$_miss" ]; then
            hc_line "Steer: сервисы" 1 "youtube, whatsapp, custom"
        else
            hc_line "Steer: сервисы" 0 "не отмечены:$_miss"
        fi
        if [ -f "$ZM_STEER_CUSTOM_FILE" ] && grep -qxF googlevideo.com "$ZM_STEER_CUSTOM_FILE" 2>/dev/null; then
            hc_line "Steer: Свой список" 1 "googlevideo.com есть"
        else
            hc_line "Steer: Свой список" 0 "нет googlevideo.com"
        fi
    fi

    # 7b. Туннели AmneziaWG (handshake)
    if command -v awg >/dev/null 2>&1 && awg show 2>/dev/null | grep -q '^interface:'; then
        _awn="$(awg show 2>/dev/null | grep -c 'latest handshake: [0-9]')"
        _awq="$(awg show 2>/dev/null | grep -c '^interface:')"
        if [ "$_awn" -ge 1 ]; then
            hc_line "AmneziaWG: туннели" 1 "живых $_awn из $_awq"
        else
            hc_line "AmneziaWG: туннели" 0 "handshake нет ни на одном ($_awq интерф.)"
        fi
    fi

    # 7c. Пояснения по остаткам в hosts/addnhosts
    _gh="$(grep -c 'googlevideo' /etc/hosts 2>/dev/null)"
    [ "${_gh:-0}" -gt 0 ] && printf '  %b[info]%b В /etc/hosts есть %s строк googlevideo (ручные записи) — при steer на LAN не влияют\n' "$C_DIM" "$C_RST" "$_gh"
    if uci -q get dhcp.@dnsmasq[0].addnhosts 2>/dev/null | grep -q 'ru-ggc'; then
        printf '  %b[info]%b В dnsmasq остался addnhosts с ru-ggc — можно снять --ru-ggc-off (если используется старая версия)\n' "$C_DIM" "$C_RST"
    fi

    # 8. Usteer
    if [ -x /etc/init.d/usteer ]; then
        if /etc/init.d/usteer running >/dev/null 2>&1; then
            hc_line "Usteer" 1 "запущен"
        else
            hc_line "Usteer" 0 "не запущен"
        fi
    fi

    echo ""
    if [ "$HC_FAIL" = "0" ]; then
        ok "Диагностика: всё в порядке ($HC_OK проверок)"
        add_result ok "Диагностика"
        return 0
    fi
    warn "Диагностика: проблем — $HC_FAIL из $((HC_OK + HC_FAIL))"
    add_result fail "Диагностика"
    return 1
}

# ---------- Обновление самого скрипта ----------
self_update() {
    _url="https://raw.githubusercontent.com/moseszz007/Start_setup_OpenWrt/refs/heads/main/Start_setup_OpenWrt.sh"
    ensure_downloader || { err "Нет wget/curl для загрузки"; return 1; }
    _new="/tmp/Start_setup_OpenWrt.sh.new"
    rm -f "$_new"
    info "Скачиваю свежую версию скрипта с GitHub"
    if ! fetch_file "$_url" "$_new" || [ ! -s "$_new" ]; then
        err "Не удалось скачать $_url"
        return 1
    fi
    _nv="$(sed -n 's/^APP_VER="\([^"]*\)".*/\1/p' "$_new" | head -n 1)"
    if [ -z "$_nv" ]; then
        err "Скачанный файл не похож на скрипт"
        rm -f "$_new"
        return 1
    fi
    if [ "$_nv" = "$APP_VER" ]; then
        ok "У вас уже последняя версия ($APP_VER)"
        rm -f "$_new"
        return 0
    fi
    ok "Доступна версия $_nv (у вас $APP_VER)"
    case "$0" in
        ""|sh|-sh|ash|bash|/bin/sh|*/sh) _self="" ;;
        *) _self="$0" ;;
    esac
    if [ -n "$_self" ] && [ -f "$_self" ] && [ -w "$_self" ]; then
        cp -f "$_self" "${_self}.bak" 2>/dev/null
        cat "$_new" > "$_self" && chmod +x "$_self" 2>/dev/null
        rm -f "$_new"
        ok "Скрипт обновлён: $_self (бэкап ${_self}.bak)"
        info "Перезапустите: sh $_self"
    else
        mv -f "$_new" /tmp/Start_setup_OpenWrt.sh
        chmod +x /tmp/Start_setup_OpenWrt.sh 2>/dev/null
        ok "Новая версия сохранена: /tmp/Start_setup_OpenWrt.sh"
        info "Запустите: sh /tmp/Start_setup_OpenWrt.sh"
    fi
    return 0
}

# ---------- Запуск компонентов ----------
run_feature() {
    case "$1" in
        dnsproxy)           install_dnsproxy ;;
        dnsproxy-config)    apply_dnsproxy_config ;;
        zapret)             install_zapret ;;
        tg-rust)            install_tg_rust ;;
        zapret2)            install_zapret2 ;;
        zapret2-tuning)     apply_zapret2_tuning ;;
        steer)              install_steer_warp ;;
        steer-refresh)      refresh_steer_lists ;;
        internet-detector)  install_internet_detector ;;
        luci-theme-koka)    install_koka_theme ;;
        zerotier)           install_zerotier ;;
        fix-apk)            fix_apk_luci ;;
        ipv6-off)           disable_ipv6 ;;
        usteer)             install_usteer ;;
        dns-test)           run_dnstest ;;
        check)              run_healthcheck ;;
        *)                  err "Неизвестный компонент: $1" ;;
    esac
    _rf_rc=$?
    case "$1" in
        dns-test|check) ;;
        *) [ "$_rf_rc" = "0" ] && state_set "$1" ;;
    esac
    return "$_rf_rc"
}

install_all() {
    step "Режим «Установить всё»"

    step "Обновляю списки пакетов ($PKG_MGR)"
    if $UPDATE_CMD >/tmp/setup-update.log 2>&1; then
        ok "Списки обновлены"
    else
        warn "Не удалось обновить списки — продолжаю"
    fi
    load_installed

    step "Базовые пакеты"
    while IFS='|' read -r pkg desc; do
        [ -z "$pkg" ] && continue
        install_pkg "$pkg"
    done <<EOF
$PACKAGES
EOF

    run_feature dnsproxy
    run_feature zapret
    run_feature tg-rust
    run_feature zapret2
    run_feature steer
    run_feature internet-detector
    run_feature luci-theme-koka
    run_feature zerotier
    run_feature fix-apk
    run_feature ipv6-off
    run_feature usteer
    run_healthcheck
}

# ---------- Меню ----------
_feat_section() {   # <key>
    case "$1" in
        dnsproxy|dnsproxy-config) echo "DNS" ;;
        zapret|tg-rust|zapret2|zapret2-tuning|steer|steer-refresh) echo "ОБХОД БЛОКИРОВОК И WARP" ;;
        internet-detector|zerotier) echo "СЕТЬ И VPN" ;;
        luci-theme-koka|fix-apk|ipv6-off|usteer) echo "СИСТЕМА" ;;
        dns-test|check) echo "ДИАГНОСТИКА" ;;
        *) echo "ПРОЧЕЕ" ;;
    esac
}

menu_status_line() {
    _st="zapret2: выкл"
    _n="$(ps w 2>/dev/null | grep -c '[n]fqws2')"
    [ "$_n" -ge 1 ] && _st="zapret2: nfqws2 $_n"
    _ss="steer: —"
    if [ -x "$ZM_BACKEND" ]; then
        _s="$(menu_steer_status)"
        if printf '%s' "$_s" | grep -q '"steer_running":true'; then
            _ex="$(printf '%s' "$_s" | tr ',' '\n' | sed -n 's/.*"exit":"\([a-z]*\)".*/\1/p' | head -n 1)"
            _wm="$(printf '%s' "$_s" | tr ',' '\n' | sed -n 's/.*"warp_mode":"\([^"]*\)".*/\1/p' | head -n 1)"
            _wi="$(printf '%s' "$_s" | tr ',' '\n' | sed -n 's/.*"warp_iface":"\([^"]*\)".*/\1/p' | head -n 1)"
            _ss="steer: ${_ex:-?}"
            [ -n "$_wm" ] && _ss="$_ss/$_wm${_wi:+ $_wi}"
        else
            _ss="steer: выкл"
        fi
    fi
    printf '%b  %s  |  %s%b\n' "$C_DIM" "$_st" "$_ss" "$C_RST"
}

menu_steer_status() {
    _c="/tmp/start-setup.steer-status"
    if [ -f "$_c" ] && [ $(( $(date +%s) - $(date -r "$_c" +%s 2>/dev/null || echo 0) )) -lt 30 ]; then
        cat "$_c"
        return 0
    fi
    _s="$("$ZM_BACKEND" steer_status 2>/dev/null)"
    printf '%s' "$_s" > "$_c" 2>/dev/null
    printf '%s' "$_s"
}

draw_menu() {
    [ -t 1 ] && clear 2>/dev/null
    printf '%b============================================================%b\n' "$C_BLU" "$C_RST"
    printf '%b  Start_setup_OpenWrt %s%b\n' "$C_BLD" "$APP_VER" "$C_RST"
    printf '%b  OpenWrt %s  |  %s  |  %s%b\n' "$C_DIM" "$RELEASE" "$ARCH" "$PKG_MGR" "$C_RST"
    menu_status_line
    printf '%b============================================================%b\n' "$C_BLU" "$C_RST"
    printf '%b  [+] уже установлено   [ ] не установлено%b\n\n' "$C_DIM" "$C_RST"

    printf '%b  БАЗОВЫЕ ПАКЕТЫ%b\n' "$C_CYN" "$C_RST"
    _i=1
    while IFS='|' read -r pkg desc; do
        [ -z "$pkg" ] && continue
        if is_installed "$pkg"; then _pc="$C_GRN"; _mark="+"; else _pc="$C_DIM"; _mark=" "; fi
        printf '  %b[%s]%b %2d) %-25s %b%s%b\n' "$_pc" "$_mark" "$C_RST" "$_i" "$pkg" "$C_DIM" "$desc" "$C_RST"
        _i=$((_i + 1))
    done <<EOF
$PACKAGES
EOF

    _i=$FEAT_START
    _cur_sec=""
    while IFS='|' read -r key desc pkg; do
        [ -z "$key" ] && continue
        _sec="$(_feat_section "$key")"
        if [ "$_sec" != "$_cur_sec" ]; then
            printf '\n%b  %s%b\n' "$C_CYN" "$_sec" "$C_RST"
            _cur_sec="$_sec"
        fi
        if [ -n "$pkg" ] && is_installed "$pkg"; then
            _pc="$C_GRN"; _mark="+"
        elif [ -z "$pkg" ] && state_has "$key"; then
            _pc="$C_GRN"; _mark="+"
        else
            _pc="$C_DIM"; _mark=" "
        fi
        printf '  %b[%s]%b %2d) %-25s %b%s%b\n' "$_pc" "$_mark" "$C_RST" "$_i" "$key" "$C_DIM" "$desc" "$C_RST"
        _i=$((_i + 1))
    done <<EOF
$FEATURES
EOF

    echo ""
    line
    printf '  %b0%b) Установить всё\n' "$C_GRN" "$C_RST"
    printf '  %bq%b) Выход\n' "$C_RED" "$C_RST"
    line
    printf '%b  Можно выбрать несколько: 1 4 7, диапазон 2-5 или 0 — всё%b\n' "$C_DIM" "$C_RST"
    printf '%b  Флаги: --profile home | --only 13,20 | --skip 12 | --dry-run | --yes | --update%b\n' "$C_DIM" "$C_RST"
}

usage() {
    cat <<EOF
Start_setup_OpenWrt $APP_VER

  sh $0                          интерактивное меню
  sh $0 1 4 9                    выбранные пункты
  sh $0 2-5                      диапазон пунктов
  sh $0 --all                    установить всё
  sh $0 --profile NAME           профиль установки (см. --list-profiles)
  sh $0 --list-profiles          показать профили
  sh $0 --only 13,20             только указанные пункты
  sh $0 --skip 12,19             все, кроме указанных пунктов
  sh $0 --dry-run ...            показать план и ничего не менять
  sh $0 --yes ...                без вопросов (значения по умолчанию)
  sh $0 --no-preflight ...       без проверки окружения
  sh $0 --update                 скачать свежую версию скрипта
  sh $0 --profile-file FILE      профили из своего файла (имя|пункты|описание)
  sh $0 --verify ...             после установки прогнать диагностику (код 1 при FAIL)
  sh $0 --rollback [DIR]         откатить конфиги из бэкапа (по умолчанию последний)
  sh $0 --list-backups           список бэкапов конфигов
  sh $0 --version                версия скрипта
EOF
}

# разворачивает "1 2-4,7" в " 1 2 3 4 7", а 0/all — в ALL
expand_selection() {
    _out=""
    for _tok in $(printf '%s' "$1" | tr ',' ' '); do
        case "$_tok" in
            a|A|all|ALL|0)
                _out="ALL"; break ;;
            *-*)
                _a=${_tok%%-*}; _b=${_tok##*-}
                case "$_a" in ''|*[!0-9]*) err "Пропускаю: $_tok"; continue ;; esac
                case "$_b" in ''|*[!0-9]*) err "Пропускаю: $_tok"; continue ;; esac
                if [ "$_a" -gt "$_b" ]; then _t="$_a"; _a="$_b"; _b="$_t"; fi
                while [ "$_a" -le "$_b" ]; do
                    _out="$_out $_a"
                    _a=$((_a + 1))
                done ;;
            *)
                case "$_tok" in *[!0-9]*) err "Пропускаю: $_tok"; continue ;; esac
                _out="$_out $_tok" ;;
        esac
    done
    printf '%s' "$_out"
}

install_base_by_num() {
    _n=1
    while IFS='|' read -r pkg desc; do
        [ -z "$pkg" ] && continue
        if [ "$_n" -eq "$1" ]; then
            install_pkg "$pkg"
            return 0
        fi
        _n=$((_n + 1))
    done <<EOF
$PACKAGES
EOF
}

feature_key_by_num() {
    _n=$FEAT_START
    while IFS='|' read -r key desc pkg; do
        [ -z "$key" ] && continue
        if [ "$_n" -eq "$1" ]; then
            printf '%s' "$key"
            return 0
        fi
        _n=$((_n + 1))
    done <<EOF
$FEATURES
EOF
}

pkg_name_by_num() {   # <num>
    _n=1
    while IFS='|' read -r pkg desc; do
        [ -z "$pkg" ] && continue
        if [ "$_n" -eq "$1" ]; then printf '%s' "$pkg"; return 0; fi
        _n=$((_n + 1))
    done <<EOF
$PACKAGES
EOF
}

feature_line_by_num() {   # <num> -> "key — описание"
    _n=$FEAT_START
    while IFS='|' read -r key desc pkg; do
        [ -z "$key" ] && continue
        if [ "$_n" -eq "$1" ]; then printf '%s — %s' "$key" "$desc"; return 0; fi
        _n=$((_n + 1))
    done <<EOF
$FEATURES
EOF
}

filter_only() {   # <selection> <only>
    _o=""
    for _n in $1; do
        case " $2 " in *" $_n "*) _o="$_o $_n" ;; esac
    done
    printf '%s' "$_o"
}

filter_skip() {   # <selection> <skip>
    _o=""
    for _n in $1; do
        case " $2 " in *" $_n "*) ;; *) _o="$_o $_n" ;; esac
    done
    printf '%s' "$_o"
}

# ---------- Главный сценарий ----------
run_selection() {
    SELECTION=$(expand_selection "$1")
    if [ -z "$SELECTION" ]; then
        err "Ничего не выбрано"
        return 1
    fi

    SUM_OK=0
    SUM_FAIL=0
    SUM_LINES=""

    # --only / --skip
    if [ -n "$ONLY_NUMS" ] || [ -n "$SKIP_NUMS" ]; then
        if [ "$SELECTION" = "ALL" ]; then
            SELECTION=""
            _k=1
            while [ "$_k" -le "$MAX_NUM" ]; do
                SELECTION="$SELECTION $_k"
                _k=$((_k + 1))
            done
        fi
        if [ -n "$ONLY_NUMS" ]; then
            _o="$(expand_selection "$ONLY_NUMS")"
            [ "$_o" = "ALL" ] || SELECTION="$(filter_only "$SELECTION" "$_o")"
        fi
        if [ -n "$SKIP_NUMS" ]; then
            _s="$(expand_selection "$SKIP_NUMS")"
            if [ "$_s" = "ALL" ]; then SELECTION=""; else SELECTION="$(filter_skip "$SELECTION" "$_s")"; fi
        fi
    fi
    if [ "$SELECTION" != "ALL" ]; then
        SELECTION="$(printf '%s\n' $SELECTION | sort -n | uniq | tr '\n' ' ' | sed 's/ *$//')"
        [ -n "$SELECTION" ] && SELECTION=" $SELECTION"
    fi
    if [ -z "$SELECTION" ]; then
        err "После --only/--skip ничего не осталось"
        return 1
    fi

    preflight_check

    if [ "$DRY_RUN" = "1" ]; then
        step "DRY-RUN — план действий (ничего не выполняется)"
        if [ "$SELECTION" = "ALL" ]; then
            printf '  %2d) Установить всё: базовые пакеты и все компоненты\n' 0
            while IFS='|' read -r pkg desc; do
                [ -z "$pkg" ] && continue
                printf '      пакет %s — %s\n' "$pkg" "$desc"
            done <<EOF
$PACKAGES
EOF
            printf '%s\n' "$FEATURES" | while IFS='|' read -r key desc pkg; do
                [ -z "$key" ] && continue
                printf '      %s — %s\n' "$key" "$desc"
            done
        else
            for num in $SELECTION; do
                if [ "$num" -ge 1 ] && [ "$num" -le "$BASE_COUNT" ]; then
                    printf '  %2d) пакет %s\n' "$num" "$(pkg_name_by_num "$num")"
                elif [ "$num" -ge "$FEAT_START" ] && [ "$num" -le "$MAX_NUM" ]; then
                    printf '  %2d) %s\n' "$num" "$(feature_line_by_num "$num")"
                else
                    err "Пункта $num нет (доступно 1-$MAX_NUM)"
                fi
            done
        fi
        line
        info "Это DRY-RUN: ничего не выполнено. Запустите без --dry-run, чтобы применить."
        return 0
    fi

    acquire_lock || return 1
    make_backup "run"

    if [ "$SELECTION" = "ALL" ]; then
        install_all
    else
        # обновление списков не нужно, если выбран только готовый конфиг dnsproxy
        need_update=1
        [ "$SELECTION" = " $((FEAT_START + 1))" ] && need_update=0

        if [ "$need_update" = "1" ]; then
            step "Обновляю списки пакетов ($PKG_MGR)"
            if $UPDATE_CMD >/tmp/setup-update.log 2>&1; then
                ok "Списки обновлены"
            else
                warn "Не удалось обновить списки — продолжаю"
            fi
            load_installed
        fi

        for num in $SELECTION; do
            if [ "$num" -ge 1 ] && [ "$num" -le "$BASE_COUNT" ]; then
                install_base_by_num "$num"
            elif [ "$num" -ge "$FEAT_START" ] && [ "$num" -le "$MAX_NUM" ]; then
                run_feature "$(feature_key_by_num "$num")"
            else
                err "Пункта $num нет (доступно 1-$MAX_NUM)"
            fi
        done
    fi

    # ---------- Итог ----------
    echo ""
    line
    printf '%b  Итог%b\n' "$C_BLD" "$C_RST"
    printf '%b\n' "$SUM_LINES"
    echo ""
    if [ "$SUM_FAIL" -eq 0 ]; then
        printf '%b  Готово: успешно %s, ошибок нет%b\n' "$C_GRN" "$SUM_OK" "$C_RST"
        line
        return 0
    fi
    printf '%b  Успешно: %s   С ошибками: %s%b\n' "$C_YEL" "$SUM_OK" "$SUM_FAIL" "$C_RST"
    line
    return 1
}

# ---------- Разбор аргументов ----------
ACTION=""
CHOICE=""
ONLY_NUMS=""
SKIP_NUMS=""
PROFILE=""
while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        -V|--version) printf 'Start_setup_OpenWrt %s\n' "$APP_VER"; exit 0 ;;
        -a|--all) CHOICE="0" ;;
        -y|--yes) FORCE_YES=1 ;;
        -n|--dry-run) DRY_RUN=1 ;;
        --no-preflight) NO_PREFLIGHT=1 ;;
        --list-profiles) ACTION=listprofiles ;;
        --update) ACTION=update ;;
        --list-backups) ACTION=listbackups ;;
        --profile-file) shift; PROFILE_FILE="${1:-}" ;;
        --profile-file=*) PROFILE_FILE="${1#*=}" ;;
        --verify|--check) VERIFY_AFTER=1 ;;
        --rollback)
            ACTION=rollback
            case "${2:-}" in
                ''|-*) ;;
                *) ROLLBACK_DIR="$2"; shift ;;
            esac ;;
        --rollback=*) ACTION=rollback; ROLLBACK_DIR="${1#*=}" ;;
        --only) shift; ONLY_NUMS="${1:-}" ;;
        --only=*) ONLY_NUMS="${1#*=}" ;;
        --skip) shift; SKIP_NUMS="${1:-}" ;;
        --skip=*) SKIP_NUMS="${1#*=}" ;;
        -p|--profile) shift; PROFILE="${1:-}" ;;
        --profile=*) PROFILE="${1#*=}" ;;
        --) shift; CHOICE="$CHOICE $*"; break ;;
        -*) err "Неизвестный флаг: $1"; usage; exit 2 ;;
        *) CHOICE="$CHOICE $1" ;;
    esac
    shift
done

case "$ACTION" in
    listprofiles)
        printf 'Профили установки:\n'
        profile_list
        exit 0 ;;
    update)
        self_update
        exit $? ;;
    rollback)
        acquire_lock || exit 1
        rollback_backup "${ROLLBACK_DIR:-}"
        exit $? ;;
    listbackups)
        if [ -d "$BK_ROOT" ] && ls -1dt "$BK_ROOT"/*/ >/dev/null 2>&1; then
            ls -1dt "$BK_ROOT"/*/ 2>/dev/null | head -n 20 | while IFS= read -r _d; do
                [ -f "$_d/backup.tar" ] && printf '  %s\n' "${_d%/}"
            done
        else
            echo "  Бэкапов пока нет ($BK_ROOT)"
        fi
        exit 0 ;;
esac

if [ -n "$PROFILE_FILE" ] && [ ! -f "$PROFILE_FILE" ]; then
    err "Файл профилей не найден: $PROFILE_FILE"
    exit 2
fi

if [ -n "$PROFILE" ]; then
    _psel="$(profile_selection "$PROFILE")"
    if [ -z "$_psel" ]; then
        err "Неизвестный профиль: $PROFILE"
        profile_list
        exit 2
    fi
    info "Профиль $PROFILE: пункты $_psel"
    CHOICE="$_psel"
fi

# --only/--skip без явного выбора = фильтр по «всему»
if [ -z "$CHOICE" ] && [ -z "$PROFILE" ] && { [ -n "$ONLY_NUMS" ] || [ -n "$SKIP_NUMS" ]; }; then
    CHOICE="0"
fi

if [ -n "$CHOICE" ]; then
    run_selection "$CHOICE"
    _rc=$?
    if [ "$VERIFY_AFTER" = "1" ]; then
        PREFLIGHT_DONE=1
        step "Проверка после установки (--verify)"
        run_healthcheck || _rc=1
    fi
    exit $_rc
fi

if [ ! -t 0 ]; then
    err "Нет выбора, а stdin не терминал — укажите пункты, --profile или --all"
    usage
    exit 2
fi

while true; do
    load_installed
    draw_menu
    printf '%bВыбор:%b ' "$C_BLD" "$C_RST"
    read -r choice || exit 0

    case "$choice" in
        q|Q|quit|exit) echo "Выход."; exit 0 ;;
        "") echo "Выход."; exit 0 ;;
    esac

    run_selection "$choice"
    echo ""
    printf '%bНажмите Enter, чтобы вернуться в меню...%b' "$C_DIM" "$C_RST"
    read -r _ || true
done
