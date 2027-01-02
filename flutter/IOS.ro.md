# Instalarea pe iPhone (gratuit, cu SideStore)

Aplicația nu e în App Store. Se instalează cu [SideStore](https://docs.sidestore.io/), cu un Apple ID obișnuit, fără contul plătit de dezvoltator. Versiunea de iPhone e de test și **n-a fost încă încercată pe un iPhone real**.

## Fișierul aplicației

Descarcă [antrenamente-aikido.ipa](https://github.com/CristianVita/training-tracker/releases/download/ios-test-11/antrenamente-aikido.ipa) direct pe iPhone; nu e nevoie de cont GitHub. Istoricul începe din ziua instalării.

## O singură dată

Ai nevoie de: iPhone cu iOS 15 sau mai nou și cu parolă de ecran, un calculator (Windows, macOS sau Linux), un cablu USB, Wi-Fi și un Apple ID.

1. Pe iPhone, instalează **LocalDevVPN** din App Store, deschide-l și apasă „Connect”.
2. Pe calculator, instalează **iloader** (linkul e în [pagina de cerințe SideStore](https://docs.sidestore.io/docs/installation/prerequisites)).
3. Leagă iPhone-ul la calculator, acceptă „Trust”, deschide iloader, intră cu Apple ID-ul, alege telefonul și apasă „Install SideStore (Stable)”.
4. Pe iPhone: Configurări → General → VPN și gestionare dispozitiv → Apple ID-ul tău → „Trust”. Apoi Configurări → Intimitate și securitate → **Mod dezvoltator** (telefonul repornește).
5. Deschide SideStore, intră cu același Apple ID, mergi la „My Apps” și apasă pe „7 DAYS” de lângă SideStore.

Pașii exacți diferă puțin după versiunea de iOS; [ghidul oficial](https://docs.sidestore.io/docs/installation/install) e la zi.

## Instalarea aplicației

1. Pune `antrenamente-aikido.ipa` în aplicația Fișiere de pe iPhone.
2. Cu LocalDevVPN conectat, în SideStore → „My Apps” → **+** → alege fișierul.
3. La prima deschidere, permite notificările.

O versiune nouă se instalează la fel, peste cea veche; datele rămân.

## La fiecare 7 zile

Cu Apple ID gratuit, aplicația expiră după 7 zile și nu se mai deschide până la reînnoire. Cu Wi-Fi și LocalDevVPN pornit, deschide SideStore → „My Apps” → reînnoiește. **Nu șterge aplicația** ca s-o reinstalezi: se pierd datele.

## Ce e diferit față de Android

- iOS nu lasă aplicația să ruleze la o oră fixă, așa că notificările se pregătesc dinainte, pentru următoarele 30 de zile, de fiecare dată când deschizi aplicația sau răspunzi.
- Verificarea calendarului se face tot dinainte, pentru 14 zile. Un eveniment adăugat după ultima deschidere a aplicației nu e văzut.
- Nu există copie automată. Din Setări → „Salvează o copie”, din când în când.
