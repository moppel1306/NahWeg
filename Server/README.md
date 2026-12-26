# NahWeg-Server

Überwacht Verbindungen, zu denen in der App Mitteilungen eingeschaltet sind, und meldet Verspätungen, Gleiswechsel,
Ausfälle und gefährdete Anschlüsse per Push, auch bei geschlossener App.

Die Erinnerungen an Aufbruch, Umstieg und Ausstieg plant weiterhin das iPhone selbst. Fällt der Server aus, prüft die
App ab dem nächsten Öffnen wieder selbst.

## 1. Server starten (geht ohne Apple-Konto)

### Mit Home Assistant

Voraussetzungen: Home Assistant OS auf einem 64-Bit-PC (amd64) und Fernzugriff über HTTPS, zum Beispiel über Home
Assistant Cloud. Dieses Repository und das Paket `nahweg-push` auf GitHub müssen öffentlich sein.

1. **Einstellungen → Apps → App-Store → ⋮ → Repositorys**: `https://github.com/moppel1306/NahWeg` hinzufügen.
2. **NahWeg-Server** installieren und starten. **Beim Booten starten** und **Watchdog** einschalten.
3. Im Marketplace (HACS) dieselbe Adresse als benutzerdefiniertes Repository vom Typ **Integration** hinzufügen,
   **NahWeg** herunterladen. Home Assistant nur neu starten, falls der Marketplace es verlangt.
4. **Einstellungen → Geräte & Dienste → Integration hinzufügen → NahWeg**, die vorgegebene Adresse bestätigen.

Die Push-Adresse lautet dann `https://<adresse-von-home-assistant>/api/nahweg`. Unter `…/api/nahweg/health` antwortet
der Server mit `ok, ohne Apple-Schlüssel`.

Die Integration gibt nur diese Prüfung und das An- und Abmelden von Verbindungen ohne Anmeldung nach außen frei, sonst
nichts von Home Assistant.

### Ohne Home Assistant

Voraussetzungen: ein dauerhaft laufender Rechner mit Docker, eine Domain, die auf ihn zeigt, und offene Ports 80 und 443.
Zum Bauen sollte er mindestens 4 GB Arbeitsspeicher haben.

```bash
cd Server
cp .env.example .env    # DOMAIN eintragen
docker compose up -d --build
```

Die Push-Adresse ist `https://<deine-domain>`. Gibt es schon einen Reverse-Proxy oder Tunnel mit HTTPS, den Dienst
`caddy` weglassen und Port 8080 dorthin leiten.

## 2. Sobald der Apple-Entwicklerzugang aktiv ist

1. Auf [developer.apple.com](https://developer.apple.com/account/resources/authkeys/list) unter **Keys** einen Schlüssel
   mit **Apple Push Notifications service (APNs)** anlegen, für Sandbox und Production. Die Datei lässt sich nur einmal
   laden. Nie in Git einchecken.
2. Schlüssel hinterlegen:
   - **Home Assistant:** in der App **NahWeg-Server** unter **Konfiguration** Team-ID, Schlüssel-ID und den Inhalt der
     `.p8`-Datei eintragen, speichern und die App neu starten.
   - **Docker:** die Datei als `Server/keys/AuthKey.p8` ablegen, lesbar für Benutzer 1000. `APNS_KEY_ID` und
     `APNS_TEAM_ID` in `.env` eintragen, dann `docker compose up -d`.

   Die Prüfadresse antwortet jetzt mit `ok`.
3. In Xcode: Target **NahWeg → Signing & Capabilities**, das bezahlte Team wählen, **+ Capability → Push Notifications**.
   Ein kostenloses Konto darf keine Apps mit Push signieren.
4. App auf dem iPhone starten und unter **Info → Eigener Push-Server** die Push-Adresse eintragen.
5. Mitteilungen zu einer Verbindung einschalten. Steht darunter „meldet dir der NahWeg-Server“, ist alles verbunden.

## Einstellungen

| Variable | Bedeutung | Vorgabe |
| --- | --- | --- |
| `APNS_KEY_ID`, `APNS_TEAM_ID` | Schlüssel- und Team-ID | ohne: nur Protokoll |
| `APNS_KEY_FILE` oder `APNS_KEY` | Schlüssel als Datei oder Text | |
| `APNS_TOPIC` | Bundle-ID der App | `io.github.moppel1306.NahWeg` |
| `MAX_JOURNEYS` | gleichzeitig überwachte Verbindungen | 100 |
| `PORT`, `DATA_DIR` | Port und Speicherort | 8080, `data` (im Container `/data`) |

In Home Assistant stehen die drei Apple-Angaben unter **Konfiguration**.

Neue Version für Home Assistant: `version` in `homeassistant/nahweg_server/config.yaml` erhöhen. GitHub baut das Abbild
dann selbst.

## Daten und Abfragen

- Gespeichert werden nur die Verbindung (mit Start und Ziel), der Vorlauf und die Gerätekennung für Mitteilungen.
  Gelöscht wird beim Ausschalten, sonst 15 Minuten nach der Ankunft oder wenn Apple das Gerät nicht mehr kennt.
- Abgefragt wird Transitous ab einer Stunde vor dem Aufbruch jede Minute, ab drei Stunden alle fünf Minuten, davor
  höchstens stündlich. Vor einer Veröffentlichung mit Transitous abstimmen und `MAX_JOURNEYS` danach richten.
