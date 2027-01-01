# Leitplanken: vprinter

**Zweck:** React-Komponente `VirtualPrinter`, ein interaktiver Bondrucker als reine Vorschau (`receipt`, `content` oder `ticket`). Sie steuert keine Hardware und ist kein Kassen- oder Steuersystem.

## Struktur

| Pfad | Inhalt |
| --- | --- |
| `src/` | Quellcode, Typen (`*.d.ts`), Unit-Tests (`*.test.js`) und Demo (`main.jsx`, `demo*`) |
| `lib/` | Gebautes Paket (ESM, CJS, CSS). **Eingecheckt**, weil GitHub-Installationen nicht bauen. Nie von Hand ändern |
| `examples/host/` | Beispiel-App, die das Paket einbindet |
| `benchmarks/` | Messung der Abriss-Animation, Auswertung in `docs/` |
| `scripts/` | `verify.sh` (Gesamtprüfung), `check-package.mjs` (Test des gebauten Pakets) |
| `dist/` | Demo-Build für GitHub Pages, nicht eingecheckt |

## Prüfen

```bash
pnpm install --frozen-lockfile   # einmalig; Node 24+, pnpm 11.19.0
./scripts/verify.sh              # muss mit Exit 0 enden
```

Geprüft werden Unit-Tests (mindestens ein echter Test je Testdatei, 0 fehlgeschlagen oder übersprungen), Paket-Build mit Smoke-Test, Demo-Build, frische Artefakte und ob `lib/` vor und nach dem Build dem Commit entspricht. Logs: `node_modules/.cache/verify/`. Lint und Typecheck sind nicht eingerichtet; Änderungen an `*.d.ts` von Hand prüfen.

## Regeln

- Nach jeder Änderung an `src/` oder Abhängigkeiten `lib/` neu bauen (`pnpm build:lib`) und im selben Commit einchecken.
- Fehlerbehebungen bekommen einen Test, der ohne sie fehlschlägt.
- Neue Abhängigkeiten nur mit Auftrag.

## Tabus

- Kein Push, Merge, Release oder Publish ohne ausdrücklichen Auftrag. Ein Push auf `main` veröffentlicht die Demo.
- Kein `|| true` und keine abgeschwächten oder übersprungenen Prüfungen.
- Kein `rm -rf`; zum Löschen `/usr/bin/trash` verwenden.
- Keine Zugangsdaten oder echten Kundendaten in Code, Beispielen oder Tests.
