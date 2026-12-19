#!/bin/sh
set -eu

CONFIG_FILE="${CONFIG_FILE:-/etc/conf.d/auto-update}"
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
    if [ "$ENABLE_REBOOT" != "yes" ]; then
        log "Reboot erforderlich ($REBOOT_REASON), aber durch ENABLE_REBOOT=\"$ENABLE_REBOOT\" deaktiviert."
    else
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
