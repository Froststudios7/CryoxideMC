# Cryoxide Friends (Fabric mod)

A client-only Fabric mod for Minecraft Java 26.3 that puts the CryoxideMC friends list into the
game: friends online and offline, joining their servers, invites, and messages between friends
across servers. It uses the friends service in `../friends-service`. The Modrinth page text is
in `MODRINTH.md`.

## Build

Needs Java 25 or newer.

```bash
./gradlew build
```

The mod is `build/libs/cryoxide-friends-<version>.jar`. `./gradlew runClient` starts the game
with it (with a test account, which can't sign in to the friends service).

## How it signs in

The service never sees the player's Minecraft token. `/login/challenge` gives a one-minute
server id; the game calls Mojang's `joinServer` with it, as for any multiplayer server;
`/login/joined` asks Mojang's `hasJoined` who that was and returns a day-long session.

## Files

- `CryoxideFriends.java`: start-up, the Friends buttons, the P-key swap, chat commands,
  presence every minute, and showing messages, invites and requests.
- `FriendsService.java`: the friends service calls.
- `FriendsScreen.java`, `MessageScreen.java`: the screens.
- `Join.java`: connecting to a friend's server.
- `Settings.java`: `config/cryoxide-friends.json` (share my server: on or off).
