package org.froststudios.cryoxide.friends;

import java.util.List;
import net.minecraft.client.gui.GuiGraphicsExtractor;
import net.minecraft.client.gui.components.Button;
import net.minecraft.client.gui.components.EditBox;
import net.minecraft.client.gui.screens.Screen;
import net.minecraft.client.input.KeyEvent;
import net.minecraft.network.chat.Component;

/** Messaging one friend: this session's conversation, and a box to write in. */
final class MessageScreen extends Screen {
	private final Screen parent;
	private final FriendsService.Friend friend;
	private EditBox box;

	MessageScreen(Screen parent, FriendsService.Friend friend) {
		super(Component.literal("Message " + friend.name));
		this.parent = parent;
		this.friend = friend;
	}

	@Override
	protected void init() {
		box = new EditBox(font, width / 2 - 154, height - 52, 250, 20, Component.literal("Message"));
		box.setMaxLength(256);
		box.setHint(Component.literal("Write to " + friend.name));
		addRenderableWidget(box);
		setInitialFocus(box);
		addRenderableWidget(Button.builder(Component.literal("Send"), b -> send()).bounds(width / 2 + 100, height - 52, 54, 20).build());
		addRenderableWidget(Button.builder(Component.literal("Back"), b -> onClose()).bounds(width / 2 - 50, height - 26, 100, 20).build());
	}

	private void send() {
		String text = box.getValue().trim();
		if (text.isEmpty()) return;
		CryoxideFriends.send(friend.name, text);
		box.setValue("");
	}

	@Override
	public boolean keyPressed(KeyEvent event) {
		if (event.isConfirmation()) {
			send();
			return true;
		}
		return super.keyPressed(event);
	}

	@Override
	public void extractRenderState(GuiGraphicsExtractor g, int mouseX, int mouseY, float delta) {
		super.extractRenderState(g, mouseX, mouseY, delta);
		g.centeredText(font, title, width / 2, 14, 0xFFFFFFFF);
		String where = friend.online ? (friend.server != null ? "On " + friend.server : "Online") : "Offline: they'll see it when they're back today";
		g.centeredText(font, Component.literal(where), width / 2, 26, friend.online ? 0xFF55FF55 : 0xFFA0A0A0);
		List<String> lines = CryoxideFriends.CONVERSATIONS.getOrDefault(friend.uuid, List.of());
		int y = height - 64;
		synchronized (lines) {
			for (int i = lines.size() - 1; i >= 0 && y > 44; i--) {
				String line = lines.get(i);
				g.text(font, line, width / 2 - 154, y, line.startsWith("You: ") ? 0xFFA0A0A0 : 0xFFFFFFFF, false);
				y -= 11;
			}
		}
	}

	@Override
	public void onClose() {
		minecraft.gui.setScreen(parent);
	}
}
