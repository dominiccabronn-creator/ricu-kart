# Ricu Kart

Joc de curse cu karturi 3D pentru Android, făcut în Godot 4.4: un omagiu adus jocurilor de kart arcade de pe console, cu personaje și piste originale.

## Ce conține (versiunea 0.1)

- 6 piloți cu statistici diferite: Ricu, Vulpița, Broscu, Ursu, Pingo, Pisi
- 4 piste tematice, cu relief și salturi: Plaja Însorită, Templul din Junglă, Vulcanul Fierbinte, Ghețarul Strălucitor (aderență redusă)
- Drift cu salt și turbo în trei trepte, turbo la start, plăci de accelerare, 10 fructe pentru viteză maximă
- Obiecte: rachetă cu urmărire, bombă, TNT, scut, turbo, Spiritul frunzei (invincibilitate)
- Moduri: cursă rapidă, Cupa Fructului (4 piste, puncte), contra cronometru cu fantomă salvată
- Joystick tactil și butoane, tastatură și gamepad; salvare locală a recordurilor

## Instalare pe telefon

Fiecare commit pe `main` compilează automat APK-ul (GitHub Actions + `barichello/godot-ci`).
Descarcă `ricu-kart.apk` din secțiunea **Releases** și deschide-l pe telefon (permite „instalare din surse necunoscute” pentru browser sau managerul de fișiere).

## Rulare pe calculator

Deschide folderul în Godot 4.4 și apasă F5. Comenzi: săgeți/WASD, Spațiu = drift, E = obiect, Esc = pauză.

## Licențe

- Cod: MIT
- Sunete motor/derapaj/impact și textura de fum: Kenney Starter Kit Racing (CC0)
- Fonturi: Baloo 2 și Nunito (SIL Open Font License)
- Muzica și celelalte efecte sonore sunt generate de `tools/gen_audio.py`
- Copaci, tufișuri, flori, iarbă și stânci: Quaternius „Ultimate Stylized Nature” (CC0)
- Texturi pentru drum și teren: Poly Haven (CC0)
