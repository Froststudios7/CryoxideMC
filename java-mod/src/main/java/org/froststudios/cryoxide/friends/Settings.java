package org.froststudios.cryoxide.friends;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import java.nio.file.Files;
import java.nio.file.Path;
import net.fabricmc.loader.api.FabricLoader;

/** config/cryoxide-friends.json. */
public final class Settings {
	/** Friends can see (and join) the server you're on. Never LAN or singleplayer worlds. */
	public boolean shareServer = true;

	private static final Gson GSON = new GsonBuilder().setPrettyPrinting().create();

	private static Path file() {
		return FabricLoader.getInstance().getConfigDir().resolve("cryoxide-friends.json");
	}

	static Settings load() {
		try {
			Settings s = GSON.fromJson(Files.readString(file()), Settings.class);
			if (s != null) return s;
		} catch (Exception ignored) {
			// No file yet, or a broken one: the defaults.
		}
		Settings s = new Settings();
		s.save();
		return s;
	}

	void save() {
		try {
			Files.writeString(file(), GSON.toJson(this));
		} catch (Exception ignored) {
			// Not worth stopping the game over.
		}
	}
}
