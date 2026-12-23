# LaneScout

Când începe un meci de League of Legends, arată divizia, winrate-ul, KDA-ul și măiestria oponentului de lane. Dacă oponentul nu poate fi stabilit sigur (ex. ARAM), arată toți inamicii. Pentru macOS 14+, server EUNE.

## Pornire
1. `./scripts/build-app.sh`, apoi copiază `dist/LaneScout.app` în `/Applications` și deschide-o de acolo. La prima deschidere se activează pornirea la autentificare (se poate opri din meniu). Aplicația stă în bara de meniu (icon țintă).
2. Creează o cheie pe https://developer.riotgames.com și salveaz-o în **Setări**. Cheia de development expiră după 24 de ore; pentru folosire de durată cere o cheie personală.
3. Pune jocul pe **Borderless** sau **Windowed**, ca fereastra să fie vizibilă peste el.

Fereastra se mută trăgând de ea. „Pornește / oprește demo” arată date fictive. După o reconstruire, macOS poate cere din nou acces la cheia din Keychain.

## Ce înseamnă cifrele
- **Rang:** Solo/Duo; Flex doar dacă nu există Solo.
- **Ranked recent:** ultimele 10 meciuri ranked, fără remake-uri. Dacă nu există, ultimele 10 din orice mod („Toate modurile”).
- **Pe campion:** doar meciurile cu acel campion dintre cele 10, nu tot sezonul.
- **KDA:** (kills + assists) / decese.

## Reguli Riot
Aplicația citește doar Live Client Data API (local, oferit de joc), Riot API și Data Dragon. Nu atinge procesul sau memoria jocului, nu injectează, nu capturează ecranul, nu simulează taste și nu folosește LCU API. Jucătorii fără Riot ID vizibil rămân „Ascuns”.

Statisticile despre inamici nu sunt aprobate explicit în regulile Riot, care interzic informațiile despre sesiunea curentă necunoscute anterior jucătorului. Înregistrează produsul în Developer Portal, descrie exact funcția și respectă răspunsul Riot.

## Teste
- `./scripts/test.sh`
- `scripts/fake_server.py` imită jocul și Riot API. Pornește aplicația cu `LANESCOUT_RIOT_URL=http://127.0.0.1:8123`.

---
LaneScout isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games, and all associated properties are trademarks or registered trademarks of Riot Games, Inc.
