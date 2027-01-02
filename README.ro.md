# Tracker antrenamente

*[English](README.md) · Română*

Aplicație care ține evidența prezenței la antrenamente, în loc de un tabel completat manual. După fiecare antrenament telefonul te întreabă dacă ai fost, iar răspunsul rămâne salvat într-un calendar cu statistici.

Ideea din spate, indiferent de sport: **să-ți amintească ea, proactiv, și să țină evidența în calendar**, ca să te organizezi mai ușor.

Pe telefon se numește **Tracker antrenamente**. Scrisă cu ajutorul AI (Claude), pornind de la cerințele autorului.

| | Android | iPhone |
|---|---|---|
| Stadiu | folosită zilnic | versiune de test, **încă neîncercată pe un iPhone real** |
| Descărcare | release-ul marcat **Latest** | cel mai nou release `ios-test`, după [ghid](flutter/IOS.ro.md) |

## Ce face

- **Mai multe sporturi**, fiecare cu zilele, orele, istoricul și statisticile lui. O schimbare de program se aplică de la data aleasă, fără să rescrie trecutul.
- **Te întreabă, nu trebuie să-ți amintești tu.** După fiecare antrenament primești o notificare la care răspunzi direct. Zilele fără răspuns rămân deschise și te întreabă din nou la ora din Setări.
- **Răspunsuri:** am fost, n-am fost sau nu s-a ținut (anulat; nu intră în statistici).
- **Se uită în calendarul tău**, dacă vrei (inclusiv Google Calendar): când ai alt eveniment în timpul antrenamentului, te întreabă cu o oră înainte dacă mai mergi.
- **Antrenamente suprapuse:** cu o oră înainte te întreabă la care mergi, iar la celălalt trece „N-am fost”.
- **Evenimente** pe o zi sau pe un interval, cu numele ales de tine; **evenimentele importante** (un examen, un concurs) sunt aurii în calendar.
- **Vacanță:** marchezi o dată intervalul și nu mai ești întrebat despre zilele lui.
- **Arhivare și reluare** a unui sport. Pauza nu se numără niciodată împotriva ta: apare separat, iar la revenire primești un bun venit.
- **Calendar colorat** și statistici pe lună și pe an, „prezențe / total”. Procentul se calculează doar din zilele cu răspuns.
- **Copii de siguranță:** manuale sau automate, o dată pe săptămână, într-un fișier ales de tine, de exemplu pe Google Drive (doar Android).

Datele rămân pe telefon. Aplicația nu are server, cont sau acces propriu la internet. Vezi [politica de confidențialitate](PRIVACY.md).

Notificările pot întârzia (până la o oră) din cauza economisirii bateriei. O întrebare din calendar care ar ajunge după începutul antrenamentului nu se mai trimite.

## Instalare pe Android

1. Descarcă fișierul `.apk` de la release-ul marcat **Latest**.
2. Deschide-l pe telefon și permite instalarea din „surse necunoscute”, dacă întreabă.
3. La prima pornire, permite notificările.
4. Recomandat: scoate aplicația de la optimizarea bateriei.

Necesită Android 7.0 sau mai nou. Pentru actualizări automate, adaugă `https://github.com/CristianVita/training-tracker` în [Obtainium](https://github.com/ImranR98/Obtainium).

O instalare nouă pornește cu istoricul gol, din ziua instalării.

## Mutarea din aplicația veche (v1.4 și mai vechi)

Aplicația nouă se instalează **lângă** cea veche și nu îi preia singură datele.

1. În aplicația veche: **Setări** → **Salvează o copie**.
2. Instalează APK-ul nou.
3. În aplicația nouă: **Setări** → **Restaurează dintr-o copie** și alege fișierul.
4. Verifică în calendar și în statistici că totul e la locul lui.
5. Pune din nou ora întrebării și, dacă le foloseai, pornește verificarea calendarului și copia automată.
6. Dezinstalează aplicația veche, ca să nu fii întrebat de două ori.

Dacă folosești Obtainium, adaugă din nou repo-ul după pasul 6, pentru că Android o vede ca pe altă aplicație.

## Codul

Aplicația e scrisă în Flutter, în [`flutter/`](flutter/):

```
cd flutter
flutter test
flutter build apk --release
```

Folderul `app/` păstrează aplicația veche, în Kotlin, care nu mai e dezvoltată.
