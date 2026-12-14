# Gestione Familiare — Android

App Flutter per la gestione delle finanze familiari.

## Funzioni
- Entrate e spese separate tra Contanti e Banca
- Saldo iniziale e finale del mese
- Saldi Contanti/Banca calcolati a fine mese selezionato
- Storico, ricerca, filtri, modifica ed eliminazione movimenti
- Categorie di spesa libere con suggerimenti dalle categorie già usate
- Analisi mensile per categoria
- Backup JSON esportabile e importabile con scelta tra unione e sostituzione
- Backup automatico interno e ripristino in caso di archivio illeggibile
- Salvataggio locale sul dispositivo

## Build Android con GitHub Actions
Il workflow `.github/workflows/build.yml` genera la struttura Android, crea l'icona, esegue l'analisi e compila l'APK release.

In GitHub: **Actions → Build APK → Run workflow**. Al termine scarica l'artifact **gestione-familiare-apk**.
