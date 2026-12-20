# alpine-autoupdate

Ein schlankes, rein auf BusyBox und OpenRC basierendes Auto-Update-Skript für Alpine Linux (im klassischen `sys`-Festplattenmodus sowie mit konservativer Erkennung für Diskless-/RAM-Installationen). Es aktualisiert nächtlich alle installierten Pakete und entscheidet anschließend automatisch, ob einzelne Dienste neu gestartet werden müssen oder ein kompletter System-Reboot nötig ist.

## Funktionsweise

Das Skript wird täglich über `run-parts` aus `/etc/periodic/daily/zz-auto-update` ausgeführt (durch das `zz-`-Präfix bewusst als letzter Wartungsjob) und durchläuft drei Phasen:

1. **System-Upgrade:** Aktualisiert den Paketindex und spielt alle verfügbaren Updates über `apk -U upgrade` ein.
2. **Reboot-Prüfung (Kernel & Basis-System):**
   * Prüft, ob das Modulverzeichnis des aktuell laufenden Kernels (`/lib/modules/$(uname -r)`) beim Upgrade ersetzt wurde oder ein neueres Kernel-Image unter `/boot/vmlinuz*` liegt.
   * Prüft anhand von `/proc/1/maps`, ob das Init-System (`PID 1`) oder zentrale Systembibliotheken wie `musl` aktualisiert wurden (`(deleted)`-Mappings).
   * Steht ein Reboot an, wird ein laufender Docker-Daemon (`rc-service docker stop`) vorab kontrolliert heruntergefahren, `sync` ausgeführt und die Maschine neu gestartet.
3. **Gezielter Dienst-Neustart (ohne Reboot):**
   * Ist kein Reboot nötig, durchsucht das Skript `/proc/[0-9]*/maps` nach laufenden Prozessen, die noch gelöschte Shared Libraries oder Binärdateien im Speicher halten.
   * Prozesse in abweichenden Mount-Namespaces (z. B. laufende Container) werden ignoriert, um unnötige Host-Restarts zu vermeiden.
   * Über die OpenRC-Control-Groups (`/proc/<pid>/cgroup`) ermittelt das Skript den zugehörigen Dienst und startet ihn via `rc-service <dienst> restart` neu. Kritische Basisdienste (`networking`, `cgroups`, `crond` etc.) werden dabei übersprungen.

Alle Aktionen werden sowohl ins Syslog (`logger -t auto-update`) als auch nach `/var/log/auto-update.log` protokolliert.

## Voraussetzungen

* Alpine Linux im **`sys`-Modus** (reguläre Festplatten-Installation)
* Optional **Diskless-/RAM-Modus (`tmpfs`/`ramfs`)**: wird automatisch erkannt und standardmäßig konservativ behandelt (Paket-Upgrade und Dienst-Neustarts, aber **kein** automatischer Reboot und **kein** `lbu commit`).
* `openrc` und `busybox` (Standard unter Alpine)

## Konfiguration (`/etc/conf.d/auto-update`)

Alle zentralen Parameter können über `/etc/conf.d/auto-update` (im Repo als `auto-update.confd`) überschrieben werden:

* `LOG_TAG` – Syslog-Tag (Standard: `"auto-update"`)
* `LOG_FILE` – Logdatei für `zz-auto-update` (Standard: `"/var/log/auto-update.log"`)
* `SKIP_SERVICES` – Dienste, die nie einzeln per `restart` neu gestartet werden
* `ENABLE_REBOOT` – Automatischen Reboot erlauben (`"yes"` / `"no"`, Standard: `"yes"`)
* `STOP_DOCKER` – Docker vor einem Reboot geordnet stoppen (`"yes"` / `"no"`, Standard: `"yes"`)
* `DISKLESS_POLICY` – Verhalten im Diskless-/`tmpfs`-Modus:
  * `"upgrade-only"` *(Standard, konservativ)*: Pakete aktualisieren und Dienste neu starten, aber kein automatischer Reboot und kein `lbu commit`
  * `"skip"`: Update-Lauf im Diskless-Modus komplett überspringen
  * `"lbu-commit"`: Vor einem Reboot `lbu commit` ausführen (nur bei beschreibbarem `lbu`-Backup; bei Fehler wird der Reboot blockiert)
* `LBU_COMMIT` – Steuerung für `lbu commit` vor Diskless-Reboots (`"auto"` / `"yes"` / `"no"`, Standard: `"auto"`)

*(Hinweis: Im Diskless-Modus wird das Kernel-Image auf einem separaten Boot-Medium durch `apk -U upgrade` in der Regel nicht persistent aktualisiert. Vor Aktivierung von `DISKLESS_POLICY="lbu-commit"` muss daher sichergestellt sein, dass Kernel-Updates z. B. über `update-kernel` persistiert werden.)*

## Installation über das APK-Repository

Das signierte `noarch`-Paket wird über GitHub Pages für alle offiziellen Alpine-Architekturen (`x86_64`, `x86`, `aarch64`, `armv7`, `armhf`, `ppc64le`, `s390x`, `riscv64`, `loongarch64`) bereitgestellt. Bei der Installation aktiviert das enthaltene `post-install`-Skript die Dienste `cgroups` und `crond` automatisch.

```sh
# 1. Öffentlichen Signaturschlüssel direkt von GitHub Pages laden
wget -O /etc/apk/keys/alpine-autoupdate.rsa.pub \
  https://andi-blafasl.github.io/alpine-autoupdate/alpine-autoupdate.rsa.pub

# 2. GitHub-Pages-Repository eintragen (apk ergänzt /<arch> automatisch)
echo "https://andi-blafasl.github.io/alpine-autoupdate" >> /etc/apk/repositories

# 3. Paket installieren
apk update
apk add alpine-autoupdate
```

## Manuelle Installation

Führe die folgenden Schritte als `root` auf dem Zielsystem aus:

### 1. Repository klonen und Skripte installieren

```sh
git clone https://github.com/andi-blafasl/alpine-autoupdate.git
cd alpine-autoupdate

install -Dm700 auto-update.sh /usr/sbin/auto-update.sh
install -Dm755 zz-auto-update /etc/periodic/daily/zz-auto-update
install -Dm644 auto-update.confd /etc/conf.d/auto-update
```

*(Hinweis: Die Datei in `/etc/periodic/daily/` darf keine `.sh`-Endung besitzen, da BusyBox `run-parts` Dateinamen mit Punkten ignoriert.)*

### 2. OpenRC-Cgroups und Cron aktivieren

Damit laufende Prozesse eindeutig ihrem OpenRC-Dienst zugeordnet werden können, muss der Dienst `cgroups` aktiv sein:

```sh
rc-update add cgroups boot
rc-service cgroups start

rc-update add crond default
rc-service crond start
```

### 3. Funktionstest

Prüfe, ob `run-parts` den Job erkennt und ob das Hauptskript fehlerfrei durchläuft:

```sh
run-parts --test /etc/periodic/daily
/usr/sbin/auto-update.sh
```

## Optional: Als eigenes `.apk`-Paket bauen

Im Repository liegt eine fertige `APKBUILD`, mit der sich das Projekt als signiertes Alpine-Paket bauen lässt (als Nicht-Root-Benutzer in der Gruppe `abuild`):

```sh
abuild checksum
abuild -r
```

Bei der Installation des gebauten `.apk`-Pakets aktiviert das enthaltene `post-install`-Skript die Dienste `cgroups` und `crond` automatisch.

## Hinweise für Docker-Hosts

Falls auf dem System Docker-Container mit längeren Stopp-Zeiten (z. B. Datenbanken) laufen, empfiehlt es sich:

* in `/etc/conf.d/docker` den OpenRC-Timeout zu erhöhen (z. B. `DOCKER_RETRY="TERM/120/KILL/15"`),
* in `/etc/docker/daemon.json` ein passendes `"shutdown-timeout": 60` zu setzen,
* Containern eine Restart-Policy wie `--restart unless-stopped` oder `--restart always` zu geben.

## Lizenz

MIT
