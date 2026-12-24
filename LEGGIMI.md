# ChiÈ per iPhone

## 1. Prima volta: metti il progetto su GitHub

Crea un repository vuoto chiamato `chi-e-ios` su https://github.com/new, senza README. Se è pubblico le compilazioni sono gratuite. Poi, da questa cartella:

```
git init -b main
git add .
git commit -m "Prima versione"
git remote add origin https://github.com/Regedit86/chi-e-ios.git
git push -u origin main
```

## 2. Scarica l'app

Apri la scheda **Actions** del repository e aspetta la spunta verde. Entra nella build e scarica **ChiE** in fondo alla pagina, poi estrai `ChiE.ipa` dallo zip.

## 3. Installala

1. Installa AltServer sul PC e AltStore sull'iPhone: https://faq.altstore.io
2. Porta `ChiE.ipa` sull'iPhone e aprilo con AltStore.
3. Se richiesto, attiva Impostazioni > Privacy e sicurezza > Modalità sviluppatore.

Con un Apple ID gratuito l'app va rinnovata ogni 7 giorni da AltStore.

## Aggiornamenti

```
git add .
git commit -m "Descrizione"
git push
```
