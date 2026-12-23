#!/usr/bin/env python3
"""Server local fals pentru teste: jocul (HTTPS, 2999) și Riot API (HTTP, 8123).
Utilizare: fake_server.py CERT.pem CHEIE.pem [secunde_până_la_finalul_meciului]"""
import json, ssl, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

START = time.time()
END = float(sys.argv[3]) if len(sys.argv) > 3 else 1e9
ROLES = ["TOP", "JUNGLE", "MIDDLE", "BOTTOM", "UTILITY"]
KEYS = {"Garen": 86, "Vi": 254, "Zed": 238, "Jinx": 222, "Lulu": 117}

def player(champ, team, pos, rid):
    return {"championName": champ, "rawChampionName": "game_character_displayname_" + champ,
            "isBot": False, "position": pos, "team": team, "riotId": rid}

PLAYERS = [player("Ahri", "ORDER", "MIDDLE", "Eu Însumi#EUNE")] + [
    player(c, "CHAOS", r, "" if c == "Lulu" else f"Inamic {c}#EUNE") for c, r in zip(KEYS, ROLES)]

class Base(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def reply(self, body, code=200):
        data = json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Length", str(len(data)))
        self.end_headers(); self.wfile.write(data)

class Live(Base):
    def do_GET(self):
        if time.time() - START > END: return self.reply({}, 404)
        if self.path.endswith("playerlist"): return self.reply(PLAYERS)
        if self.path.endswith("activeplayername"): return self.reply("Eu Însumi#EUNE")
        self.reply({}, 404)

class Riot(Base):
    def do_GET(self):
        print(self.path, flush=True)
        p = self.path
        champ = next((c for c in KEYS if c in p), "Zed")
        if "/accounts/" in p: return self.reply({"puuid": "p-" + champ})
        if "/league/" in p:
            return self.reply([] if champ == "Jinx" else [{"queueType": "RANKED_SOLO_5x5", "tier": "DIAMOND",
                "rank": "IV", "leaguePoints": 33, "wins": 60, "losses": 40}])
        if "/champion-mastery/" in p: return self.reply({"championLevel": 17})
        if "/ids" in p: return self.reply([f"EUN1_{champ}{i}" for i in range(10)])
        i = int(p[-1])
        self.reply({"info": {"gameDuration": 1800, "participants": [{"puuid": "p-" + champ,
            "championId": KEYS[champ] if i < 4 else 1, "kills": 6, "deaths": 3, "assists": 3, "win": i % 2 == 0}]}})

live = ThreadingHTTPServer(("127.0.0.1", 2999), Live)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(sys.argv[1], sys.argv[2])
live.socket = ctx.wrap_socket(live.socket, server_side=True)
threading.Thread(target=live.serve_forever, daemon=True).start()
ThreadingHTTPServer(("127.0.0.1", 8123), Riot).serve_forever()
