# NahWeg-Server

Überwacht Verbindungen, zu denen in der App Mitteilungen eingeschaltet sind, und meldet Verspätungen, Gleiswechsel,
Ausfälle und gefährdete Anschlüsse per Push, auch bei geschlossener App.

Die Erinnerungen an Aufbruch, Umstieg und Ausstieg plant weiterhin das iPhone selbst. Fällt der Server aus, prüft die
App ab dem nächsten Öffnen wieder selbst.

## 1. Server starten (geht ohne Apple-Konto)

Voraussetzungen: ein dauerhaft laufender Rechner mit Docker, eine Domain, die auf ihn zeigt, und offene Ports 80 und 443.
Zum Bauen sollte er mindestens 4 GB Arbeitsspeicher haben.

```bash
cd Server
cp .env.example .env    # DOMAIN eintragen
docker compose up -d --build
```

`https://<deine-domain>/health` antwortet mit `ok, ohne Apple-Schlüssel`. Bis der Schlüssel da ist, stehen Meldungen nur
im Protokoll (`docker compose logs server`).

Gibt es schon einen Reverse-Proxy oder Tunnel mit HTTPS, den Dienst `caddy` weglassen und Port 8080 dorthin leiten.

## 2. Sobald der Apple-Entwicklerzugang aktiv ist

1. Auf [developer.apple.com](https://developer.apple.com/account/resources/authkeys/list) unter **Keys** einen Schlüssel
   mit **Apple Push Notifications service (APNs)** anlegen, für Sandbox und Production. Die Datei lässt sich nur einmal
   laden.
2. Die Datei als `Server/keys/AuthKey.p8` auf den Server legen, lesbar für Benutzer 1000. Nie in Git einchecken.
3. `APNS_KEY_ID` (steht beim Schlüssel) und `APNS_TEAM_ID` (unter **Membership**) in `.env` eintragen, dann
   `docker compose up -d`. `/health` antwortet jetzt mit `ok`.
4. In Xcode: Target **NahWeg → Signing & Capabilities**, das bezahlte Team wählen, **+ Capability → Push Notifications**.
5. In `NahWeg/App/AppConfig.swift` bei `pushServer` die Adresse eintragen:
   `static let pushServer = URL(string: "https://<deine-domain>")`
6. App auf dem iPhone starten und Mitteilungen zu einer Verbindung einschalten. Steht darunter „meldet dir der
   NahWeg-Server“, ist die Anmeldung angekommen.

Schritte 4 und 5 erst mit bezahltem Zugang: Ein kostenloses Konto darf keine Apps mit Push signieren.

## Einstellungen

| Variable | Bedeutung | Vorgabe |
| --- | --- | --- |
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_KEY_FILE` | Apple-Schlüssel | ohne: nur Protokoll |
| `APNS_TOPIC` | Bundle-ID der App | `io.github.moppel1306.NahWeg` |
| `MAX_JOURNEYS` | gleichzeitig überwachte Verbindungen | 100 |
| `PORT`, `DATA_DIR` | Port und Speicherort | 8080, `data` (im Container `/data`) |

## Daten und Abfragen

- Gespeichert werden nur die Verbindung (mit Start und Ziel), der Vorlauf und die Gerätekennung für Mitteilungen.
  Gelöscht wird beim Ausschalten, sonst 15 Minuten nach der Ankunft oder wenn Apple das Gerät nicht mehr kennt.
- Abgefragt wird Transitous ab einer Stunde vor dem Aufbruch jede Minute, ab drei Stunden alle fünf Minuten, davor
  höchstens stündlich. Vor einer Veröffentlichung mit Transitous abstimmen und `MAX_JOURNEYS` danach richten.
