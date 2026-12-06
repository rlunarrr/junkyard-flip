#!/usr/bin/env python3
"""Delete one player's saved data (Roblox "Right to Erasure" requests).

Roblox forwards erasure requests to you as messages. When one arrives, run:

    python tools/erase_player.py <universeId> <userId>          # dry run: shows what exists
    python tools/erase_player.py <universeId> <userId> --delete # deletes it

Needs an Open Cloud API key in the ROBLOX_API_KEY environment variable with the
DataStore permissions "Read entry" and "Delete entry" for this experience
(Creator Hub > Open Cloud > API Keys). Keys deleted:
  - PlayerData_v1 / Player_<userId>       (ProfileStore profile, Config/Game.PROFILE_STORE_NAME)
  - ReferralRewards_v1 / Invitee_<userId> (invite reward ledger, Config/Crew.REWARD_LEDGER_STORE)
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

ENTRIES = [
    ("PlayerData_v1", "Player_{user}"),
    ("ReferralRewards_v1", "Invitee_{user}"),
]


def call(method, universe, store, key, api_key):
    query = urllib.parse.urlencode({"datastoreName": store, "entryKey": key})
    url = f"https://apis.roblox.com/datastores/v1/universes/{universe}/standard-datastores/datastore/entries/entry?{query}"
    request = urllib.request.Request(url, method=method, headers={"x-api-key": api_key})
    try:
        with urllib.request.urlopen(request) as response:
            return response.status
    except urllib.error.HTTPError as error:
        return error.code


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2 or not all(a.isdigit() for a in args):
        print(__doc__)
        sys.exit(1)
    universe, user = args
    delete = "--delete" in sys.argv
    api_key = os.environ.get("ROBLOX_API_KEY")
    if not api_key:
        sys.exit("Set ROBLOX_API_KEY first (never paste the key into chat or the repo).")
    for store, pattern in ENTRIES:
        key = pattern.format(user=user)
        status = call("GET", universe, store, key, api_key)
        exists = status == 200
        print(f"{store}/{key}: {'found' if exists else f'not found ({status})'}")
        if exists and delete:
            result = call("DELETE", universe, store, key, api_key)
            print(f"  deleted ({result})" if result in (200, 204) else f"  DELETE FAILED ({result})")
    if not delete:
        print("Dry run. Add --delete to erase.")


if __name__ == "__main__":
    main()
