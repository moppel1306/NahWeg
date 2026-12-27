# D-TicketPlaner

Im Code, im Repository und in Home Assistant heißt das Projekt weiterhin NahWeg.

iPhone-App, die zwischen zwei Punkten die schnellste Verbindung findet, die mit dem Deutschlandticket fahrbar ist.

## Funktionen (Version 0.1)

- Start und Ziel als Haltestelle, Adresse oder Ort
- Aktueller Standort als Startort
- Start und Ziel auf der Karte wählen, mit Haltestellen in der Nähe
- Häufig gewählte Orte ohne Tippen auswählen
- Lieblingsstrecken mit einem Tipp suchen, auch als Rückweg
- Suche ab jetzt, nach Abfahrt oder nach Ankunft
- Nur Nah- und Regionalverkehr: RE, RB, S-Bahn, U-Bahn, Tram, Bus, Fähre
- Bezieht Haltestellen im Umkreis von Start und Ziel ein (zu Fuß bis 5 km, mit dem Rad bis 10 km)
- Verbindungen mit langer Wartezeit an einem Umstieg werden ausgeblendet, die Grenze ist einstellbar (Vorgabe 60 Minuten)
- Sortierung nach Reisezeit, Ankunft (bzw. Abfahrt) oder Umstiegen
- Details mit Gleisen und Zwischenhalten
- Echtzeit, soweit verfügbar: Verspätungen, Ausfälle, Gleiswechsel, gefährdete Anschlüsse und Störungsmeldungen, in den Details jede Minute aktualisiert
- Fußweg-Navigation zu Haltestellen und zum Ziel in Apple Karten
- Mitteilungen zu einer Verbindung: Aufbruch, Umstieg, Ausstieg, Verspätung, Gleiswechsel, Ausfall
- Vorbereitet: Push-Mitteilungen über einen eigenen Server, auch bei geschlossener App ([Einrichtung](Server/README.md))
- Hinweis „Ticket prüfen“ bei Fahrten über die Grenze, Fähren, Standseilbahnen und unbekannten Zuggattungen

## Auf dem iPhone installieren

Voraussetzungen: ein Mac mit **Xcode 26 oder neuer** und ein iPhone mit **iOS 26 oder neuer**.

1. `NahWeg.xcodeproj` in Xcode öffnen.
2. Falls Xcode danach fragt: unter **Signing & Capabilities** dein **Team** auswählen.
3. iPhone oder Simulator als Ziel wählen und auf ▶︎ klicken.

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `NahWeg/` | Oberfläche (SwiftUI) |
| `NahWegKit/` | Fahrplanabfrage, Ticketregeln und Sortierung, mit Tests |
| `Server/` | Push-Server, nutzt dieselbe Logik aus `NahWegKit` |
| `homeassistant/`, `custom_components/` | Push-Server als Home-Assistant-App samt Weiterleitung |
| `Design/` | App-Icon als SVG |

Tests: `cd NahWegKit && swift test`, ebenso in `Server/`

Was als gültig zählt, steht in `NahWegKit/Sources/NahWegKit/TicketRules.swift`. Die Regel ist bewusst streng:
Fernverkehr fällt heraus, außer IC auf Abschnitten, die in den Fahrplandaten für Nahverkehrstickets freigegeben sind
(Betreiber „DB Fernverkehr (Codesharing)“, Stand Dezember 2026: Bremen–Emden/Norddeich, Dresden–Chemnitz, Stuttgart–Singen–Konstanz).

## Fahrplandaten

Die Daten kommen von [Transitous](https://transitous.org). Die [Nutzungsregeln](https://transitous.org/api/) gelten auch für diese App:

- Der gesamte Quellcode ist öffentlich und steht unter einer Open-Source-Lizenz.
- Keine kommerzielle Nutzung: kein Verkaufspreis, keine Werbung, keine In-App-Käufe.
- Jede Anfrage nennt App, Version und Kontakt (`contactURL` in `NahWeg/App/AppConfig.swift`).
- Die Quellen sind in der App verlinkt.
- Bei vielen Nutzern oder mehr als 720 Verbindungssuchen in 24 Stunden vorher mit Transitous abstimmen.

## Vor der Veröffentlichung im App Store

- [ ] Repository öffentlich stellen
- [ ] Erwartete Nutzung mit Transitous abstimmen
- [ ] Datenschutzerklärung veröffentlichen und die Angaben in App Store Connect ausfüllen (auch den Standort, der an Transitous geht, sowie Verbindung und Gerätekennung auf dem Push-Server)

Lizenz: [MIT](LICENSE). Grenzverlauf: Natural Earth (gemeinfrei).
