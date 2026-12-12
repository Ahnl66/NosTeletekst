# NOS Teletekst voor Apple TV

Bekijk NOS Teletekst op Apple TV met de Siri Remote. De app opent op pagina 100. Als je de app op de bovenste rij van het tvOS-thuisscherm zet, toont Top Shelf een voorvertoning van nieuwspagina 101. Vanuit de voorvertoning open je die pagina direct in de app.

## Bediening

| Actie | Wat gebeurt er? |
| --- | --- |
| Veeg over het klikvlak | De eerste veeg markeert de eerste paginaverwijzing vanaf linksboven in omgekeerde kleuren. |
| Veeg opnieuw | Links en rechts verplaatsen de markering op dezelfde regel. Omhoog en omlaag gaan naar de eerstvolgende regel met verwijzingen en kiezen daar het nummer dat horizontaal het dichtstbij ligt. |
| Druk op de middenknop | Open de gemarkeerde pagina en sluit de veegmodus. |
| Druk op een pijltje | Blader zoals gebruikelijk met de pijltjestoetsen. Als de veegmodus actief is, sluit die direct. |
| Houd de middenknop een halve seconde ingedrukt | Ga direct naar pagina 100. |
| Druk op Afspelen/Pauze | Open het cijferpaneel en voer een paginanummer van drie cijfers in. |
| Druk op Terug | Ga naar de vorige getoonde pagina. Kwam je daarvandaan via een veegselectie, dan komen ook de oorspronkelijke subpagina en markering terug. Op pagina 100 sluit Terug eerst een eventuele selectie of het cijferpaneel. Daarna ga je naar het thuisscherm. |

De veegmodus selecteert verwijzingen naar pagina’s 100 tot en met 899 in de middelste regels van het scherm. De app controleert de NOS-linkmarkeringen tegen de getoonde tekst en filtert onder meer koerscijfers. Als de linkinformatie ontbreekt of de tekst afwijkt, gebruikt de app de opmaak van de pagina.

Bij ‘Pagina niet gevonden’ keert de app na één seconde terug naar de pagina of subpagina vanwaar je sprong. Met Terug ga je meteen terug.

## Bouwen en installeren

- Vereist tvOS 26.4 of hoger en een Xcode-installatie met een SDK voor tvOS 26.4 of hoger.
- Open `NOS Teletekst.xcodeproj` in Xcode en kies het schema **NOS Teletekst**. Xcode haalt de Swift Package Manager-afhankelijkheden op.
- Kies een Apple TV-simulator of gekoppelde Apple TV en kies **Product → Run**. Stel voor installatie op een fysieke Apple TV zo nodig een ontwikkelteam in bij **Signing & Capabilities** voor de app en de **Top Shelf**-extensie.

De app haalt de Teletekst-weergave op via SSH bij `teletekst.nl`. De linkinformatie en de Top Shelf-voorvertoning komen uit de NOS Teletekst-dienst via HTTPS.

## Changelog

### 12 december 2026

- Veegmodus toegevoegd voor het selecteren van paginaverwijzingen met de Siri Remote. De app gebruikt de NOS-linkmarkeringen en controleert ze tegen de getoonde tekst.
- Terug navigeert door de bezochte pagina’s en kan na een veegselectie ook de subpagina en markering herstellen.
- Lang indrukken van de middenknop opent pagina 100 na een halve seconde.
- Bij een ontbrekende pagina keert de app automatisch terug naar de pagina van vertrek.
- De app toont pagina 100 zodra die binnenkomt. Bij een onderbreking probeert de app opnieuw te verbinden en verschijnt ‘Geen verbinding’ pas na twee seconden.
- Top Shelf draagt de afbeelding rechtstreeks over aan tvOS en kan bij een tijdelijke storing de laatst geladen preview gebruiken, als die nog in de cache staat. De weergave van pagina 101 is 50% breder gemaakt, met dezelfde hoogte.

### 4 december 2026

- Top Shelf met een voorvertoning van pagina 101 en een doorklik naar die pagina toegevoegd.
- Sneltoets naar pagina 100 toegevoegd door de middenknop ingedrukt te houden.

### 3 december 2026

- Weergave in 4:3 verbeterd en de afhandeling van gelijktijdige SSH-taken aangepast.

### 27 april 2026

- Eerste versie van de NOS Teletekst-app voor Apple TV.
