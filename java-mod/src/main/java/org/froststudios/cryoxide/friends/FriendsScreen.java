package org.froststudios.cryoxide.friends;

import java.util.ArrayList;
import java.util.List;
import net.minecraft.client.gui.GuiGraphicsExtractor;
import net.minecraft.client.gui.components.Button;
import net.minecraft.client.gui.components.EditBox;
import net.minecraft.client.gui.screens.Screen;
import net.minecraft.network.chat.Component;

/**
 * The friends list: requests and invites first, then friends, online ones first, each with what
 * they're doing, and buttons to join, message, invite or remove them. Add a friend by name at the
 * top.
 */
public final class FriendsScreen extends Screen {
	private static final int ROW = 24;
	private static final int WHITE = 0xFFFFFFFF, GRAY = 0xFFA0A0A0, GREEN = 0xFF55FF55, DARK = 0xFF555555;

	private final Screen parent;
	private EditBox name;
	private int page;
	private String note;
	private int noteColor = GRAY;
	private boolean loading = true;

	/** One line of the list. */
	private record Row(String text, String detail, int dot, List<Button> buttons) {}

	private final List<Row> rows = new ArrayList<>();

	public FriendsScreen(Screen parent) {
		super(Component.literal("Friends"));
		this.parent = parent;
	}

	@Override
	protected void init() {
		String typed = name != null ? name.getValue() : "";
		int top = 34;
		name = new EditBox(font, width / 2 - 150, top, 220, 20, Component.literal("Minecraft name"));
		name.setHint(Component.literal("Add a friend by Minecraft name"));
		name.setMaxLength(16);
		name.setValue(typed);
		addRenderableWidget(name);
		addRenderableWidget(Button.builder(Component.literal("Add"), b -> add()).bounds(width / 2 + 74, top, 76, 20).build());

		layoutRows();

		int bottom = height - 28;
		addRenderableWidget(Button.builder(Component.literal("<"), b -> { page--; rebuildWidgets(); })
				.bounds(width / 2 - 154, bottom, 20, 20).build()).active = page > 0;
		addRenderableWidget(Button.builder(Component.literal(">"), b -> { page++; rebuildWidgets(); })
				.bounds(width / 2 - 130, bottom, 20, 20).build()).active = (page + 1) * perPage() < rows.size();
		Button share = Button.builder(shareLabel(), b -> {
			CryoxideFriends.SETTINGS.shareServer = !CryoxideFriends.SETTINGS.shareServer;
			CryoxideFriends.SETTINGS.save();
			b.setMessage(shareLabel());
		}).bounds(width / 2 - 104, bottom, 150, 20).build();
		addRenderableWidget(share);
		addRenderableWidget(Button.builder(Component.literal("Done"), b -> onClose()).bounds(width / 2 + 54, bottom, 100, 20).build());

		if (loading) {
			loading = false;
			CryoxideFriends.SERVICE.refresh().thenAccept(s -> minecraft.execute(() -> {
				if (s.error != null) setNote(s.error, 0xFFFF5555);
				CryoxideFriends.deliver(minecraft, s);
				update();
			}));
		}
	}

	private static Component shareLabel() {
		return Component.literal(CryoxideFriends.SETTINGS.shareServer ? "Show my server: On" : "Show my server: Off");
	}

	private int perPage() {
		return Math.max(1, (height - 34 - 28 - 34) / ROW);
	}

	/** New state from the service: redraw the list. */
	void update() {
		rebuildWidgets();
	}

	private void layoutRows() {
		rows.clear();
		FriendsService.State s = CryoxideFriends.SERVICE.state();
		String here = CryoxideFriends.currentServer();
		for (FriendsService.Request r : s.requests) {
			rows.add(new Row(r.name, "wants to be friends", GREEN, List.of(
					button("Accept", 56, () -> act(CryoxideFriends.SERVICE.accept(r.uuid), "You and " + r.name + " are friends.")),
					button("Decline", 56, () -> act(CryoxideFriends.SERVICE.decline(r.uuid), null)))));
		}
		for (FriendsService.Invite i : s.invites) {
			rows.add(new Row(i.name, "invited you to " + i.server, GREEN, List.of(
					button("Join", 56, () -> Join.server(i.server)),
					button("Dismiss", 56, () -> act(CryoxideFriends.SERVICE.clearInvite(i.id), null)))));
		}
		for (FriendsService.Friend f : s.friends) {
			List<Button> buttons = new ArrayList<>();
			if (f.server != null) buttons.add(button("Join", 40, () -> Join.server(f.server)));
			buttons.add(button("Message", 56, () -> minecraft.gui.setScreen(new MessageScreen(this, f))));
			if (here != null && f.online) {
				buttons.add(button("Invite", 44, () -> act(CryoxideFriends.SERVICE.invite(f.uuid, here), "Invited " + f.name + ".")));
			}
			buttons.add(button("Remove", 50, () -> act(CryoxideFriends.SERVICE.remove(f.uuid), "Removed " + f.name + ".")));
			rows.add(new Row(f.name, describe(f), f.online ? GREEN : DARK, buttons));
		}
		int pages = Math.max(1, (rows.size() + perPage() - 1) / perPage());
		page = Math.max(0, Math.min(page, pages - 1));

		int y = 64;
		int right = width / 2 + 154;
		for (int i = page * perPage(); i < Math.min(rows.size(), (page + 1) * perPage()); i++) {
			int x = right;
			List<Button> buttons = rows.get(i).buttons();
			for (int b = buttons.size() - 1; b >= 0; b--) {
				Button button = buttons.get(b);
				x -= button.getWidth() + 2;
				button.setX(x);
				button.setY(y + 2);
				addRenderableWidget(button);
			}
			y += ROW;
		}
	}

	private static String describe(FriendsService.Friend f) {
		if (!f.online) return "Offline";
		return switch (f.status) {
			case "server" -> f.server != null ? "Playing on " + f.server : "Playing on a server";
			case "singleplayer" -> "Playing singleplayer";
			default -> "Online";
		};
	}

	private Button button(String label, int w, Runnable action) {
		return Button.builder(Component.literal(label), b -> action.run()).bounds(0, 0, w, 20).build();
	}

	private void act(java.util.concurrent.CompletableFuture<FriendsService.State> call, String ok) {
		call.thenAccept(s -> minecraft.execute(() -> {
			if (s.error != null) setNote(s.error, 0xFFFF5555);
			else setNote(s.message != null ? s.message : ok, GREEN);
			update();
		}));
	}

	private void add() {
		String typed = name.getValue().trim();
		if (typed.isEmpty()) return;
		setNote("Sending a request to " + typed + "...", GRAY);
		act(CryoxideFriends.SERVICE.addFriend(typed), null);
		name.setValue("");
	}

	private void setNote(String text, int color) {
		note = text;
		noteColor = color;
	}

	@Override
	public void extractRenderState(GuiGraphicsExtractor g, int mouseX, int mouseY, float delta) {
		super.extractRenderState(g, mouseX, mouseY, delta);
		g.centeredText(font, title, width / 2, 14, WHITE);
		int left = width / 2 - 154;
		int y = 64;
		if (rows.isEmpty()) {
			String empty = CryoxideFriends.SERVICE.lastError() != null ? CryoxideFriends.SERVICE.lastError()
					: "No friends yet. Add someone by their Minecraft name above.";
			g.centeredText(font, Component.literal(empty), width / 2, y + 8, GRAY);
		}
		for (int i = page * perPage(); i < Math.min(rows.size(), (page + 1) * perPage()); i++) {
			Row row = rows.get(i);
			g.fill(left, y + 9, left + 5, y + 14, row.dot());
			g.text(font, row.text(), left + 10, y + 3, WHITE, true);
			g.text(font, row.detail(), left + 10, y + 13, GRAY, false);
			y += ROW;
		}
		if (note != null) g.centeredText(font, Component.literal(note), width / 2, height - 42, noteColor);
	}

	@Override
	public void onClose() {
		minecraft.gui.setScreen(parent);
	}
}
