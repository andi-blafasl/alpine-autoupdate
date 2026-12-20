#!/bin/sh
set -eu

CONFIG_FILE="${CONFIG_FILE:-/etc/conf.d/auto-update}"
PROC_MOUNTS="${PROC_MOUNTS:-/proc/mounts}"
PROC_CMDLINE="${PROC_CMDLINE:-/proc/cmdline}"
LBU_CONF="${LBU_CONF:-/etc/lbu/lbu.conf}"

LOG_TAG="auto-update"
# Basis- und Einmal-Dienste, die nicht einzeln neu gestartet werden sollen
SKIP_SERVICES="networking local cgroups crond bootmisc sysfs devfs dmesg mdev hwdrivers modules"
ENABLE_REBOOT="yes"
STOP_DOCKER="yes"
DISKLESS_POLICY="upgrade-only"
LBU_COMMIT="auto"

if [ -r "$CONFIG_FILE" ]; then
    . "$CONFIG_FILE"
fi

log() {
    logger -t "$LOG_TAG" "$1"
    printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$LOG_TAG" "$1"
}

# Dateisystemtyp des aktuell gemounteten Root-Dateisystems (/) ermitteln
# (letzter Eintrag gewinnt, um den initramfs-"rootfs"-Stub zu ueberspringen)
get_root_fstype() {
    _root_fs=""
    [ -r "$PROC_MOUNTS" ] || return 0
    while read -r _src _mp _fstype _rest; do
        if [ "$_mp" = "/" ]; then
            _root_fs="$_fstype"
        fi
    done <"$PROC_MOUNTS"
    printf '%s\n' "$_root_fs"
}

# Parameterwert aus /proc/cmdline auslesen (z. B. apkovl oder alpine_dev)
get_cmdline_param() {
    _want="$1"
    [ -r "$PROC_CMDLINE" ] || return 1
    _cmdline=""
    read -r _cmdline <"$PROC_CMDLINE" || [ -n "$_cmdline" ] || return 1
    (
        set -f
        for _tok in $_cmdline; do
            case "$_tok" in
            "${_want}="*)
                printf '%s\n' "${_tok#*=}"
                exit 0
                ;;
            esac
        done
        exit 1
    )
}

# Pruefen, ob lbu installiert und fuer ein lokales, beschreibbares Backup konfiguriert ist
is_lbu_writable() {
    command -v lbu >/dev/null 2>&1 || return 1

    # Remote-/Read-only-apkovl (z. B. PXE/HTTP) erlaubt kein direktes lbu commit
    if _apkovl="$(get_cmdline_param apkovl 2>/dev/null)"; then
        case "$_apkovl" in
        http://* | https://* | ftp://* | tftp://*)
            return 1
            ;;
        esac
    fi

    [ -r "$LBU_CONF" ] || return 1

    # lbu.conf in Subshell auswerten, um Hauptvariablen nicht zu ueberschreiben
    (
        LBU_MEDIA=""
        LBU_BACKUPDIR=""
        . "$LBU_CONF" >/dev/null 2>&1 || exit 1
        if [ -n "$LBU_MEDIA" ]; then
            exit 0
        fi
        if [ -n "$LBU_BACKUPDIR" ] && [ -d "$LBU_BACKUPDIR" ] && [ -w "$LBU_BACKUPDIR" ]; then
            exit 0
        fi
        exit 1
    )
}

# Boot-Modus bestimmen: "sys", "diskless-lbu" oder "diskless-nolbu"
detect_boot_mode() {
    _fstype="$(get_root_fstype)"
    case "$_fstype" in
    tmpfs | ramfs)
        if is_lbu_writable; then
            printf '%s\n' "diskless-lbu"
        else
            printf '%s\n' "diskless-nolbu"
        fi
        ;;
    *)
        printf '%s\n' "sys"
        ;;
    esac
}

# Sicheres lbu commit vor einem Reboot im Diskless-Modus
commit_lbu() {
    log "Fuehre lbu commit vor dem Reboot aus..."
    if ! lbu commit; then
        log "FEHLER: lbu commit fehlgeschlagen. Reboot wird abgebrochen, um Datenverlust zu vermeiden."
        return 1
    fi
    return 0
}

main() {
    BOOT_MODE="$(detect_boot_mode)"
    case "$BOOT_MODE" in
    diskless-lbu | diskless-nolbu)
        _hint=""
        if _apkovl="$(get_cmdline_param apkovl 2>/dev/null)"; then
            _hint=" (apkovl=$_apkovl)"
        elif _alpdev="$(get_cmdline_param alpine_dev 2>/dev/null)"; then
            _hint=" (alpine_dev=$_alpdev)"
        fi
        log "Diskless-/tmpfs-Modus erkannt: $BOOT_MODE$_hint"

        case "$DISKLESS_POLICY" in
        skip)
            log "Update-Lauf im Diskless-Modus durch DISKLESS_POLICY=\"skip\" uebersprungen."
            exit 0
            ;;
        upgrade-only)
            log "Konservative Diskless-Policy aktiv (upgrade-only): kein automatischer Reboot, kein lbu commit."
            ;;
        lbu-commit)
            log "Diskless-Policy \"lbu-commit\" aktiv."
            ;;
        *)
            log "Warnung: Unbekannte DISKLESS_POLICY=\"$DISKLESS_POLICY\" – falle konservativ auf \"upgrade-only\" zurueck."
            DISKLESS_POLICY="upgrade-only"
            ;;
        esac
        ;;
    esac

    log "Starte nächtliches Alpine-Update..."

    # 1. Paketindex aktualisieren und alle Pakete upgraden
    apk -U upgrade

    # 2. Prüfen, ob ein kompletter VM-Reboot nötig ist
    REBOOT_NEEDED=0
    REBOOT_REASON=""

    # 2a. Kernel-Update prüfen (altes Modulverzeichnis entfernt oder neuerer Kernel in /boot)
    if [ ! -d "/lib/modules/$(uname -r)" ]; then
        REBOOT_NEEDED=1
        REBOOT_REASON="Kernel-Update erkannt (Module fuer $(uname -r) wurden ersetzt)"
    elif [ -n "$(find /boot -maxdepth 1 -name 'vmlinuz*' -newer /proc/1 2>/dev/null)" ]; then
        REBOOT_NEEDED=1
        REBOOT_REASON="Neues Kernel-Image in /boot gefunden"
    fi

    # 2b. Prüfen, ob PID 1 (init/busybox) oder musl-libc ersetzt wurde
    if [ "$REBOOT_NEEDED" -eq 0 ] && [ -r /proc/1/maps ]; then
        if grep -Eq ' (/lib/|/usr/|/bin/|/sbin/).* \(deleted\)$' /proc/1/maps; then
            REBOOT_NEEDED=1
            REBOOT_REASON="Init-System oder zentrale C-Bibliothek (musl) aktualisiert"
        fi
    fi

    if [ "$REBOOT_NEEDED" -eq 1 ]; then
        _do_reboot=1

        if [ "$ENABLE_REBOOT" != "yes" ]; then
            log "Reboot erforderlich ($REBOOT_REASON), aber durch ENABLE_REBOOT=\"$ENABLE_REBOOT\" deaktiviert."
            _do_reboot=0
        elif [ "$BOOT_MODE" != "sys" ]; then
            if [ "$DISKLESS_POLICY" != "lbu-commit" ]; then
                log "Reboot erforderlich ($REBOOT_REASON), im Diskless-Modus ($BOOT_MODE) jedoch durch DISKLESS_POLICY=\"$DISKLESS_POLICY\" unterdrueckt."
                _do_reboot=0
            elif [ "$LBU_COMMIT" = "no" ]; then
                log "Reboot erforderlich ($REBOOT_REASON), im Diskless-Modus ($BOOT_MODE) jedoch blockiert, da LBU_COMMIT=\"no\" gesetzt ist."
                _do_reboot=0
            elif [ "$BOOT_MODE" != "diskless-lbu" ]; then
                log "Reboot erforderlich ($REBOOT_REASON), im Diskless-Modus ($BOOT_MODE) jedoch blockiert: kein beschreibbares lbu-Backup verfuegbar."
                _do_reboot=0
            else
                log "Hinweis: Im Diskless-Modus muss das Kernel-Image auf dem Boot-Medium separat persistent aktualisiert werden (z. B. update-kernel)."
                if ! commit_lbu; then
                    _do_reboot=0
                fi
            fi
        fi

        if [ "$_do_reboot" -eq 1 ]; then
            log "VM-Neustart erforderlich: $REBOOT_REASON. Starte neu..."
            if [ "$STOP_DOCKER" = "yes" ] && command -v rc-service >/dev/null 2>&1 && rc-service docker status >/dev/null 2>&1; then
                log "Stoppe laufenden Docker-Dienst vor dem Neustart..."
                rc-service docker stop || log "Warnung: Docker-Dienst konnte nicht sauber gestoppt werden"
            fi
            sync
            /sbin/reboot
            exit 0
        fi
    fi

    # 3. Laufende Dienste mit veralteten Libraries/Binaries gezielt neu starten
    SERVICES_TO_RESTART=""
    HOST_MNT_NS="$(readlink /proc/1/ns/mnt 2>/dev/null || true)"

    for maps_file in /proc/[0-9]*/maps; do
        [ -r "$maps_file" ] || continue
        pid="${maps_file#/proc/}"
        pid="${pid%/maps}"
        [ "$pid" -gt 1 ] || continue

        # Prozesse innerhalb von Containern (eigener Mount-Namespace) ignorieren
        if [ -n "$HOST_MNT_NS" ]; then
            proc_mnt_ns="$(readlink "/proc/$pid/ns/mnt" 2>/dev/null || true)"
            [ "$proc_mnt_ns" = "$HOST_MNT_NS" ] || continue
        fi

        # Gelöschte Binärdateien oder Shared Libraries im Speicher suchen
        if grep -Eq ' (/lib/|/usr/|/bin/|/sbin/).* \(deleted\)$' "$maps_file" 2>/dev/null; then
            cgroup_file="/proc/$pid/cgroup"
            [ -r "$cgroup_file" ] || continue

            # OpenRC-Dienstnamen aus cgroup v2 oder v1 extrahieren
            svc="$(sed -n -e 's|^0::/openrc\.||p' -e 's|^0::/||p' -e 's|.*:name=openrc:/||p' "$cgroup_file" | head -n 1)"
            svc="${svc%%/*}"

            [ -n "$svc" ] || continue
            [ -x "/etc/init.d/$svc" ] || continue

            case " $SKIP_SERVICES " in
            *" $svc "*) continue ;;
            esac

            case " $SERVICES_TO_RESTART " in
            *" $svc "*) ;;
            *) SERVICES_TO_RESTART="$SERVICES_TO_RESTART $svc" ;;
            esac
        fi
    done

    for svc in $SERVICES_TO_RESTART; do
        if rc-service "$svc" status >/dev/null 2>&1; then
            log "Starte aktualisierten Dienst neu: $svc"
            rc-service "$svc" restart || log "Warnung: Neustart von $svc fehlgeschlagen"
        fi
    done

    log "Update-Lauf erfolgreich abgeschlossen."
}

if [ "${AUTO_UPDATE_SOURCE_ONLY:-0}" != "1" ]; then
    main "$@"
fi
