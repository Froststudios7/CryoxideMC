package org.froststudios.cryoxide.friends;

import com.mojang.brigadier.arguments.StringArgumentType;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.command.v2.ClientCommandRegistrationCallback;
import net.fabricmc.fabric.api.client.command.v2.ClientCommands;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.fabricmc.fabric.api.client.screen.v1.ScreenEvents;
import net.fabricmc.fabric.api.client.screen.v1.Screens;
import net.minecraft.ChatFormatting;
import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.components.Button;
import net.minecraft.client.gui.components.toasts.SystemToast;
import net.minecraft.client.gui.screens.PauseScreen;
import net.minecraft.client.gui.screens.TitleScreen;
import net.minecraft.client.gui.screens.social.SocialInteractionsScreen;
import net.minecraft.client.multiplayer.ServerData;
import net.minecraft.network.chat.Component;

/**
 * Cryoxide Friends: a friends list for Minecraft Java, shared with CryoxideMC on iPhone. It takes
 * the place of the Social Interactions screen (P) and adds a Friends button to the title and pause
 * screens. Friends see who's online and where, join each other's servers, send invites, and
 * message each other across servers and worlds (/fmsg, /fr).
 */
public final class CryoxideFriends implements ClientModInitializer {
	public static final FriendsService SERVICE = new FriendsService();
	public static final Settings SETTINGS = Settings.load();
	/** What was said with each friend this session (by uuid), for the message screen. */
	public static final Map<String, List<String>> CONVERSATIONS = new ConcurrentHashMap<>();

	private static final SystemToast.SystemToastId TOAST = new SystemToast.SystemToastId();
	private static final int PRESENCE_EVERY = 20 * 60; // ticks
	private static final int POLL_EVERY = 20 * 15;

	private static int ticks = PRESENCE_EVERY - 40;
	private static String lastFrom;
	private static final Set<String> shown = new HashSet<>();

	@Override
	public void onInitializeClient() {
		ClientTickEvents.END_CLIENT_TICK.register(CryoxideFriends::tick);

		ScreenEvents.AFTER_INIT.register((client, screen, width, height) -> {
			if (screen instanceof SocialInteractionsScreen) {
				// P opens our friends list in place of the vanilla one.
				client.execute(() -> client.gui.setScreen(new FriendsScreen(null)));
			} else if (screen instanceof TitleScreen || screen instanceof PauseScreen) {
				Screens.getWidgets(screen).add(Button.builder(Component.literal("Friends"),
						b -> client.gui.setScreen(new FriendsScreen(screen))).bounds(6, 6, 64, 20).build());
			}
		});

		ClientCommandRegistrationCallback.EVENT.register((dispatcher, context) -> {
			dispatcher.register(ClientCommands.literal("friends").executes(c -> {
				Minecraft mc = Minecraft.getInstance();
				mc.execute(() -> mc.gui.setScreen(new FriendsScreen(null)));
				return 1;
			}));
			dispatcher.register(ClientCommands.literal("fmsg")
					.then(ClientCommands.argument("friend", StringArgumentType.word())
							.then(ClientCommands.argument("message", StringArgumentType.greedyString()).executes(c -> {
								send(StringArgumentType.getString(c, "friend"), StringArgumentType.getString(c, "message"));
								return 1;
							}))));
			dispatcher.register(ClientCommands.literal("fr")
					.then(ClientCommands.argument("message", StringArgumentType.greedyString()).executes(c -> {
						if (lastFrom == null) {
							say(Component.literal("No one has messaged you yet.").withStyle(ChatFormatting.GRAY));
						} else {
							send(lastFrom, StringArgumentType.getString(c, "message"));
						}
						return 1;
					})));
			dispatcher.register(ClientCommands.literal("fjoin")
					.then(ClientCommands.argument("friend", StringArgumentType.word()).executes(c -> {
						FriendsService.Friend f = find(StringArgumentType.getString(c, "friend"));
						if (f == null || f.server == null) {
							say(Component.literal("That friend isn't on a server you can join.").withStyle(ChatFormatting.RED));
						} else {
							Minecraft.getInstance().execute(() -> Join.server(f.server));
						}
						return 1;
					})));
			dispatcher.register(ClientCommands.literal("finvite")
					.then(ClientCommands.argument("friend", StringArgumentType.word()).executes(c -> {
						FriendsService.Friend f = find(StringArgumentType.getString(c, "friend"));
						String here = currentServer();
						if (f == null) say(Component.literal("That isn't one of your friends.").withStyle(ChatFormatting.RED));
						else if (here == null) say(Component.literal("Join a server first, then invite friends to it.").withStyle(ChatFormatting.RED));
						else SERVICE.invite(f.uuid, here).thenAccept(s -> report(s, "Invited " + f.name + "."));
						return 1;
					})));
			dispatcher.register(ClientCommands.literal("fadd")
					.then(ClientCommands.argument("name", StringArgumentType.word()).executes(c -> {
						SERVICE.addFriend(StringArgumentType.getString(c, "name")).thenAccept(s -> report(s, null));
						return 1;
					})));
		});
	}

	// --- Each tick: tell the service where we are, and pick up messages and invites ---

	private static void tick(Minecraft mc) {
		ticks++;
		if (ticks % PRESENCE_EVERY == 0) {
			String server = currentServer();
			String status = server != null ? "server" : mc.hasSingleplayerServer() ? "singleplayer" : "menu";
			SERVICE.presence(status, server, SETTINGS.shareServer).thenAccept(s -> mc.execute(() -> deliver(mc, s)));
		} else if (ticks % POLL_EVERY == 0) {
			SERVICE.refresh().thenAccept(s -> mc.execute(() -> deliver(mc, s)));
		}
	}

	/** Shows new messages, invites and requests once each. */
	static void deliver(Minecraft mc, FriendsService.State s) {
		if (s == null || s.friends == null) return;
		List<String> seen = new ArrayList<>();
		for (FriendsService.Message m : s.messages) {
			seen.add(m.id);
			if (!shown.add("m" + m.id)) continue;
			lastFrom = m.name;
			remember(m.from, m.name + ": " + m.text);
			say(Component.literal("[Friend] ").withStyle(ChatFormatting.AQUA)
					.append(Component.literal(m.name + ": ").withStyle(ChatFormatting.WHITE))
					.append(Component.literal(m.text).withStyle(ChatFormatting.GRAY)));
			if (mc.level == null) toast(m.name, m.text);
		}
		if (!seen.isEmpty()) SERVICE.seen(seen);
		for (FriendsService.Invite i : s.invites) {
			if (!shown.add("i" + i.id)) continue;
			toast(i.name + " invited you", i.server);
			say(Component.literal(i.name + " invited you to " + i.server + ". Type /fjoin " + i.name + " or open Friends.")
					.withStyle(ChatFormatting.GREEN));
		}
		for (FriendsService.Request r : s.requests) {
			if (shown.add("r" + r.uuid)) toast("Friend request", r.name + " wants to be friends.");
		}
		if (mc.gui.screen() instanceof FriendsScreen screen) screen.update();
	}

	// --- Helpers ---

	static void send(String name, String text) {
		FriendsService.Friend f = find(name);
		if (f == null) {
			say(Component.literal(name + " isn't one of your friends. Add them with /fadd " + name + ".").withStyle(ChatFormatting.RED));
			return;
		}
		SERVICE.message(f.uuid, text).thenAccept(s -> Minecraft.getInstance().execute(() -> {
			if (s.error != null) {
				say(Component.literal(s.error).withStyle(ChatFormatting.RED));
			} else {
				remember(f.uuid, "You: " + text);
				say(Component.literal("[To " + f.name + "] ").withStyle(ChatFormatting.AQUA)
						.append(Component.literal(text).withStyle(ChatFormatting.GRAY)));
			}
		}));
	}

	static FriendsService.Friend find(String name) {
		for (FriendsService.Friend f : SERVICE.state().friends) {
			if (f.name.equalsIgnoreCase(name)) return f;
		}
		return null;
	}

	static void remember(String uuid, String line) {
		List<String> lines = CONVERSATIONS.computeIfAbsent(uuid, u -> new ArrayList<>());
		synchronized (lines) {
			lines.add(line);
			while (lines.size() > 50) lines.remove(0);
		}
	}

	/** The multiplayer server we're on, or null (singleplayer, LAN, the menus). */
	static String currentServer() {
		Minecraft mc = Minecraft.getInstance();
		ServerData data = mc.getCurrentServer();
		if (data == null || mc.isLocalServer() || data.isLan()) return null;
		return data.ip;
	}

	static void report(FriendsService.State s, String ok) {
		Minecraft.getInstance().execute(() -> {
			if (s.error != null) say(Component.literal(s.error).withStyle(ChatFormatting.RED));
			else if (s.message != null) say(Component.literal(s.message).withStyle(ChatFormatting.GREEN));
			else if (ok != null) say(Component.literal(ok).withStyle(ChatFormatting.GREEN));
		});
	}

	/** A line in chat when in a world; a toast in the menus. */
	static void say(Component line) {
		Minecraft mc = Minecraft.getInstance();
		if (mc.level != null) mc.gui.hud.getChat().addClientSystemMessage(line);
		else toast("Friends", line.getString());
	}

	static void toast(String title, String text) {
		SystemToast.addOrUpdate(Minecraft.getInstance().gui.toastManager(), TOAST, Component.literal(title), Component.literal(text));
	}
}
