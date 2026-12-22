package org.froststudios.cryoxide.friends;

import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.screens.ConnectScreen;
import net.minecraft.client.gui.screens.TitleScreen;
import net.minecraft.client.multiplayer.ServerData;
import net.minecraft.client.multiplayer.resolver.ServerAddress;

/** Joining a friend's server: leaves the current world first, as the server list does. */
final class Join {
	private Join() {}

	static void server(String address) {
		Minecraft mc = Minecraft.getInstance();
		if (!ServerAddress.isValidAddress(address)) return;
		if (mc.level != null) mc.disconnectWithProgressScreen();
		ServerData data = new ServerData(address, address, ServerData.Type.OTHER);
		ConnectScreen.startConnecting(new TitleScreen(), mc, ServerAddress.parseString(address), data, false, null);
	}
}
