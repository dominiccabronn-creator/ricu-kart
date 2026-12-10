# Ricu Kart

Joc de curse cu karturi 3D pentru Android, făcut în Godot 4.4: un omagiu adus jocurilor de kart arcade de pe console, cu personaje și piste originale.

## Ce conține (versiunea 0.6)

- 6 piloți cu statistici diferite: Ricu, Vulpița, Broscu, Ursu, Pingo, Pisi
- 12 piste tematice, cu relief și salturi: Plaja Însorită, Templul din Junglă, Vulcanul Fierbinte, Ghețarul Strălucitor (aderență redusă), plus din 0.4:
  - Canionul Roșu — tunel prin stâncă, pod de lemn cu prăpastie de sărit, bolovani care se rostogolesc, gheizer
  - Orașul Neon — traseu în opt pe timp de noapte, cu pasaj suprateran peste propria pistă și tunel luminat
  - Portul Piraților — două poduri pe apă, salt peste o spărtură în ponton, butoaie care traversează pista
  - Pădurea de Toamnă — tunel cu bușteni-pendul, pod de piatră, frunze care cad
  - Mina de Cristale — trei galerii subterane, gheizere, pod de lemn peste abis
  - Mlaștina Bâzâitoare (0.6) — trei poduri de lemn peste mlaștină, salt peste o spărtură, gheizere de gaz, licurici
  - Ruinele Antice (0.6) — porți și coloane de piatră, două tuneluri prin temple, pod de piatră cu prăpastie, bolovani
  - Valea Florilor (0.6) — traseu în opt cu pod de piatră peste propria pistă, râu, tunel prin deal, petale în vânt
- Stil grafic „cartoon” inspirat de jocurile clasice de kart: culori saturate, borduri tematice (garduri de lemn, blocuri de piatră, gheață, piatră cu lavă), borduri din piatră în loc de borduri de circuit, cutii de lemn cu „?”, cameră joasă în spatele kartului
- Căzătura în gol te readuce pe pistă după o secundă
- Drift cu salt și turbo în trei trepte, turbo la start, plăci de accelerare, 10 fructe pentru viteză maximă
- Obiecte: rachetă cu urmărire, bombă, TNT, scut, turbo, Spiritul frunzei (invincibilitate)
- Moduri: cursă rapidă, Cupa Fructului, Cupa Aventurii, Cupa Campionilor și Cupa Legendelor (câte 4 piste, puncte), contra cronometru cu fantomă salvată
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
