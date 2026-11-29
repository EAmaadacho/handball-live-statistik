# ADR-007 WebSocket statt Polling

- Status: angenommen, ersetzt [ADR-002](002-polling-statt-websocket.md)
- Datum: 30.11.2026

## Kontext

Zuschauer wie Lisa sollen ein Tor sofort sehen, ohne neu zu laden ([L1](../user-stories.md#l1)). Mit Polling ([ADR-002](002-polling-statt-websocket.md)) fragt jede offene Seite jede Sekunde nach, auch wenn nichts passiert ist. Ein Tor kommt so erst bis zu 1 Sekunde später an, und 30 Zuschauer erzeugen 30 Anfragen pro Sekunde.

## Entscheidung

Jedes Spiel hat einen eigenen Kanal, auf dem die Live-Ansicht horcht: einen WebSocket unter `/games/{gameId}/live`. Beim Verbinden schickt der Server sofort das ganze Spiel, danach nach jeder Änderung des Tickers wieder, z. B. nach dem Tor von Max. Die Nachricht ist dasselbe JSON wie bei `GET /games/{gameId}` (Schema `Game`), so nutzt der Client die vorhandene Umwandlung.

Solange die Uhr nur läuft, schickt der Server nichts. Die Nachricht enthält den Uhrstand, und der Browser zählt bis zur nächsten Nachricht selbst weiter ([ADR-003](003-spieluhr-auf-dem-server.md)). Live-Ansicht und Ticker-Seite horchen beide auf dem Kanal. Die Abfrage mit `?version` und die Antwort 204 sind entfernt.

## Verworfene Alternativen

- **Polling behalten:** einfacher, aber ein Tor kommt verzögert an, und der Server beantwortet ständig Anfragen ohne Neuigkeit.
- **Nur „Version 7 ist neu“ schicken, das Spiel per GET holen:** Die Daten kämen weiter nur über REST, aber pro Änderung wären zwei Wege nötig, und der Uhrstand käme später an.
- **Server-Sent Events:** nur Server → Browser würde reichen, aber shelf und Flutter unterstützen WebSocket direkt mit fertigen Paketen.

## Konsequenzen

- Ein Tor erscheint bei Lisa sofort. Ohne Änderung fließen keine Daten.
- Der WebSocket ist nicht in OpenAPI beschreibbar. Die `api.yaml` beschreibt ihn deshalb im Text, das Nachrichtenformat ist das Schema `Game`.
- Bricht die Verbindung ab, zeigt die Seite „Verbindung unterbrochen“ mit dem letzten Stand und verbindet sich nach 2 Sekunden neu ([L1.1](../user-stories.md#l1-1)).
- Der Server merkt sich pro Spiel die offenen Verbindungen (`LiveChannels`). Nach einem Neustart verbinden sich die Seiten von selbst neu.
