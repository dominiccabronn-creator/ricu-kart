# Ricu Kart

Joc de curse cu karturi 3D pentru Android, făcut în Godot 4.4: un omagiu adus jocurilor de kart arcade de pe console, cu personaje și piste originale.

## Ce conține (versiunea 0.17.0)

- 9 piloți în 4 clase (Echilibrat, Accelerație, Viteză, Viraj): Ricu, Vulpița, Broscu, Ursu, Pingo, Pisi, Lupu, Bufnița, Crocu; 8 karturi în fiecare cursă
- 18 piste tematice, cu relief și salturi: Plaja Însorită, Templul din Junglă, Vulcanul Fierbinte, Ghețarul Strălucitor (aderență redusă), plus din 0.4:
  - Canionul Roșu — tunel prin stâncă, pod de lemn cu prăpastie de sărit, bolovani care se rostogolesc, gheizer
  - Orașul Neon — traseu în opt pe timp de noapte, cu pasaj suprateran peste propria pistă și tunel luminat
  - Portul Piraților — două poduri pe apă, salt peste o spărtură în ponton, butoaie care traversează pista
  - Pădurea de Toamnă — tunel cu bușteni-pendul, pod de piatră, frunze care cad
  - Mina de Cristale — trei galerii subterane, gheizere, pod de lemn peste abis
  - Mlaștina Bâzâitoare (0.6) — trei poduri de lemn peste mlaștină, salt peste o spărtură, gheizere de gaz, licurici
  - Ruinele Antice (0.6) — porți și coloane de piatră, două tuneluri prin temple, pod de piatră cu prăpastie, bolovani
  - Valea Florilor (0.6) — traseu în opt cu pod de piatră peste propria pistă, râu, tunel prin deal, petale în vânt
  - Castelul Bântuit (0.7) — noapte cu lună, turnuri și ziduri, poartă-tunel, pod mobil peste șanț, pendule
  - Laboratorul Nebun (0.7) — rezervoare cu lichid verde, conducte, trei hale-tunel, ciocane și guri de abur
  - Arena Turbo (0.7) — stadion cu tribune pline, reflectoare, traseu în opt cu pod și sărituri mari
  - Golful Apusului (0.13) — promenadă pe malul mării la apus, felinare, far și corăbii, tunel prin promontoriu, ponton de lemn cu salt peste apă
  - Vârful Aurorei (0.13) — pas de munte înzăpezit noaptea, cu aurora boreală, ninsoare, cabane luminate, tunel de gheață și pod peste prăpastie (aderență redusă)
  - Țara Dulciurilor (0.13) — drum de ciocolată printre acadele, bastonașe și briose, tunel prin tort, pod de napolitană peste râul de ciocolată, bomboane uriașe care se rostogolesc
- Stil grafic „cartoon” inspirat de jocurile clasice de kart: culori saturate, borduri tematice (garduri de lemn, blocuri de piatră, gheață, piatră cu lavă), borduri din piatră în loc de borduri de circuit, cutii de lemn cu „?”, cameră joasă în spatele kartului
- Căzătura în gol te readuce pe pistă după o secundă
- Bordurile de pe marginea drumului fac parte din pistă: poți călca pe ele fără să pierzi viteză (doar vibrează); încetinești numai când atingi delimitarea laterală (gard, blocuri, parapet), iar pierderea depinde de unghiul impactului
- Feedback la condus: vibrații și sunet de „rumble” pe bordură, scântei și sunet de frecare la parapet, urme de cauciuc în drift și la frânare, flăcări de eșapament mai realiste, vibrație la aterizare
- Grafică: texturi cu mipmap-uri și filtrare anizotropă (fără pâlpâire la distanță), MSAA mai bun, frunziș cu margini netezite, umbre mai fine pe setările Echilibrată/Maximă
- Grafică 0.14: apă cu adâncime reală (spumă la mal, apă mică ce lasă să se vadă nisipul), mal umed, lavă cu crăpături și margini incandescente, teren mai fin, umbră moale sub fiecare kart, faruri pe pistele de noapte, tuneluri luminate (cu benzi neon în oraș și laborator), ferestre de oraș realiste, stegulețe care flutură în culorile corecte, iarbă și copaci cu umbrire la bază și nuanțe variate, linii de viteză și pete de poțiune refăcute, fum și flăcări mai naturale
- 0.14.1: conuri de lumină la farurile tuturor karturilor pe pistele de noapte, urme de cauciuc care se estompează treptat, compatibilitate cu telefoanele fără Vulkan (shader de frunziș fără funcții indisponibile în OpenGL, flăcări/plăci turbo/strălucire reglate pentru randarea fără HDR)
- 0.15.0 (stil Crash Nitro Kart): karturi sculptate cu bare de protecție laterale, rezervoare nitro luminoase, eșapamente duble în V cu inele de șoc turbo, vopsea clearcoat cu dungi duble, bordură în șah și Fresnel cartoon, roți late cu inele colorate și butuci încinși la drift, scuturi energetice hexagonale; fructe Wumpa cu gradient lucios și frunze duble, cutii „?” și TNT cu colțare armate, plăci turbo verde-electric cu săgeți animate, rampe cu ghidaje hazard, poartă de start Grand Prix cu lumini și linie în șah; platformă rotativă iluminată în meniu; vitezometru înclinat, turometru curb de power-slide, semafor la start și UI arcade bizotat (păstrând compatibilitatea OpenGL)
- 0.16.0 (muzică melodică, gameplay și grafică extinsă): coloană sonoră complet refăcută la 32 kHz PCM 16-bit fără compresie ADPCM (piese melodice pe 16 măsuri cu pian electric cald, lead cu vibrato, arpegii și ecou sincronizat, plus accelerarea muzicii în ultimul tur); aspirație în siajul rivalilor (TURBO ASPIRAȚIE), acrobații aeriene 360° pe rampe și sărituri (ACROBAȚIE TURBO), turație progresivă la start (SUPER START), bonus de viteză + magnet la fructele Wumpa și coliziuni ponderate între karturi; panouri luminoase cu săgeți în virajele strânse, dâre aerodinamice la eleron, inele aurii pe cutiile „?”, reflexii și catadioptri pe asfalt, siluete de munți la orizont, iluminare în 3 puncte și particule atmosferice pe toate cele 18 teme
- 0.17.0 (grafică arcade și „game feel”, fără schimbări de fizică): borduri vopsite roșu/alb doar în apexul virajelor și uzură de cauciuc pe trasa ideală, stive de anvelope și panouri cu săgeți în virajele strânse, plăci turbo cu LED-uri pulsatorii, munți pe două planuri în ceață atmosferică și nori care se mișcă, bloom HDR selectiv doar pe emisive, lumină de umplere rece din cer; umbre de contact sub cutii, fructe, mine TNT/poțiune, bolovani rostogoliți și repere; vopsea clearcoat cu reflexie de cer și flash colorat la turbo, căști lucioase, volan care se rotește, suspensie vizuală (amortizare la denivelări/aterizări, cabrare la accelerare, picaj la frânare); scântei de drift pe 3 trepte (cyan → portocaliu-auriu → mov/auriu) sincronizate cu turometrul, praf/fum colorat după biom, linii de viteză discrete la viteză maximă; cameră care deschide apexul în viraje, micro-tremur la turbo; HUD cu panouri mai contrastante, gradații pe vitezometru, stea de podium, animații la schimbarea turului/poziției și plăci turbo pe minimapă; setări noi: „Tremur cameră” DA/NU și preset grafic schimbabil live din meniul de pauză (particule, vinietă, umbre și bloom scalate pe Scăzută/Medie/Înaltă/Ultra); efecte de particule reutilizate dintr-un pool (zero alocări în timpul cursei)
- Performanță: decorul e împărțit pe zone și se desenează doar ce e în fața camerei (până la 75% mai puține triunghiuri pe cadru)
- Power slide în stilul kart-urilor clasice: ține DRIFT, bara turbo se umple, apasă TURBO (sau eliberează și reapasă DRIFT) în fereastra portocalie/mov; până la 3 turbo pe viraj, „PERFECT”, rateu dacă aștepți prea mult
- Trepte de foc la eșapament (roșu, portocaliu, albastru), rezerve de turbo care prelungesc viteza, salt turbo la aterizare, turbo la start, plăci de accelerare
- 10 fructe fac armele SUPER (rachetă mai precisă, explozii mai mari, scut și turbo mai lungi)
- 9 obiecte: rachetă cu urmărire, bombă, ladă TNT, poțiune, scut, turbo, Ceasul (încetinește pe toți), Sfera (vânează liderul), Spiritul frunzei (invincibilitate)
- Feedback: vitezometru, bară turbo și rezerve, mesaje PERFECT / RATEU / SALT TURBO, vibrații, piloți animați (se apleacă în viraje, se bucură, amețesc când sunt loviți), podium la final
- Moduri: cursă rapidă, Cupa Fructului, Cupa Aventurii, Cupa Campionilor, Cupa Legendelor, Cupa Nopții și Cupa Stelelor (câte 4 piste, puncte), contra cronometru cu fantomă salvată
- Joystick tactil și butoane, tastatură și gamepad; salvare locală a recordurilor

## Instalare pe telefon

Fiecare commit pe `main` compilează automat APK-ul (GitHub Actions + `barichello/godot-ci`).
Descarcă `ricu-kart.apk` din secțiunea **Releases** și deschide-l pe telefon (permite „instalare din surse necunoscute” pentru browser sau managerul de fișiere).

## Rulare pe calculator

Deschide folderul în Godot 4.4 și apasă F5. Comenzi: săgeți/WASD, Spațiu = drift, C/Shift = turbo, E = obiect, Esc = pauză.

## Licențe

- Cod: MIT
- Sunete motor/derapaj/impact și textura de fum: Kenney Starter Kit Racing (CC0)
- Fonturi: Baloo 2 și Nunito (SIL Open Font License)
- Muzica și celelalte efecte sonore sunt generate de `tools/gen_audio.py`
- Copaci, tufișuri, flori, iarbă și stânci: Quaternius „Ultimate Stylized Nature” (CC0)
- Texturi pentru drum și teren: Poly Haven (CC0)
