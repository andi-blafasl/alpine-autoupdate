# AGENTS.md – Entwicklungsleitfaden für `alpine-autoupdate`

Diese Datei enthält den technischen Kontext, die Architekturvorgaben und strikte Konventionen für KI-Assistenten und Entwickler in der IDE (z. B. Antigravity), um das Projekt konsistent und fehlerfrei weiterzuentwickeln.

## 1. Projektziel & Kontext
`alpine-autoupdate` ist ein leichtgewichtiges Wartungswerkzeug für **Alpine Linux** (primär im klassischen `sys`-Festplattenmodus). Es führt nächtlich automatische Paket-Upgrades (`apk -U upgrade`) durch, erkennt anhand von Kernel-Modulen und `/proc`-Speicher-Mappings veraltete Komponenten und entscheidet selbstständig zwischen:
1. **Gezieltem Dienst-Neustart** via OpenRC (`rc-service <svc> restart`), oder
2. **Vollständigem System-Reboot** (inklusive vorherigem sauberem Stoppen von Docker-Containern), wenn Kernel, `PID 1` oder zentrale Bibliotheken wie `musl` aktualisiert wurden.

## 2. Dateistruktur des Repositories

* `auto-update.sh` – Hauptskript (Zielpfad: `/usr/sbin/auto-update.sh`). Enthält die gesamte Update-, Diskless-Erkennungs- und Neustart-Logik.
* `auto-update.confd` – Standardkonfiguration (Zielpfad: `/etc/conf.d/auto-update`, in `APKBUILD` via `backup="..."` geschützt).
* `zz-auto-update` – Wrapper-Skript für Cron/`run-parts` (Zielpfad: `/etc/periodic/daily/zz-auto-update`). Ruft `auto-update.sh` auf und leitet Ausgaben nach `LOG_FILE` (Standard: `/var/log/auto-update.log`) um.
* `APKBUILD` – Offizieller Alpine-Paketbauplan (`arch="noarch"`) für `abuild`.
* `alpine-autoupdate.post-install` – OpenRC-Hook, der bei der `.apk`-Installation `cgroups` (Runlevel `boot`) und `crond` (Runlevel `default`) aktiviert und startet.
* `.github/workflows/publish-apk.yaml` – GitHub-Actions-Workflow zum Prüfen, Bauen, Signieren und Veröffentlichen des APK-Repositories (`noarch` für alle Alpine-Architekturen) über GitHub Pages.
* `.devcontainer/devcontainer.json` – Entwicklungscontainer-Konfiguration inklusive Linting-Tools (`shellcheck`, `busybox-static`, `shfmt`, `yamllint`, `actionlint`).
* `.gitignore` – Ignorierregeln für lokale Editor- und Temp-Dateien.
* `README.md` – Öffentliche Projektdokumentation für GitHub.

## 3. Strikte Technische Leitplanken (CRITICAL)

Bei jeder Änderung am Code **müssen** folgende Alpine-Linux-Spezifika eingehalten werden:

1. **Reines POSIX-Shell / BusyBox `ash` (`#!/bin/sh`):**
   * **KEINE Bashisms!** Keine Arrays (`arr=()`), kein `[[ ... ]]`, kein `source` (stattdessen `.`), keine `local`-Variablen außerhalb unterstützter `ash`-Konstrukte, kein `pipefail` voraussetzen.
   * Nur Flags und Parameter verwenden, die von **BusyBox** (`grep`, `sed`, `find`, `readlink`, `logger`, `run-parts`) im Standard-Alpine-Basissystem unterstützt werden (keine GNU-Coreutils-Exklusivitäten!).
2. **Dateinamen für `run-parts` (`/etc/periodic/*`):**
   * BusyBox `run-parts` **ignoriert alle Dateien mit einem Punkt (`.`) im Namen**.
   * `zz-auto-update` darf niemals in `.sh` umbenannt werden. Das Präfix `zz-` ist beabsichtigt, damit ein eventueller Reboot erst nach allen anderen täglichen Jobs (z. B. `logrotate`) ausgelöst wird.
3. **Container- und Namespace-Sicherheit:**
   * Beim Scannen von `/proc/[0-9]*/maps` muss zwingend der Mount-Namespace (`/proc/$pid/ns/mnt`) mit `PID 1` (`/proc/1/ns/mnt`) abgeglichen werden. Prozesse innerhalb von Docker-/LXC-Containern dürfen niemals Host-Dienste neu starten.
4. **OpenRC Cgroups Kompatibilität:**
   * Die Dienst-Erkennung aus `/proc/$pid/cgroup` muss sowohl mit `cgroup v2` (`0::/openrc.<svc>` bzw. `0::/<svc>`) als auch `cgroup v1` (`name=openrc:/<svc>`) kompatibel bleiben.
   * Kritische Basis- und Einmal-Dienste (`SKIP_SERVICES`, z. B. `networking`, `cgroups`, `crond`, `modules`, `hwdrivers`) dürfen niemals einzeln per `restart` neu gestartet werden.
5. **Graceful Docker Shutdown:**
   * Vor jedem `/sbin/reboot` muss geprüft werden, ob der Dienst `docker` läuft (`rc-service docker status`), und dieser synchron via `rc-service docker stop` beendet werden, gefolgt von `sync`.

## 4. Workflows für Tests, Linting & Paketbau

Wenn du Änderungen an den Skripten vornimmst, führe nach Möglichkeit folgende Prüfungen durch:

### Syntax- & Statische Analyse
```sh
# POSIX-Syntaxprüfung (Standard-Shell und BusyBox ash)
sh -n auto-update.sh zz-auto-update alpine-autoupdate.post-install
busybox ash -n auto-update.sh zz-auto-update alpine-autoupdate.post-install

# Falls shellcheck in der Umgebung verfügbar ist (strikt auf POSIX sh prüfen):
shellcheck -s sh -e SC1090,SC1091 auto-update.sh zz-auto-update alpine-autoupdate.post-install

# GitHub-Actions-Workflow und YAML prüfen:
actionlint .github/workflows/publish-apk.yaml
yamllint .github/workflows/publish-apk.yaml
```

### APK-Paket aktualisieren (`APKBUILD`)
Wenn sich `auto-update.sh`, `zz-auto-update`, `auto-update.confd` oder `alpine-autoupdate.post-install` inhaltlich ändern:
1. In `APKBUILD` entweder `pkgver` (bei neuen Features/Releases) erhöhen und `pkgrel=0` setzen, oder bei reinen Paket-/Fix-Anpassungen `pkgrel` inkrementieren.
2. Prüfsummen in `APKBUILD` neu generieren, prüfen und Paket bauen (muss als Nicht-Root-User in Gruppe `abuild` laufen):
   ```sh
   abuild checksum
   abuild verify
   abuild -r
   ```

## 5. Typische nächste Ausbauschritte (Backlog / Ideen)

Falls der Nutzer neue Features anfordert, orientiere dich an diesen Architekturmustern:
* **Konfigurationsdatei (`/etc/conf.d/auto-update`):** *(umgesetzt)* – Variablen (`SKIP_SERVICES`, `ENABLE_REBOOT`, `STOP_DOCKER`, `DISKLESS_POLICY`, `LBU_COMMIT`, `LOG_TAG`, `LOG_FILE`) liegen in `auto-update.confd` und sind in `APKBUILD` über `backup="etc/conf.d/auto-update"` geschützt.
* **Diskless-Modus (`lbu`):** *(umgesetzt)* – Mehrstufige Erkennung (`/proc/mounts`, `/proc/cmdline`, `/etc/lbu/lbu.conf`) mit konservativem Standard (`DISKLESS_POLICY="upgrade-only"`) und abgesichertem `lbu commit` vor Reboots.
* **Logrotate-Integration:** Optionale Datei `/etc/logrotate.d/alpine-autoupdate` für `/var/log/auto-update.log`.
* **CI/CD (GitHub Actions):** *(weitgehend umgesetzt)* – Automatisierter `shellcheck`- und `abuild`-Workflow im offiziellen `alpine:latest`-Container mit Deployment als signiertes GitHub-Pages-APK-Repository (`.github/workflows/publish-apk.yaml`). Offen: optionales Tag-Release mit `.apk` als GitHub Release Asset.
