package org.froststudios.cryoxide.friends;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import net.minecraft.client.Minecraft;
import net.minecraft.client.User;

/**
 * Talks to the CryoxideMC friends service (the same one the iPhone app uses).
 *
 * <p>Signing in never sends the player's Minecraft token to the service: the service hands out a
 * one-minute server id, the game tells Mojang it is joining that "server" (exactly as it does for
 * any multiplayer server), and the service asks Mojang who joined. The service then gives back a
 * session of its own, good for a day.
 *
 * <p>Every call runs off the game thread; results come back on it.
 */
public final class FriendsService {
	public static final String ADDRESS = "https://cryoxidemc-friends.y25wmbfttz.workers.dev";

	private static final Gson GSON = new Gson();
	private static final HttpClient HTTP = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(10)).build();

	private String session;
	private long sessionUntil;

	/** The last state the service sent: friends, requests, invites, messages. */
	private volatile State state = new State();
	private volatile String lastError;

	public State state() {
		return state;
	}

	public String lastError() {
		return lastError;
	}

	// --- What the service sends back ---

	public static final class State {
		public List<Friend> friends = new ArrayList<>();
		public List<Request> requests = new ArrayList<>();
		public List<Invite> invites = new ArrayList<>();
		public List<Message> messages = new ArrayList<>();
		public String message;
		public String error;
	}

	public static final class Friend {
		public String uuid;
		public String name;
		public boolean online;
		/** "menu", "singleplayer", "server" or "offline". */
		public String status;
		/** The server they're on, if they share it. */
		public String server;
	}

	public static final class Request {
		public String uuid;
		public String name;
	}

	public static final class Invite {
		public String id;
		public String from;
		public String name;
		public String server;
	}

	public static final class Message {
		public String id;
		public String from;
		public String name;
		public String text;
		public long at;
	}

	// --- Calls ---

	/** Where the player is: "menu", "singleplayer" or "server" (with its address, or null). */
	public CompletableFuture<State> presence(String status, String server, boolean share) {
		JsonObject body = new JsonObject();
		body.addProperty("status", status);
		if (server != null) body.addProperty("server", server);
		body.addProperty("share", share);
		return call("/presence", body);
	}

	public CompletableFuture<State> refresh() {
		return call("/state", new JsonObject());
	}

	public CompletableFuture<State> addFriend(String name) {
		return call("/friends/request", with("name", name));
	}

	public CompletableFuture<State> accept(String uuid) {
		return call("/friends/accept", with("uuid", uuid));
	}

	public CompletableFuture<State> decline(String uuid) {
		return call("/friends/decline", with("uuid", uuid));
	}

	public CompletableFuture<State> remove(String uuid) {
		return call("/friends/remove", with("uuid", uuid));
	}

	public CompletableFuture<State> invite(String uuid, String server) {
		JsonObject body = with("uuid", uuid);
		body.addProperty("server", server);
		return call("/invite", body);
	}

	public CompletableFuture<State> clearInvite(String id) {
		return call("/invites/clear", with("id", id));
	}

	public CompletableFuture<State> message(String uuid, String text) {
		JsonObject body = with("uuid", uuid);
		body.addProperty("text", text);
		return call("/message", body);
	}

	/** The messages now shown to the player, so they aren't sent again. */
	public CompletableFuture<State> seen(List<String> ids) {
		JsonObject body = new JsonObject();
		body.add("ids", GSON.toJsonTree(ids));
		return call("/messages/clear", body);
	}

	// --- Plumbing ---

	private static JsonObject with(String key, String value) {
		JsonObject body = new JsonObject();
		body.addProperty(key, value);
		return body;
	}

	private CompletableFuture<State> call(String path, JsonObject body) {
		return CompletableFuture.supplyAsync(() -> {
			try {
				String token = signIn();
				HttpResponse<String> response = post(path, body, token);
				if (response.statusCode() == 401) {
					session = null;
					response = post(path, body, signIn());
				}
				State result = GSON.fromJson(response.body(), State.class);
				if (result == null) result = new State();
				if (response.statusCode() != 200) {
					if (result.error == null) result.error = "The friends service didn't answer (" + response.statusCode() + ").";
					lastError = result.error;
					return result;
				}
				lastError = null;
				if (result.friends != null && !path.equals("/message") && !path.equals("/invite")) state = result;
				return result;
			} catch (Exception e) {
				State failed = new State();
				failed.error = e.getMessage() != null ? e.getMessage() : "Couldn't reach the friends service.";
				lastError = failed.error;
				return failed;
			}
		});
	}

	private synchronized String signIn() throws Exception {
		long now = System.currentTimeMillis() / 1000;
		if (session != null && now < sessionUntil) return session;
		User user = Minecraft.getInstance().getUser();
		HttpResponse<String> challenge = post("/login/challenge", new JsonObject(), null);
		JsonObject c = GSON.fromJson(challenge.body(), JsonObject.class);
		if (challenge.statusCode() != 200 || c == null || !c.has("serverId")) {
			throw new IllegalStateException("The friends service couldn't start a sign-in.");
		}
		// The game's own step for joining a server: Mojang checks this account's token.
		Minecraft.getInstance().services().sessionService()
				.joinServer(user.getProfileId(), user.getAccessToken(), c.get("serverId").getAsString());
		JsonObject joined = new JsonObject();
		joined.addProperty("name", user.getName());
		joined.addProperty("challenge", c.get("challenge").getAsString());
		HttpResponse<String> answer = post("/login/joined", joined, null);
		JsonObject a = GSON.fromJson(answer.body(), JsonObject.class);
		if (answer.statusCode() != 200 || a == null || !a.has("session")) {
			String error = a != null && a.has("error") ? a.get("error").getAsString() : "Sign-in failed.";
			throw new IllegalStateException(error);
		}
		session = a.get("session").getAsString();
		sessionUntil = now + 23 * 60 * 60;
		return session;
	}

	private static HttpResponse<String> post(String path, JsonObject body, String token) throws Exception {
		HttpRequest.Builder request = HttpRequest.newBuilder(URI.create(ADDRESS + path))
				.timeout(Duration.ofSeconds(15))
				.header("Content-Type", "application/json")
				.header("User-Agent", "CryoxideFriends")
				.POST(HttpRequest.BodyPublishers.ofString(GSON.toJson(body)));
		if (token != null) request.header("Authorization", "Bearer " + token);
		return HTTP.send(request.build(), HttpResponse.BodyHandlers.ofString());
	}
}
